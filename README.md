# Google Merchandise Store — E-commerce Commercial Analytics

![Power BI](https://img.shields.io/badge/Power%20BI-PBIP%20%7C%20TMDL%20%7C%20DAX-F2C811?logo=powerbi&logoColor=black)
![BigQuery](https://img.shields.io/badge/Google%20BigQuery-SQL-4285F4?logo=googlebigquery&logoColor=white)
![GA4](https://img.shields.io/badge/Data%20Source-GA4%20Public%20Dataset-E37400?logo=googleanalytics&logoColor=white)
![Python](https://img.shields.io/badge/Python-Analytics%20%26%20Decomposition-3776AB?logo=python&logoColor=white)

> 🚀 **Live Interactive Web Dashboard:** [**Click here to open the Interactive Dashboard**](https://chithienchungiscoming.github.io/google-merchandise-ecommerce-analytics/dashboard/) *(hosted via GitHub Pages — opens directly in your browser with interactive charts & Power BI gallery)*

---

## Executive Summary

An end-to-end commercial analytics solution built on the **Google Analytics 4 (GA4) BigQuery public e-commerce dataset** for the Google Merchandise Store (`2020-11-01` to `2021-01-31`, 92 days).

**Core Business Question:**
> *How effectively does Google Merchandise Store convert recorded website traffic into identified commercial outcomes, and which opportunities should be prioritized for further investigation?*

### 92-Day Commercial Baseline (`Nov 2020 – Jan 2021`)

| Metric | Value | Scope / Definition |
|---|---:|---|
| **Recorded Order Revenue** | **$340,145.00** | Canonical identified orders (`Session Date` & `Order Date`) |
| **Candidate Sessions** | **360,129** | `270,154` distinct pseudo users |
| **Identified Orders** | **4,918** | Orders with canonical `transaction_id` |
| **Identified-Order Session CVR** | **1.23%** | `4,446` identified purchasing sessions / `360,129` sessions |
| **Average Order Value (AOV)** | **$69.16** | Recorded revenue per identified order |
| **Revenue per Session (RPS)** | **$0.9445** | Recorded revenue / candidate sessions |

---

## Data Architecture & Semantic Model

Raw nested GA4 event tables (`bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`) were extracted, validated, and modeled in **BigQuery SQL** into a **Fact Constellation** schema and imported into a **Power BI Project (PBIP / TMDL)** semantic model.

```mermaid
flowchart LR
    A["GA4 BigQuery Public Dataset<br/>events_* (92 Days)"] --> B["BigQuery SQL Modeling<br/>Staging · Canonical Orders · Sessions"]
    B --> C["Fact Constellation Model<br/>16 Tables · 20 1:M Relationships"]
    C --> D["72 Governed DAX Measures<br/>Shapley · Funnels · Basket · DQ"]
    D --> E["Power BI Report (PBIP/PBIR)<br/>5 Pages + Diagnostics Bookmark"]
    D --> F["Interactive Web Dashboard<br/>dashboard/index.html"]
```

- **16 Tables:** 4 Fact tables (`fact_sessions`, `fact_orders`, `fact_order_items`, `fact_cart_sessions_67d`), 1 Data Quality table (`dq_daily_purchase_coverage`), 9 Dimension tables (including role-playing `dim_session_date`, `dim_order_date`, `dim_cart_date_67d`, and disconnected comparison period selectors `dim_compare_period_a/b`), plus a dedicated `_Measures` table.
- **20 Relationships:** Strictly `One-to-Many`, single-direction cross-filtering, zero fact-to-fact joins.
- **72 Governed DAX Measures:** Documented in [`docs/dax_measure_catalog.md`](docs/dax_measure_catalog.md).

---

## Interactive Power BI Report Preview

The Power BI report is organized into **4 core analytical views** (plus a clean entry screen and a display-only bookmark toggle on the Commercial & Journey page for deep-dive diagnostics).

### 1. Executive Overview
Core commercial KPIs paired with a 13-complete-week Revenue & Identified CVR trend highlighting peak holiday performance (`W06: $59K`) and the late-January tracking anomaly (`W13`).
![Executive Overview](assets/screenshots/02_executive_overview.png)

### 2. Commercial Performance & Conversion Journey
- **Default View:** Ordered **Shapley Revenue Driver Bridge** (`Dec 2020 → Jan 2021`) isolating Sessions, Identified CVR, Orders per Purchasing Session, and AOV contributions alongside the 92-day sequential conversion funnel.
![Commercial & Journey — Default](assets/screenshots/03_commercial_journey_default.png)

- **Diagnostics View (Bookmark Toggle):** 67-day Cart Sensitivity (`View → Cart → Checkout → Purchase`), Open Checkout Event Presence (`Shipping` vs `Payment`), and 92-day Daily Purchase Event ID Coverage.
![Commercial & Journey — Diagnostics](assets/screenshots/04_commercial_journey_diagnostics.png)

### 3. Traffic Composition & Visitor Segments
Side-by-side comparison of **Identified CVR** and **Revenue per Session** across all 6 `Device × Visitor Type` segments (with low-volume flagging for Tablet), monthly revenue contribution, and funnel stage efficiency.
![Traffic & Segments](assets/screenshots/05_traffic_segments.png)

### 4. Product, Category & Basket Economics
Category revenue & order penetration, Top 5 SKUs, fixed 92-day **Pareto concentration** (`Top 20% = 65.50%`), basket size distribution (`1 / 2 / 3+` distinct items), and monthly Returning AOV divergence between Desktop and Mobile.
![Product & Basket](assets/screenshots/06_product_basket.png)

---

## Key Analytical Findings

### 1. Revenue Decline Driven by Conversion Efficiency, Not Traffic Volume
- Recorded revenue fell **`-$102,076` (`-64.22%`)** from December (`$158,956`) to January (`$56,880`), with Revenue per Session dropping **`-59.69%`** (`$1.1920 → $0.4805`).
- **Shapley Decomposition** confirms that **Identified CVR** accounted for **`72.96%` (`-$74,473.43`)** of the revenue drop, while lower session volume contributed only **`12.04%` (`-$12,293.34`)**, AOV **`7.98%` (`-$8,143.26`)**, and Orders per Purchasing Session **`7.02%` (`-$7,165.96`)**.
- The contraction began immediately post-peak (`W06 $59.2K → W09 $10.2K`), followed by a selective recovery in `W12` (`$26.7K`, CVR `1.26%`) prior to the `W13` tracking disruption. Even excluding `W13`, daily revenue (`Jan 1–24`) still declined **`-57.99%`**.

### 2. Funnel Bottleneck Concentrated at `View-to-Checkout`, Not Payment Completion
- `View-to-Checkout` dropped from **`15.05%` (Dec) to `8.96%` (Jan)** (`-6.08 pp`), explaining **`99.5%`** of the within-funnel Observed Purchase Rate decline.
- In the 67-day cart sensitivity window, `Cart → Checkout` recovered in `W12` (`41.24%`), but **`View → Cart` remained depressed at `18.58%`** (vs `33.01%` in `W06`).
- Meanwhile, `Checkout → Observed Purchase` rose (`35.10% → 48.21% → 51.67%`), and `99.94%` (`4,845 / 4,848`) of observed purchasing sessions recorded `add_payment_info`.

### 3. Within-Segment Efficiency Dominates Over Traffic Mix; Returning Traffic Drives Revenue
- **Returning sessions** (`session_number > 1`) represent **`27.46%`** of traffic yet generate **`66.95%`** of revenue (`$227,740`, RPS `$2.303` = **`5.35×` New sessions**), and absorbed **`75.02%` (`-$76,582`)** of the Dec → Jan decline.
- **Mix vs. Within-Segment Decomposition** shows **`92.4%`** of the Dec → Jan Identified CVR drop (`-0.7522 pp` of `-0.8137 pp`) occurred **within segments** rather than from shifts toward Mobile or New traffic (`Device Mix ≈ 0.000 pp`).
- In `W12`, segment trajectories diverged: Returning sessions recovered `Cart → Checkout` (`48.13%`), while **New sessions** increased product views (`22.63%`) but fell to a low of **`13.89%`** on `View → Cart`.

### 4. Category Concentration, Dispersed SKUs, and Divergent Returning AOV
- **Apparel** leads revenue (`$159,198` / `46.81%`, `56.67%` order penetration). At the SKU level, concentration is moderate: **Top 20% (`162 / 809` SKUs) generate `65.50%`** of item revenue, and Top 10 SKUs represent `11.07%`.
- **3+ item baskets** (`42.92%` of orders) drive **`63.40%` of revenue (`$102.15` AOV)**, whereas 1–2 item baskets (`57.08%` of orders) generate only `36.60%`.
- Dec → Jan AOV declined **`-$5.20`** (`$68.75 → $63.55`), driven by fewer units per order (`Quantity Effect -$8.13`) partially offset by higher unit value (`+$2.90`). Crucially, **`Desktop | Returning` AOV fell `-$11.23`** (`3+` basket AOV `$112.71 → $91.32`), while **`Mobile | Returning` AOV rose `+$2.29`**.

---

## Data Quality & Methodology Caveats

To preserve analytical integrity, dataset boundaries are explicitly documented rather than imputed:

1. **Week 13 (`2021-01-25` – `2021-01-31`) Transaction Identification Anomaly:**
   - **Session level (`Session Date`):** `213 / 310` observed purchasing sessions (`68.71%`) lacked a canonical `transaction_id`.
   - **Event level (`Event Date`):** Event ID coverage dropped to `30.03%` (`103 / 343`) in W13, with **`232 / 282` (`82.27%`)** raw purchase events missing `transaction_id` during `Jan 26–31`.
   - The anomaly affected all observed segments uniformly (`67%–70%` gap share across Desktop, Mobile, New, and Returning). Unidentified purchase events are **not** treated as failed payments or lost revenue, and no revenue imputation is applied.
2. **Order vs. Item Revenue Residual:** Total Order Revenue (`$340,145`) differs from Item Revenue (`$340,100`) by **`+$45.00` net** (`$1,031` absolute residual). `Unknown` recorded category accounts for `$7,096`.
3. **Scope Boundaries:** Visitor Type is derived from GA4 `session_number` (not verified repeat customers, as `user_id` is unpopulated). Market Basket Affinity is **deferred** because maximum SKU-pair support across `4,918` orders is only `0.81%` (`40` orders).

---

## Prioritized Recommendations & Next Investigations

| Priority | Focus Area | Evidence-Based Action / Next Investigation |
|---|---|---|
| **High** | **Fix `transaction_id` Tracking Pipeline** | Audit GA4/GTM purchase tag deployment (`Jan 20–31`) against server-side order ledgers to resolve the `W13` `68.71%` session identification gap and restore reporting reliability. |
| **High** | **Diagnose Returning Session CVR Drop** | Combine `Returning` traffic with normalized acquisition channels, promotion calendars, and inventory logs to separate post-holiday seasonality from actionable retention/stock-out issues (`-$76.6K` impact). |
| **High** | **Unblock New-Visitor `View → Cart` Friction** | Extract item-level `view_item` and `add_to_cart` exposure data for `W12` to identify which landing pages, traffic sources, or out-of-stock SKUs drove New `View → Cart` down to `13.89%`. |
| **High** | **Protect `Desktop \| Returning` Basket Depth** | Investigate `3+` basket unit contraction (`4.98 → 3.66` units/order) on Desktop and test tiered cart/free-shipping thresholds rather than hard-coded SKU bundles. |
| **Medium** | **Grow 1–2 Item Baskets into 3+ Tier** | Run controlled cart cross-sell A/B tests using high-penetration categories (`Apparel`) and attachment items (`Camp Mug 4.07%`, `Beanie 3.80%`) while monitoring margin and cart abandonment. |
| **Medium** | **Audit Low-Engagement Traffic (`W08–W10`)** | Analyze landing page and campaign quality behind the `+42%` session spike in `W10` where `View Item` entry dropped to `15.28%`. |

---

## Repository Structure

```text
├── assets/
│   └── screenshots/          # High-resolution 16:9 Power BI Desktop screenshots
├── dashboard/
│   └── index.html            # Standalone interactive web dashboard (GitHub Pages ready)
├── docs/
│   ├── analytical_scope.md
│   ├── data_model_specification.md
│   ├── metric_dictionary.md
│   └── dax_measure_catalog.md
├── powerbi/                  # Power BI Project (.pbip), PBIR Report & TMDL Semantic Model
├── scripts/                  # Python scripts for Shapley decomposition & model automation
├── sql/
│   ├── 01_data_exploration/
│   ├── 02_data_quality_checks/
│   └── 03_data_modeling/
├── .gitignore
└── README.md
```

---

## How to Reproduce

1. **BigQuery SQL Pipeline:** Run the queries in [`sql/03_data_modeling/`](sql/03_data_modeling/) sequentially in Google BigQuery (US region, Sandbox compatible) against `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` and export the modeled tables as CSVs to a local folder.
2. **Open in Power BI Desktop:**
   - Open [`powerbi/Google Merchandise Store - Commercial Analytics.pbip`](powerbi/Google%20Merchandise%20Store%20-%20Commercial%20Analytics.pbip) in Power BI Desktop (`2.153+` with PBIP/PBIR enabled).
   - Go to **Transform data → Edit parameters**, update `p_DataFolder` to your local exported CSV directory, and click **Refresh**.
3. **Interactive Web Dashboard:** Open the live dashboard directly in any browser at [**https://chithienchungiscoming.github.io/google-merchandise-ecommerce-analytics/dashboard/**](https://chithienchungiscoming.github.io/google-merchandise-ecommerce-analytics/dashboard/).
