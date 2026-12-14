"""
Build complete governed Semantic Model (Relationships, Usability Metadata,
Disconnected Period Comparison Tables, and Governed DAX Measures) in PBIP/TMDL.
Reproducible from accepted CSVs + export_manifest.json.
"""

from __future__ import annotations

import json
import uuid
from pathlib import Path

from build_pbip_project import (
    DEFAULT_DATA_FOLDER,
    HIDDEN_TIMESTAMP_COLUMNS,
    INCLUDED_TABLES,
    INT64_TS_COLUMNS,
    MANIFEST_PATH,
    POWERBI_DIR,
    PROJECT_NAME,
    map_column_types,
    build_m_expression,
)

ROOT = Path(__file__).resolve().parent.parent

# Primary keys for dimensions (marked isKey: true)
DIM_KEYS = {
    "dim_session_date": "session_date_key",
    "dim_order_date": "order_date_key",
    "dim_cart_date_67d": "cart_date_67d_key",
    "dim_device": "device_key",
    "dim_visitor_type": "visitor_type_key",
    "dim_product": "product_key",
    "dim_recorded_category": "recorded_category_key",
    "dim_basket_size": "basket_bucket_key",
}

DATE_TABLES = {
    "dim_session_date": "session_date_key",
    "dim_order_date": "order_date_key",
    "dim_cart_date_67d": "cart_date_67d_key",
}

SORT_BY_RULES = {
    "dim_device": {"device_label": "sort_order"},
    "dim_visitor_type": {"visitor_type_label": "sort_order"},
    "dim_basket_size": {"basket_bucket_label": "sort_order"},
    "dim_session_date": {"month_label": "year_month", "day_name": "iso_day_of_week"},
    "dim_order_date": {"month_label": "year_month", "day_name": "iso_day_of_week"},
    "dim_cart_date_67d": {"month_label": "year_month", "day_name": "iso_day_of_week"},
}

HIDDEN_TECHNICAL_COLUMNS = {
    "fact_sessions": {
        "session_key", "ga_session_id", "ga_session_id_text", "first_observed_session_date_str",
        "device_key", "visitor_type_key", "governance_version", "run_id",
    },
    "fact_orders": {
        "order_key", "canonical_transaction_id", "session_key", "ga_session_id_text",
        "order_date_str", "first_observed_session_date_str", "device_key", "visitor_type_key",
        "basket_bucket_key", "rep_record_sha256", "governance_version", "run_id",
    },
    "fact_order_items": {
        "order_item_key", "order_key", "session_key", "product_key", "recorded_category_key",
        "device_key", "visitor_type_key", "basket_bucket_key", "rep_record_sha256",
        "governance_version", "run_id",
    },
    "fact_cart_sessions_67d": {
        "cart_session_key", "session_key", "ga_session_id_text", "first_observed_67d_date_str",
        "device_key", "visitor_type_key", "governance_version", "run_id",
    },
    "dim_session_date": {"date_str"},
    "dim_order_date": {"date_str"},
    "dim_cart_date_67d": {"date_str"},
    "dim_device": {"sort_order"},
    "dim_visitor_type": {"sort_order"},
    "dim_basket_size": {"sort_order"},
    "dq_daily_purchase_coverage": {"event_date_str", "device_key", "visitor_type_key", "governance_version", "run_id"},
}

# 20 governed 1:* single-direction relationships (Dimension -> Fact/DQ)
RELATIONSHIPS = [
    ("dim_session_date", "session_date_key", "fact_sessions", "first_observed_session_date"),
    ("dim_session_date", "session_date_key", "fact_orders", "first_observed_session_date"),
    ("dim_session_date", "session_date_key", "fact_order_items", "first_observed_session_date"),
    ("dim_order_date", "order_date_key", "fact_orders", "order_date"),
    ("dim_order_date", "order_date_key", "fact_order_items", "order_date"),
    ("dim_cart_date_67d", "cart_date_67d_key", "fact_cart_sessions_67d", "first_observed_67d_date"),
    ("dim_device", "device_key", "fact_sessions", "device_key"),
    ("dim_device", "device_key", "fact_orders", "device_key"),
    ("dim_device", "device_key", "fact_order_items", "device_key"),
    ("dim_device", "device_key", "fact_cart_sessions_67d", "device_key"),
    ("dim_device", "device_key", "dq_daily_purchase_coverage", "device_key"),
    ("dim_visitor_type", "visitor_type_key", "fact_sessions", "visitor_type_key"),
    ("dim_visitor_type", "visitor_type_key", "fact_orders", "visitor_type_key"),
    ("dim_visitor_type", "visitor_type_key", "fact_order_items", "visitor_type_key"),
    ("dim_visitor_type", "visitor_type_key", "fact_cart_sessions_67d", "visitor_type_key"),
    ("dim_visitor_type", "visitor_type_key", "dq_daily_purchase_coverage", "visitor_type_key"),
    ("dim_basket_size", "basket_bucket_key", "fact_orders", "basket_bucket_key"),
    ("dim_basket_size", "basket_bucket_key", "fact_order_items", "basket_bucket_key"),
    ("dim_product", "product_key", "fact_order_items", "product_key"),
    ("dim_recorded_category", "recorded_category_key", "fact_order_items", "recorded_category_key"),
]


def deterministic_guid(seed: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"gms-analytics:{seed}"))


def build_table_tmdl(table_meta: dict) -> str:
    name = table_meta["table"]
    schema = table_meta["schema"]
    is_fact_or_dq = name.startswith("fact_") or name.startswith("dq_")
    lines = [
        f"table {name}",
        f"\tlineageTag: {deterministic_guid(f'table:{name}')}",
    ]
    if name in DATE_TABLES:
        lines.append("\tdataCategory: Time")
    lines.append("")

    hidden_cols = HIDDEN_TECHNICAL_COLUMNS.get(name, set())
    sort_rules = SORT_BY_RULES.get(name, {})

    for col in schema:
        col_name = col["name"]
        tmdl_type, m_type, _ = map_column_types(col_name, col["type"])
        # Prevent implicit aggregation on all numeric columns in facts/DQ and key/sort columns
        summarize_by = "none"

        lines.append(f"\tcolumn {col_name}")
        lines.append(f"\t\tdataType: {tmdl_type}")
        if col_name == DIM_KEYS.get(name):
            lines.append("\t\tisKey")
        if col_name in HIDDEN_TIMESTAMP_COLUMNS or col_name in INT64_TS_COLUMNS or col_name in hidden_cols:
            lines.append("\t\tisHidden")
        if m_type == "type date":
            lines.append("\t\tformatString: Short Date")
        elif m_type == "Currency.Type":
            lines.append("\t\tformatString: \\$#,0.00;(\\$#,0.00);\\$#,0.00")
        elif tmdl_type == "int64":
            lines.append("\t\tformatString: #,0")
        lines.append(f"\t\tlineageTag: {deterministic_guid(f'col:{name}.{col_name}')}")
        lines.append(f"\t\tsummarizeBy: {summarize_by}")
        if col_name in sort_rules:
            lines.append(f"\t\tsortByColumn: {sort_rules[col_name]}")
        lines.append(f"\t\tsourceColumn: {col_name}")
        if m_type == "type date":
            lines.append("")
            lines.append("\t\tannotation UnderlyingDateTimeDataType = Date")
        lines.append("")

    lines.append(f"\tpartition {name} = m")
    lines.append("\t\tmode: import")
    lines.append("\t\tsource =")
    m_expr = build_m_expression(name, schema)
    for m_line in m_expr.splitlines():
        lines.append(f"\t\t\t{m_line}")
    lines.append("")
    lines.append("\tannotation PBI_NavigationStepName = Navigation")
    lines.append("\tannotation PBI_ResultType = Table")
    lines.append("")
    return "\n".join(lines)


def build_relationships_tmdl() -> str:
    blocks = []
    for dim_tbl, dim_col, fact_tbl, fact_col in RELATIONSHIPS:
        rel_id = deterministic_guid(f"rel:{dim_tbl}.{dim_col}->{fact_tbl}.{fact_col}")
        blocks.append(
            f"relationship {rel_id}\n"
            f"\tfromColumn: {fact_tbl}.{fact_col}\n"
            f"\ttoColumn: {dim_tbl}.{dim_col}\n"
        )
    return "\n".join(blocks)


def build_compare_period_tmdl(table_name: str) -> str:
    """Disconnected period selector table built from dim_session_date.csv (Months + Complete Weeks only)."""
    escaped_folder = DEFAULT_DATA_FOLDER.replace('"', '""')
    m_lines = [
        "let",
        '    Source = Csv.Document(File.Contents(p_DataFolder & "\\dim_session_date.csv"), [Delimiter=",", Columns=15, Encoding=65001, QuoteStyle=QuoteStyle.Csv]),',
        '    #"Promoted Headers" = Table.PromoteHeaders(Source, [PromoteAllScalars=true]),',
        '    #"Changed Type" = Table.TransformColumnTypes(#"Promoted Headers", {{"session_date_key", type date}, {"year_month", type text}, {"month_label", type text}, {"iso_week_start", type date}, {"iso_week_end", type date}, {"is_complete_week", type logical}}, "en-US"),',
        '    Months = Table.Distinct(Table.SelectColumns(#"Changed Type", {"year_month", "month_label"})),',
        '    MonthsTyped = Table.AddColumn(Table.RenameColumns(Months, {{"year_month", "period_key"}, {"month_label", "period_label"}}), "period_type", each "Month", type text),',
        '    MonthsSort = Table.AddColumn(MonthsTyped, "sort_key", each [period_key], type text),',
        '    CompleteWeekRows = Table.SelectRows(#"Changed Type", each [is_complete_week] = true),',
        '    Weeks = Table.Distinct(Table.SelectColumns(CompleteWeekRows, {"iso_week_start", "iso_week_end"})),',
        '    WeeksKey = Table.AddColumn(Weeks, "period_key", each Date.ToText([iso_week_start], "yyyy-MM-dd"), type text),',
        '    WeeksLabel = Table.AddColumn(WeeksKey, "period_label", each Date.ToText([iso_week_start], "yyyy-MM-dd") & " to " & Date.ToText([iso_week_end], "yyyy-MM-dd"), type text),',
        '    WeeksType = Table.AddColumn(WeeksLabel, "period_type", each "Complete Week", type text),',
        '    WeeksSort = Table.AddColumn(Table.SelectColumns(WeeksType, {"period_key", "period_label", "period_type"}), "sort_key", each [period_key], type text),',
        '    Combined = Table.Combine({MonthsSort, WeeksSort})',
        "in",
        "    Combined",
    ]
    lines = [
        f"table {table_name}",
        f"\tlineageTag: {deterministic_guid(f'table:{table_name}')}",
        "",
        "\tcolumn period_key",
        "\t\tdataType: string",
        "\t\tisKey",
        f"\t\tlineageTag: {deterministic_guid(f'col:{table_name}.period_key')}",
        "\t\tsummarizeBy: none",
        "\t\tsourceColumn: period_key",
        "",
        "\tcolumn period_label",
        "\t\tdataType: string",
        f"\t\tlineageTag: {deterministic_guid(f'col:{table_name}.period_label')}",
        "\t\tsummarizeBy: none",
        "\t\tsortByColumn: sort_key",
        "\t\tsourceColumn: period_label",
        "",
        "\tcolumn period_type",
        "\t\tdataType: string",
        f"\t\tlineageTag: {deterministic_guid(f'col:{table_name}.period_type')}",
        "\t\tsummarizeBy: none",
        "\t\tsourceColumn: period_type",
        "",
        "\tcolumn sort_key",
        "\t\tdataType: string",
        "\t\tisHidden",
        f"\t\tlineageTag: {deterministic_guid(f'col:{table_name}.sort_key')}",
        "\t\tsummarizeBy: none",
        "\t\tsourceColumn: sort_key",
        "",
        f"\tpartition {table_name} = m",
        "\t\tmode: import",
        "\t\tsource =",
    ]
    for ml in m_lines:
        lines.append(f"\t\t\t{ml}")
    lines.append("")
    return "\n".join(lines)


# Guard expressions used across DAX measures
GUARD_PROD_CAT = (
    "ISFILTERED(dim_product) || ISFILTERED(dim_recorded_category) || ISFILTERED(fact_order_items)"
)
GUARD_SESSION_CONTEXT = (
    "ISFILTERED(dim_order_date) || ISFILTERED(dim_cart_date_67d) || "
    "ISFILTERED(dim_product) || ISFILTERED(dim_recorded_category) || "
    "ISFILTERED(dim_basket_size) || ISFILTERED(fact_order_items)"
)
GUARD_ORDER_CONTEXT = (
    "ISFILTERED(dim_cart_date_67d) || ISFILTERED(dim_product) || "
    "ISFILTERED(dim_recorded_category) || ISFILTERED(fact_order_items)"
)
GUARD_W67_CONTEXT = (
    "ISFILTERED(dim_session_date) || ISFILTERED(dim_order_date) || "
    "ISFILTERED(dim_product) || ISFILTERED(dim_recorded_category) || "
    "ISFILTERED(dim_basket_size) || ISFILTERED(fact_order_items)"
)
GUARD_DQ_CONTEXT = (
    "ISFILTERED(dim_session_date) || ISFILTERED(dim_order_date) || "
    "ISFILTERED(dim_cart_date_67d) || ISFILTERED(dim_product) || "
    "ISFILTERED(dim_recorded_category) || ISFILTERED(dim_basket_size) || ISFILTERED(fact_order_items)"
)


def measure_def(
    name: str,
    dax: str,
    folder: str,
    fmt: str | None = None,
    desc: str = "",
) -> dict:
    return {
        "name": name,
        "dax": dax,
        "folder": folder,
        "fmt": fmt,
        "desc": desc,
    }


def get_governed_measures() -> list[dict]:
    m = []
    f1 = "01 Commercial Performance"
    f2 = "02 Revenue Driver Tree & Shapley"
    f3 = "03 Conversion Journey (W92 F3 & Open Coverage)"
    f4 = "04 Cart Sensitivity (W67 F4)"
    f5 = "05 Product, Category & Basket"
    f6 = "06 Data Quality & Diagnostics"

    # --- 01 Commercial Performance ---
    m.append(measure_def(
        "Recorded Order Revenue",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), SUM(fact_orders[purchase_revenue_usd]))",
        f1, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "M04: Sum of canonical purchase_revenue_usd from fact_orders. Valid in Order-Date or Session-Date context; BLANK under product/category/W67 filters."
    ))
    m.append(measure_def(
        "Identified Orders",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), COUNTROWS(fact_orders))",
        f1, "#,0",
        "M03: Count of canonical identified orders in fact_orders. BLANK under product/category/W67 filters."
    ))
    m.append(measure_def(
        "Average Order Value",
        "DIVIDE([Recorded Order Revenue], [Identified Orders])",
        f1, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "M05: Recorded Order Revenue / Identified Orders. Zero denominator returns BLANK."
    ))
    m.append(measure_def(
        "Candidate Sessions",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), COUNTROWS(fact_sessions))",
        f1, "#,0",
        "M01: Count of eligible W92 sessions in fact_sessions. Valid in S-context only."
    ))
    m.append(measure_def(
        "Distinct Pseudo Users",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DISTINCTCOUNT(fact_sessions[user_pseudo_id]))",
        f1, "#,0",
        "M02: Recomputed DISTINCTCOUNT(fact_sessions[user_pseudo_id]) in current S-context. Non-additive across subgroups."
    ))
    m.append(measure_def(
        "Observed Purchasing Sessions",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_observed_purchase] = TRUE()))",
        f1, "#,0",
        "M06: W92 sessions with >=1 observed purchase event (including unidentified). Valid in S-context only."
    ))
    m.append(measure_def(
        "Identified-order Purchasing Sessions",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE()))",
        f1, "#,0",
        "M07: W92 sessions with >=1 canonical identified order. Valid in S-context only."
    ))
    m.append(measure_def(
        "Observed Purchasing Session Rate",
        "DIVIDE([Observed Purchasing Sessions], [Candidate Sessions])",
        f1, "0.00%",
        "M08: Observed Purchasing Sessions / Candidate Sessions (behavioral rate)."
    ))
    m.append(measure_def(
        "Identified-order Session CVR",
        "DIVIDE([Identified-order Purchasing Sessions], [Candidate Sessions])",
        f1, "0.00%",
        "M09: Identified-order Purchasing Sessions / Candidate Sessions."
    ))
    m.append(measure_def(
        "Orders per Identified Purchasing Session",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(SUM(fact_sessions[identified_order_count]), [Identified-order Purchasing Sessions]))",
        f1, "0.0000",
        "M10: Canonical identified orders in S-context / Identified-order Purchasing Sessions."
    ))
    m.append(measure_def(
        "Revenue per Session",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(SUM(fact_sessions[identified_order_revenue_usd]), [Candidate Sessions]))",
        f1, "\\$#,0.0000;(\\$#,0.0000);\\$#,0.0000",
        "M11: Session-context identified order revenue / Candidate Sessions."
    ))
    m.append(measure_def(
        "Orders per Session",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(SUM(fact_sessions[identified_order_count]), [Candidate Sessions]))",
        f1, "0.0000",
        "M12: Session-context identified orders / Candidate Sessions (equals M09 * M10)."
    ))
    m.append(measure_def(
        "Session Identification Gap",
        "[Observed Purchasing Sessions] - [Identified-order Purchasing Sessions]",
        f1, "#,0",
        "M13: Sessions with observed purchase events but no canonical identified order."
    ))
    m.append(measure_def(
        "Session Identification Gap Share",
        "DIVIDE([Session Identification Gap], [Observed Purchasing Sessions])",
        f1, "0.00%",
        "M13 share: Session Identification Gap / Observed Purchasing Sessions."
    ))
    m.append(measure_def(
        "New Session Share",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), dim_visitor_type[visitor_type_key] = \"New\"), CALCULATE(COUNTROWS(fact_sessions), REMOVEFILTERS(dim_visitor_type))))",
        f1, "0.00%",
        "M15: Share of Candidate Sessions with visitor_type_key = New in current S-context."
    ))
    m.append(measure_def(
        "Returning Session Share",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), dim_visitor_type[visitor_type_key] = \"Returning\"), CALCULATE(COUNTROWS(fact_sessions), REMOVEFILTERS(dim_visitor_type))))",
        f1, "0.00%",
        "M15: Share of Candidate Sessions with visitor_type_key = Returning in current S-context."
    ))

    # --- 02 Revenue Driver Tree & Shapley ---
    m.append(measure_def(
        "Driver S (Sessions)",
        "[Candidate Sessions]",
        f2, "#,0",
        "Driver Tree Factor 1: Candidate Sessions (M01) in S-context."
    ))
    m.append(measure_def(
        "Driver CVR (Identified)",
        "[Identified-order Session CVR]",
        f2, "0.0000%",
        "Driver Tree Factor 2: Identified-order Session CVR (M09) in S-context."
    ))
    m.append(measure_def(
        "Driver O/P (Orders per Purchasing Session)",
        "[Orders per Identified Purchasing Session]",
        f2, "0.0000",
        "Driver Tree Factor 3: Orders per Identified Purchasing Session (M10) in S-context."
    ))
    m.append(measure_def(
        "Driver AOV (Session Context)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CONVERT(SUM(fact_sessions[identified_order_revenue_usd]), DOUBLE), SUM(fact_sessions[identified_order_count])))",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Driver Tree Factor 4: Session-context AOV using fact_sessions canonical aggregates."
    ))
    m.append(measure_def(
        "Driver Revenue (S-Context)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), SUM(fact_sessions[identified_order_revenue_usd]))",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Authoritative S-context revenue from fact_sessions canonical aggregates."
    ))
    m.append(measure_def(
        "Driver Identity Reconciled Revenue",
        "VAR s = [Driver S (Sessions)] VAR c = [Driver CVR (Identified)] VAR op = [Driver O/P (Orders per Purchasing Session)] VAR a = [Driver AOV (Session Context)] RETURN IF(ISBLANK(s) || ISBLANK(c) || ISBLANK(op) || ISBLANK(a), BLANK(), s * c * op * a)",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Product S * CVR * (O/P) * AOV in S-context; must reconcile exactly to Recorded Order Revenue in S-context."
    ))
    m.append(measure_def(
        "Driver Identity Diff",
        "[Driver Identity Reconciled Revenue] - [Driver Revenue (S-Context)]",
        f2, "\\$#,0.0000;(\\$#,0.0000);\\$#,0.0000",
        "Reconciliation check between multiplicative identity and S-context revenue (expected 0)."
    ))

    # Shapley helper expressions for Period A and Period B using disconnected selectors
    _shapley_scope_guard = (
        f"{GUARD_SESSION_CONTEXT} || ISFILTERED(dim_session_date) || "
        "NOT(HASONEVALUE(dim_compare_period_a[period_key])) || "
        "NOT(HASONEVALUE(dim_compare_period_b[period_key])) || "
        "SELECTEDVALUE(dim_compare_period_a[period_type]) <> SELECTEDVALUE(dim_compare_period_b[period_type])"
    )

    def _period_eval(sel_tbl: str, metric_expr: str) -> str:
        return (
            f"VAR _key = SELECTEDVALUE({sel_tbl}[period_key]) "
            f"VAR _type = SELECTEDVALUE({sel_tbl}[period_type]) "
            f"RETURN SWITCH(_type, "
            f"\"Month\", CALCULATE({metric_expr}, REMOVEFILTERS(dim_session_date), dim_session_date[year_month] = _key), "
            f"\"Complete Week\", CALCULATE({metric_expr}, REMOVEFILTERS(dim_session_date), dim_session_date[is_complete_week] = TRUE(), FORMAT(dim_session_date[iso_week_start], \"yyyy-MM-dd\") = _key), "
            f"BLANK())"
        )

    def _shapley_pop_invalid(sa_v: str = "sa", pa_v: str = "pa", oa_v: str = "oa", sb_v: str = "sb", pb_v: str = "pb", ob_v: str = "ob") -> str:
        return f"({sa_v} <= 0 || {pa_v} <= 0 || {oa_v} <= 0 || {sb_v} <= 0 || {pb_v} <= 0 || {ob_v} <= 0)"

    m.append(measure_def(
        "Shapley Period A Revenue",
        f"IF({_shapley_scope_guard}, BLANK(), "
        f"VAR sa = {_period_eval('dim_compare_period_a', 'COUNTROWS(fact_sessions)')} "
        f"VAR pa = {_period_eval('dim_compare_period_a', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
        f"VAR oa = {_period_eval('dim_compare_period_a', 'SUM(fact_sessions[identified_order_count])')} "
        f"VAR sb = {_period_eval('dim_compare_period_b', 'COUNTROWS(fact_sessions)')} "
        f"VAR pb = {_period_eval('dim_compare_period_b', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
        f"VAR ob = {_period_eval('dim_compare_period_b', 'SUM(fact_sessions[identified_order_count])')} "
        f"RETURN IF({_shapley_pop_invalid()}, BLANK(), {_period_eval('dim_compare_period_a', 'SUM(fact_sessions[identified_order_revenue_usd])')}))",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "S-context revenue for selected Period A (Month or Complete Week); guarded for single matching period type and valid population."
    ))
    m.append(measure_def(
        "Shapley Period B Revenue",
        f"IF({_shapley_scope_guard}, BLANK(), "
        f"VAR sa = {_period_eval('dim_compare_period_a', 'COUNTROWS(fact_sessions)')} "
        f"VAR pa = {_period_eval('dim_compare_period_a', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
        f"VAR oa = {_period_eval('dim_compare_period_a', 'SUM(fact_sessions[identified_order_count])')} "
        f"VAR sb = {_period_eval('dim_compare_period_b', 'COUNTROWS(fact_sessions)')} "
        f"VAR pb = {_period_eval('dim_compare_period_b', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
        f"VAR ob = {_period_eval('dim_compare_period_b', 'SUM(fact_sessions[identified_order_count])')} "
        f"RETURN IF({_shapley_pop_invalid()}, BLANK(), {_period_eval('dim_compare_period_b', 'SUM(fact_sessions[identified_order_revenue_usd])')}))",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "S-context revenue for selected Period B (Month or Complete Week); guarded for single matching period type and valid population."
    ))
    m.append(measure_def(
        "Shapley Revenue Change (B - A)",
        "VAR ra = [Shapley Period A Revenue] VAR rb = [Shapley Period B Revenue] RETURN IF(ISBLANK(ra) || ISBLANK(rb), BLANK(), rb - ra)",
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Total S-context revenue change between Period A and Period B."
    ))

    def _shapley_factor_dax(target_idx: int) -> str:
        # Exact closed-form 24-permutation Shapley formula over 4 factors (0=S, 1=CVR, 2=OP, 3=AOV)
        others = [i for i in range(4) if i != target_idx]
        # Build all 8 subsets of `others`
        terms = []
        for mask in range(8):
            k = bin(mask).count("1")
            weight = "0.25" if k in (0, 3) else "(1/12)"
            prods = []
            for bit_pos, f_idx in enumerate(others):
                var_prefix = "b" if (mask & (1 << bit_pos)) else "a"
                prods.append(f"{var_prefix}{f_idx}")
            terms.append(f"{weight} * " + " * ".join(prods))
        sum_expr = " + ".join(terms)
        return (
            f"IF({_shapley_scope_guard}, BLANK(), "
            f"VAR sa = {_period_eval('dim_compare_period_a', 'COUNTROWS(fact_sessions)')} "
            f"VAR pa = {_period_eval('dim_compare_period_a', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
            f"VAR oa = {_period_eval('dim_compare_period_a', 'SUM(fact_sessions[identified_order_count])')} "
            f"VAR ra = CONVERT({_period_eval('dim_compare_period_a', 'SUM(fact_sessions[identified_order_revenue_usd])')}, DOUBLE) "
            f"VAR sb = {_period_eval('dim_compare_period_b', 'COUNTROWS(fact_sessions)')} "
            f"VAR pb = {_period_eval('dim_compare_period_b', 'CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE())')} "
            f"VAR ob = {_period_eval('dim_compare_period_b', 'SUM(fact_sessions[identified_order_count])')} "
            f"VAR rb = CONVERT({_period_eval('dim_compare_period_b', 'SUM(fact_sessions[identified_order_revenue_usd])')}, DOUBLE) "
            f"RETURN IF({_shapley_pop_invalid()}, BLANK(), "
            "VAR a0 = sa VAR a1 = DIVIDE(pa, sa) VAR a2 = DIVIDE(oa, pa) VAR a3 = DIVIDE(ra, oa) "
            "VAR b0 = sb VAR b1 = DIVIDE(pb, sb) VAR b2 = DIVIDE(ob, pb) VAR b3 = DIVIDE(rb, ob) "
            f"RETURN (b{target_idx} - a{target_idx}) * ({sum_expr})))"
        )

    m.append(measure_def(
        "Shapley Contribution - Sessions",
        _shapley_factor_dax(0),
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Exact symmetric 4-factor Shapley contribution of Candidate Sessions (arithmetic decomposition, not causal)."
    ))
    m.append(measure_def(
        "Shapley Contribution - CVR",
        _shapley_factor_dax(1),
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Exact symmetric 4-factor Shapley contribution of Identified-order Session CVR (arithmetic decomposition, not causal)."
    ))
    m.append(measure_def(
        "Shapley Contribution - Orders per Purchasing Session",
        _shapley_factor_dax(2),
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Exact symmetric 4-factor Shapley contribution of Orders per Purchasing Session (arithmetic decomposition, not causal)."
    ))
    m.append(measure_def(
        "Shapley Contribution - AOV",
        _shapley_factor_dax(3),
        f2, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Exact symmetric 4-factor Shapley contribution of AOV (arithmetic decomposition, not causal)."
    ))
    m.append(measure_def(
        "Shapley Decomposition Status",
        f"IF({GUARD_SESSION_CONTEXT}, \"Invalid filter context\", "
        "IF(ISFILTERED(dim_session_date), "
        "IF(COUNTROWS(FILTER(VALUES(dim_session_date[is_complete_week]), dim_session_date[is_complete_week] = FALSE())) > 0, "
        "\"Partial week in selection - use Complete Weeks only\", "
        "\"Clear Session Date filter when using Period A/B selectors\"), "
        "IF(NOT(HASONEVALUE(dim_compare_period_a[period_key])) || NOT(HASONEVALUE(dim_compare_period_b[period_key])), \"Select a single Period A and Period B\", "
        "IF(SELECTEDVALUE(dim_compare_period_a[period_type]) <> SELECTEDVALUE(dim_compare_period_b[period_type]), \"Period A and Period B must have matching period type (Month vs Month or Complete Week vs Complete Week)\", "
        "IF(ISBLANK([Shapley Contribution - Sessions]), \"insufficient purchasing population for factor decomposition\", \"OK\")))))",
        f2, None,
        "Diagnostic status for Shapley decomposition; aligned with Period A/B Revenue and all 4 Contribution measures."
    ))

    # --- 03 Conversion Journey (W92 F3 & Open Coverage) ---
    m.append(measure_def(
        "F3 Step 1 - View Item Sessions",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_step1_view] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 1: Eligible sessions with view_item."
    ))
    m.append(measure_def(
        "F3 Step 2 - Checkout (Non-Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_nonstrict_step2_checkout] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 2 (ts >= view): Qualified begin_checkout sessions."
    ))
    m.append(measure_def(
        "F3 Step 2 - Checkout (Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_strict_step2_checkout] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 2 (ts > view): Strict begin_checkout sensitivity."
    ))
    m.append(measure_def(
        "F3 Step 3 - Observed Purchase (Non-Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_obs_nonstrict_complete] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 3 Observed (ts >= checkout): Behavioral path completion."
    ))
    m.append(measure_def(
        "F3 Step 3 - Observed Purchase (Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_obs_strict_complete] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 3 Observed (ts > checkout): Strict sensitivity."
    ))
    m.append(measure_def(
        "F3 Step 3 - Identified-ID Observed (Non-Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_id_obs_nonstrict_complete] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 3 Identified-ID Event Sequence Completion (all usable-ID purchase timestamps)."
    ))
    m.append(measure_def(
        "F3 Step 3 - Identified Representative (Non-Strict)",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[f3_id_rep_nonstrict_complete] = TRUE()))",
        f3, "#,0",
        "W92 F3 Step 3 Representative-Order Completion (conservative sensitivity)."
    ))
    m.append(measure_def(
        "F3 Observed vs Identified Gap",
        "[F3 Step 3 - Observed Purchase (Non-Strict)] - [F3 Step 3 - Identified-ID Observed (Non-Strict)]",
        f3, "#,0",
        "F3 terminal completions observed but not identified (baseline 381)."
    ))
    m.append(measure_def(
        "F3 Representative Sensitivity Diff",
        "[F3 Step 3 - Identified-ID Observed (Non-Strict)] - [F3 Step 3 - Identified Representative (Non-Strict)]",
        f3, "#,0",
        "Difference between all-usable-ID and representative-order F3 terminal completions."
    ))
    m.append(measure_def(
        "F3 View to Checkout Rate",
        "DIVIDE([F3 Step 2 - Checkout (Non-Strict)], [F3 Step 1 - View Item Sessions])",
        f3, "0.00%",
        "F3 Step 1 -> Step 2 conversion rate (non-strict)."
    ))
    m.append(measure_def(
        "F3 Checkout to Observed Purchase Rate",
        "DIVIDE([F3 Step 3 - Observed Purchase (Non-Strict)], [F3 Step 2 - Checkout (Non-Strict)])",
        f3, "0.00%",
        "F3 Step 2 -> Step 3 observed completion rate (non-strict)."
    ))
    m.append(measure_def(
        "F3 Entry-to-Terminal Observed Rate",
        "DIVIDE([F3 Step 3 - Observed Purchase (Non-Strict)], [F3 Step 1 - View Item Sessions])",
        f3, "0.00%",
        "F3 View -> Observed Purchase completion rate."
    ))
    m.append(measure_def(
        "F3 Funnel Purchase Coverage",
        "DIVIDE([F3 Step 3 - Observed Purchase (Non-Strict)], [Observed Purchasing Sessions])",
        f3, "0.00%",
        "Share of Observed Purchasing Sessions completing the F3 view->checkout->purchase path (not conversion)."
    ))
    # Open Checkout Coverage (N09) - Numerator explicitly constrained to cohort
    m.append(measure_def(
        "W92 Checkout Cohort Sessions",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_begin_checkout] = TRUE()))",
        f3, "#,0",
        "N09 Cohort C: W92 sessions with begin_checkout."
    ))
    m.append(measure_def(
        "W92 Checkout Shipping Coverage",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_begin_checkout] = TRUE(), fact_sessions[has_add_shipping_info] = TRUE()), [W92 Checkout Cohort Sessions]))",
        f3, "0.00%",
        "N09 Open Coverage: Share of Checkout Cohort sessions with add_shipping_info (numerator subset enforced)."
    ))
    m.append(measure_def(
        "W92 Checkout Payment Coverage",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_begin_checkout] = TRUE(), fact_sessions[has_add_payment_info] = TRUE()), [W92 Checkout Cohort Sessions]))",
        f3, "0.00%",
        "N09 Open Coverage: Share of Checkout Cohort sessions with add_payment_info (numerator subset enforced)."
    ))
    m.append(measure_def(
        "W92 Identified Purchase Shipping Coverage",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE(), fact_sessions[has_add_shipping_info] = TRUE()), [Identified-order Purchasing Sessions]))",
        f3, "0.00%",
        "N09 Open Coverage: Share of Identified-order Purchasing Sessions with add_shipping_info."
    ))
    m.append(measure_def(
        "W92 Identified Purchase Payment Coverage",
        f"IF({GUARD_SESSION_CONTEXT}, BLANK(), DIVIDE(CALCULATE(COUNTROWS(fact_sessions), fact_sessions[has_identified_order] = TRUE(), fact_sessions[has_add_payment_info] = TRUE()), [Identified-order Purchasing Sessions]))",
        f3, "0.00%",
        "N09 Open Coverage: Share of Identified-order Purchasing Sessions with add_payment_info."
    ))

    # --- 04 Cart Sensitivity (W67 F4) ---
    m.append(measure_def(
        "W67 Candidate Sessions",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), COUNTROWS(fact_cart_sessions_67d))",
        f4, "#,0",
        "W67 Event-Window sessions (2020-11-26 to 2021-01-31). Never add to W92 sessions."
    ))
    m.append(measure_def(
        "F4 Step 1 - View Item (W67)",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_cart_sessions_67d), fact_cart_sessions_67d[f4_step1_view] = TRUE()))",
        f4, "#,0",
        "W67 F4 Step 1: View item."
    ))
    m.append(measure_def(
        "F4 Step 2 - Add to Cart (W67 Non-Strict)",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_cart_sessions_67d), fact_cart_sessions_67d[f4_nonstrict_step2_cart] = TRUE()))",
        f4, "#,0",
        "W67 F4 Step 2 (non-strict): Add to cart."
    ))
    m.append(measure_def(
        "F4 Step 3 - Checkout (W67 Non-Strict)",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_cart_sessions_67d), fact_cart_sessions_67d[f4_nonstrict_step3_checkout] = TRUE()))",
        f4, "#,0",
        "W67 F4 Step 3 (non-strict): Begin checkout."
    ))
    m.append(measure_def(
        "F4 Step 4 - Observed Purchase (W67 Non-Strict)",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_cart_sessions_67d), fact_cart_sessions_67d[f4_nonstrict_step4_purchase] = TRUE()))",
        f4, "#,0",
        "W67 F4 Step 4 (non-strict): Observed purchase."
    ))
    m.append(measure_def(
        "F4 Step 4 - Observed Purchase (W67 Strict)",
        f"IF({GUARD_W67_CONTEXT}, BLANK(), CALCULATE(COUNTROWS(fact_cart_sessions_67d), fact_cart_sessions_67d[f4_strict_step4_purchase] = TRUE()))",
        f4, "#,0",
        "W67 F4 Step 4 (strict >): Observed purchase sensitivity."
    ))
    m.append(measure_def(
        "F4 Strict vs Non-Strict Sensitivity Diff",
        "[F4 Step 4 - Observed Purchase (W67 Non-Strict)] - [F4 Step 4 - Observed Purchase (W67 Strict)]",
        f4, "#,0",
        "Difference in W67 F4 completions between non-strict (>=) and strict (>) ordering."
    ))

    # --- 05 Product, Category & Basket ---
    m.append(measure_def(
        "Recorded Units",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), SUM(fact_order_items[quantity]))",
        f5, "#,0",
        "P01: Sum of representative item quantities from fact_order_items."
    ))
    m.append(measure_def(
        "Recorded Item Revenue",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), SUM(fact_order_items[item_revenue_usd]))",
        f5, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "P02: Sum of item_revenue_usd from fact_order_items (never add to Order Revenue)."
    ))
    m.append(measure_def(
        "Orders Containing Selection",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), DISTINCTCOUNT(fact_order_items[order_key]))",
        f5, "#,0",
        "P03: Distinct order_key count in filtered fact_order_items. Non-additive across products/categories."
    ))
    m.append(measure_def(
        "Order Penetration",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), DIVIDE([Orders Containing Selection], CALCULATE(COUNTROWS(fact_orders), REMOVEFILTERS(dim_product), REMOVEFILTERS(dim_recorded_category))))",
        f5, "0.00%",
        "P04: Orders Containing Selection / all Identified Orders in same date/device/visitor/basket context (only Product/Category filters removed)."
    ))
    m.append(measure_def(
        "Product or Category Revenue Share",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), DIVIDE([Recorded Item Revenue], CALCULATE([Recorded Item Revenue], REMOVEFILTERS(dim_product), REMOVEFILTERS(dim_recorded_category))))",
        f5, "0.00%",
        "P05: Selected Item Revenue / Total Item Revenue in same date/device/visitor/basket context (Unknown included)."
    ))
    m.append(measure_def(
        "Average Units per Basket",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), DIVIDE(SUM(fact_orders[order_units]), [Identified Orders]))",
        f5, "0.0000",
        "P06: Order-level units / Identified Orders. BLANK under product/category filters (no partial-basket distortion)."
    ))
    m.append(measure_def(
        "Average Recorded Lines per Basket",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), DIVIDE(SUM(fact_orders[order_item_line_count]), [Identified Orders]))",
        f5, "0.0000",
        "P07: Order item line count / Identified Orders. BLANK under product/category filters."
    ))
    m.append(measure_def(
        "Average Unique Products per Basket",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), DIVIDE(SUM(fact_orders[order_distinct_products]), [Identified Orders]))",
        f5, "0.0000",
        "P08: Distinct products per order / Identified Orders. BLANK under product/category filters."
    ))
    m.append(measure_def(
        "Multi-Category Product Item Revenue",
        "IF(ISFILTERED(dim_cart_date_67d), BLANK(), CALCULATE([Recorded Item Revenue], dim_product[is_multi_usable_category] = TRUE()))",
        f5, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "P10 numerator: Item revenue for product IDs flagged with >1 usable recorded category in W92."
    ))
    m.append(measure_def(
        "Multi-Category Product Revenue Share",
        "DIVIDE([Multi-Category Product Item Revenue], [Recorded Item Revenue])",
        f5, "0.00%",
        "P10 share: Multi-Category Product Item Revenue / Recorded Item Revenue."
    ))

    # --- 06 Data Quality & Diagnostics ---
    m.append(measure_def(
        "Raw Purchase Events (DQ)",
        f"IF({GUARD_DQ_CONTEXT}, BLANK(), SUM(dq_daily_purchase_coverage[raw_purchase_events]))",
        f6, "#,0",
        "Event-grain DQ: Raw purchase events on Event Date (do not mix with Session/Order Date)."
    ))
    m.append(measure_def(
        "Identified Purchase Events (DQ)",
        f"IF({GUARD_DQ_CONTEXT}, BLANK(), SUM(dq_daily_purchase_coverage[identified_purchase_events]))",
        f6, "#,0",
        "Event-grain DQ: Purchase events with usable canonical order ID."
    ))
    m.append(measure_def(
        "Unidentified Purchase Events (DQ)",
        f"IF({GUARD_DQ_CONTEXT}, BLANK(), SUM(dq_daily_purchase_coverage[unidentified_purchase_events]))",
        f6, "#,0",
        "M14 Event-grain DQ: Purchase events without usable canonical ID (baseline 450, $0)."
    ))
    m.append(measure_def(
        "Event Identification Coverage (DQ)",
        "DIVIDE([Identified Purchase Events (DQ)], [Raw Purchase Events (DQ)])",
        f6, "0.00%",
        "Event-grain DQ: Identified Purchase Events / Raw Purchase Events."
    ))
    m.append(measure_def(
        "Order-Item Revenue Residual (Net)",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), SUM(fact_orders[order_item_residual_usd]))",
        f6, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Diagnostic: SUM(purchase_revenue_usd - order_item_revenue_usd), baseline +$45.00."
    ))
    m.append(measure_def(
        "Order-Item Revenue Residual (Abs)",
        f"IF({GUARD_ORDER_CONTEXT}, BLANK(), SUMX(fact_orders, ABS(fact_orders[order_item_residual_usd])))",
        f6, "\\$#,0.00;(\\$#,0.00);\\$#,0.00",
        "Diagnostic: SUM(ABS(purchase_revenue_usd - order_item_revenue_usd)), baseline $1,031.00."
    ))

    return m


def build_measures_table_tmdl(measures: list[dict]) -> str:
    lines = [
        "table _Measures",
        f"\tlineageTag: {deterministic_guid('table:_Measures')}",
        "",
    ]
    for item in measures:
        desc_line = item["desc"].replace("\n", " ")
        lines.append(f"\t/// {desc_line}")
        lines.append(f"\tmeasure '{item['name']}' = {item['dax']}")
        if item["fmt"]:
            lines.append(f"\t\tformatString: {item['fmt']}")
        lines.append(f"\t\tdisplayFolder: {item['folder']}")
        lines.append(f"\t\tlineageTag: {deterministic_guid('measure:' + item['name'])}")
        lines.append("")

    lines.extend([
        "\tcolumn _placeholder",
        "\t\tdataType: int64",
        "\t\tisHidden",
        "\t\tlineageTag: " + deterministic_guid("col:_Measures._placeholder"),
        "\t\tsummarizeBy: none",
        "\t\tsourceColumn: _placeholder",
        "",
        "\tpartition _Measures = m",
        "\t\tmode: import",
        "\t\tsource =",
        '\t\t\t#table(type table [_placeholder = Int64.Type], {{1}})',
        "",
        "\tannotation PBI_ResultType = Table",
        "",
    ])
    return "\n".join(lines)


def main() -> None:
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    table_map = {t["table"]: t for t in manifest["tables"]}

    sm_def_dir = POWERBI_DIR / f"{PROJECT_NAME}.SemanticModel" / "definition"
    sm_tables_dir = sm_def_dir / "tables"

    # 1. Regenerate 13 governed tables with full usability metadata
    for t_name in INCLUDED_TABLES:
        (sm_tables_dir / f"{t_name}.tmdl").write_text(
            build_table_tmdl(table_map[t_name]), encoding="utf-8"
        )

    # 2. Disconnected period comparison tables + _Measures table
    for cmp_tbl in ("dim_compare_period_a", "dim_compare_period_b"):
        (sm_tables_dir / f"{cmp_tbl}.tmdl").write_text(
            build_compare_period_tmdl(cmp_tbl), encoding="utf-8"
        )

    measures = get_governed_measures()
    (sm_tables_dir / "_Measures.tmdl").write_text(
        build_measures_table_tmdl(measures), encoding="utf-8"
    )

    # 3. Relationships
    (sm_def_dir / "relationships.tmdl").write_text(
        build_relationships_tmdl(), encoding="utf-8"
    )

    # 4. Update model.tmdl (disable auto-detect relationships & date/time intelligence)
    all_tables = INCLUDED_TABLES + ["dim_compare_period_a", "dim_compare_period_b", "_Measures"]
    ref_lines = "\n".join(f"ref table {t}" for t in all_tables)
    query_order = json.dumps(["p_DataFolder"] + all_tables)
    model_tmdl = (
        "model Model\n"
        "\tculture: en-US\n"
        "\tdefaultPowerBIDataSourceVersion: powerBI_V3\n"
        "\tsourceQueryCulture: en-US\n"
        "\tdataAccessOptions\n"
        "\t\tlegacyRedirects\n"
        "\t\treturnErrorValuesAsNull\n\n"
        "annotation __PBI_TimeIntelligenceEnabled = 0\n"
        f"annotation PBI_QueryOrder = {query_order}\n\n"
        f"{ref_lines}\n"
        "ref expression p_DataFolder\n\n"
        "ref cultureInfo en-US\n"
    )
    (sm_def_dir / "model.tmdl").write_text(model_tmdl, encoding="utf-8")

    print(f"Updated Semantic Model: {len(all_tables)} tables, {len(RELATIONSHIPS)} relationships, {len(measures)} measures.")


if __name__ == "__main__":
    main()
