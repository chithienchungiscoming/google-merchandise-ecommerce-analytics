"""Generate POWER_BI_MEASURE_CATALOG.md from governed measure definitions in build_semantic_model.py."""

from __future__ import annotations

import re
from pathlib import Path
from build_semantic_model import get_governed_measures

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "POWER_BI_MEASURE_CATALOG.md"

FOLDER_CONTEXT = {
    "01 Commercial Performance": (
        "S-context (`dim_session_date`, `dim_device`, `dim_visitor_type`); Order measures (`Recorded Order Revenue`, `Identified Orders`, `Average Order Value`) also support O-context (`dim_order_date`) and `dim_basket_size`.",
        "Do not sum `DISTINCTCOUNT` across segments; do not mix O-date orders with S-date sessions; `Identified Orders` returns `BLANK()` under product/category filters."
    ),
    "02 Revenue Driver Tree & Shapley": (
        "S-context only (`dim_session_date`, `dim_device`, `dim_visitor_type`) + disconnected `dim_compare_period_a` / `dim_compare_period_b` for Shapley.",
        "Arithmetic accounting identity (`R = S * CVR * (O/P) * AOV`), NOT causal attribution. Returns `BLANK()` under `dim_order_date`, product, category, or basket filters. Partial weeks suppressed."
    ),
    "03 Conversion Journey (W92 F3 & Open Coverage)": (
        "S-context (`dim_session_date`, `dim_device`, `dim_visitor_type`).",
        "Uses SQL-verified sequential flags. Missing `add_shipping_info` / `add_payment_info` is NOT confirmed abandonment. Returns `BLANK()` under O-date, W67, product, category, or basket filters."
    ),
    "04 Cart Sensitivity (W67 F4)": (
        "C67 event-window context (`dim_cart_date_67d`, `dim_device`, `dim_visitor_type`).",
        "Separate 67-day universe (`2020-11-26`..`2021-01-31`). Never add to W92 sessions. Returns `BLANK()` under W92 date, product, category, or basket filters."
    ),
    "05 Product, Category & Basket": (
        "O-context (`dim_order_date`) or S-context (`dim_session_date`), `dim_device`, `dim_visitor_type`, `dim_basket_size`; line measures also support `dim_product` and `dim_recorded_category`.",
        "`Recorded Item Revenue` ($340,100) must NEVER be added to `Recorded Order Revenue` ($340,145). Whole-basket averages return `BLANK()` under product/category filters. No product CVR."
    ),
    "06 Data Quality & Diagnostics": (
        "DQ measures: Event Date (`dq_daily_purchase_coverage[event_date]`, `dim_device`, `dim_visitor_type`). Residual diagnostics: O-context or S-context without product/category filters.",
        "Event-grain DQ counts (450 unidentified events, $0) must NOT be mixed with Session/Order Date rates or called orders."
    ),
}


def extract_ref(desc: str) -> str:
    m = re.match(r"^(M\d+|P\d+|N\d+|F\d+[^:]*|Driver[^:]*|W\d+[^:]*)", desc)
    return m.group(1) if m else "METRIC_DICTIONARY.md"


def main() -> None:
    measures = get_governed_measures()
    lines = [
        "# Power BI Governed Measure Catalog",
        "",
        "**Run ID:** `p3_r20261208_01` · **Governance:** `v1.0` · **Total Measures:** " + str(len(measures)),
        "**Table:** `_Measures` in [Google Merchandise Store - Commercial Analytics.pbip](powerbi/Google%20Merchandise%20Store%20-%20Commercial%20Analytics.pbip)",
        "",
    ]
    current_folder = None
    for item in measures:
        if item["folder"] != current_folder:
            current_folder = item["folder"]
            ctx, lim = FOLDER_CONTEXT[current_folder]
            lines.extend([
                f"## {current_folder}",
                "",
                f"- **Valid Filter Context:** {ctx}",
                f"- **Interpretation Limitations:** {lim}",
                "",
                "| Measure Name | Metric Ref | Business Definition | DAX Formula |",
                "|---|---|---|---|",
            ])
        ref = extract_ref(item["desc"])
        dax_escaped = item["dax"].replace("|", "\\|")
        desc_escaped = item["desc"].replace("|", "\\|")
        lines.append(f"| `{item['name']}` | {ref} | {desc_escaped} | `{dax_escaped}` |")
    lines.append("")
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT} with {len(measures)} measures.")


if __name__ == "__main__":
    main()
