# Metric Dictionary — authoritative v1.0

Effective 2026-12-08. Scope/authority: [final scope](FINAL_ANALYTICAL_SCOPE.md). Implementation dependencies: [plan](PHASE_3_IMPLEMENTATION_PLAN.md). Physical filters: [model](DATA_MODEL_SPECIFICATION.md). Expected full-period outputs: [acceptance](DATA_VALIDATION_ACCEPTANCE_CRITERIA.md).

## 1. Shared contracts

- Window W92 = source suffix 20201101–20210131; W67 = 20201126–20210131. W67 filters EVENTS before reconstructing paths. Do not filter completed W92 flags by first-observed session date to emulate W67.
- Eligible session = usable user_pseudo_id + exactly one integer ga_session_id >0; user+sid is composite key, date excluded. Current evidence all events eligible. Future violations retained in exceptions, never silently coerced. STRING pseudo IDs preserved.
- Usable label = not NULL and LOWER(TRIM(value)) not in ['', '(not set)', '<other>', '(data deleted)']; direct/none/organic/referral special labels remain usable. Retain raw values separately. Placeholder rules applied to IDs do not lower-case the surviving ID value.
- Canonical order ID: valid STRING transaction_id, else INT64 CAST AS STRING; exactly one parameter key, supported typed value. No float/double ID fallback, zero padding, numeric cast of STRING IDs or ecommerce-ID fallback. Multi-typed/key conflict is exception, not hidden by MAX. Current evidence STRING and INT64 populations disjoint.
- Identified order = one canonical ID among purchase events, with whole earliest representative purchase event (deterministic full-record tie-break). Missing-ID purchases never become orders. Orders are identified telemetry, not backend confirmed financial transactions.
- Money: source USD reported amounts; revenue finite and nonnegative under current baseline. Preserve precision, round only display to 2 decimals. Do not add tax/shipping, infer inclusions, impute economic zero or allocate order/item residual. No refunds/net-sales claim.
- Device/visitor type inherited consistently from session onto order/items. `ga_session_number=1`: New session; >1: Returning session; invalid/conflicting values are Unknown/exception. Not first observed user in the sample.
- Missing metadata → explicit Unknown for display, raw NULL/placeholder reason preserved. No replacement of missing monetary values by 0 in valid-order data; a session with NO identified orders legitimately has count=0 and recorded identified revenue=0.
- Every reported metric records window, population, date role, filters, numerator/denominator and governance version. Ratios computed from totals, not averaged subgroup rates. DISTINCTCOUNT recomputed in current context, never SUM daily unique users.

## 2. Date/filter contexts

**O context (order performance):** order_date = representative event_date. Slicers Order Date, conformed device/visitor, optionally vetted dimensions. Revenue/AOV/product/category sales use this role by default. No Candidate Sessions or session CVR under Order Date-only context.

**S context (traffic/driver/journey):** first_observed_session_date = MIN(event_date) across W92 eligible events, including no-start sessions. Use this date role for the complete driver tree. Orders/items assigned this session date for S-context commercial reconciliation; do not mix O-date revenue with S-date session denominator. Date label is First-observed Session Date, not asserted actual start date.

**C67 context:** sessions reconstructed from W67 events; date = first observed event_date WITHIN W67. Distinct W67 universe, flags and denominators. Period totals are not additive with W92. Keep full-session first-observed date as lineage, not W67 eligibility.

Product/category filters apply only to line-based sales/penetration metrics. They cannot define a session exposure population. Session/CVR/funnel/driver measures are inapplicable under such filters; hide or return BLANK with explanation. Basket measures have explicit subset semantics below.

## 3. Commercial and traffic metrics

| ID / metric | Numerator / denominator and source grain | Eligible context / baseline | Governance |
|---|---|---|---|
| M01 Candidate Sessions | COUNTROWS(fact_sessions), one eligible key | S/W92: 360,129 | Additive only across disjoint session partitions |
| M02 Distinct Pseudo Users | DISTINCTCOUNT(session.user_pseudo_id) | S/W92: 270,154 | Cookie/browser identifiers, nonadditive; not verified people |
| M03 Identified Orders | COUNTROWS(fact_orders) | O or S: 4,918 | Additive across exclusive order attributes; no product slicing of this measure |
| M04 Recorded Order Revenue | SUM(order.purchase_revenue_usd) | O or S: $340,145 | Do not sum after item join; no accounting/tax/shipping assertion |
| M05 AOV | M04 / M03 | O or S: $69.163278… | Same order population; zero denominator → BLANK |
| M06 Observed Purchasing Sessions | COUNT sessions with any purchase event | S: 4,848 | Includes unresolved events; no confirmed-order claim |
| M07 Identified-order Purchasing Sessions | COUNT sessions with >=1 canonical identified order | S: 4,446 | Derive commercial counts from canonical orders, not raw event count |
| M08 Observed Purchasing Session Rate | M06 / M01 | S: 1.346184…% | Behavioral rate |
| M09 Identified-order Session CVR | M07 / M01 | S: 1.234558…% | Commercial companion; no funnel-entry requirement |
| M10 Orders / Identified-order Purchasing Session | M03 in S context / M07 | S: 1.106163… | Needed for revenue identity; not orders/session |
| M11 Revenue / Session | M04 in S context / M01 | S: $0.944509… | Same session population/date role |
| M12 Orders / Session | M03 in S context / M01 | S: 0.0136562… | Equals M09×M10 |
| M13 Session Identification Gap | M06−M07; share = gap/M06 | S: 402 sessions | Sessions with purchases but no identified order; not count of missing orders |
| M14 Unidentified Purchase Events | COUNT raw purchase events with unusable canonical ID | Event Date: 450, recorded USD=0 | Keep event-grain DQ; Nov56/Dec94/Jan300. Never call 450 orders |
| M15 New / Returning Session Share | sessions per visitor type / M01 | S: 261,238 / 98,891 | Not new/returning customers; group rates on same context |

DQ event-date overlays must be visibly labeled Event Date; not combined arithmetically with S-date rates. At full period totals align, but daily roles differ.

## 4. Sequential funnel contracts

Algorithm: starting with earliest entry event, find earliest eligible timestamp strictly after (strict) or at/after (non-strict) prior matched timestamp, repeatedly. This finds a valid subsequence with loops allowed, not independent MIN(timestamp) comparisons. No additional 30-minute rule or cross-session stitching. All events remain within eligible key and selected event window.

Primary 3-step uses nondecreasing timestamps (`>=`) with strict sensitivity; existing any-purchase results identical. Path entry = view_item, next=begin_checkout, terminal=purchase. Strict/non-strict refers to order of timestamps, not certainty of within-timestamp physical order.

| Outcome | Terminal timestamps | Definition / interpretation |
|---|---|---|
| F3-observed | ALL purchase-event timestamps in session | Behavioral path; W92 77,020 views →10,807 qualified checkouts →4,688 completions |
| F3-identified-observed | ALL purchase-event timestamps carrying a usable canonical ID belonging to a canonical identified order in that session | Primary identified-terminal diagnostic. Repeat sends may supply a later qualifying timestamp; flag and disclose dependency |
| F3-identified-representative | ONLY representative canonical-order timestamps in that session | Conservative duplicate-timestamp sensitivity. Compare with F3-identified-observed on same steps/window/tie policy |

Implement separate arrays/flags; never `F3-observed_completed AND has_identified_order` as shortcut. Step1/step2 denominators shared across terminal variants. Representative completion must be subset of all-usable-ID completion, itself subset of any-purchase completion. Exact new terminal counts are NOT known yet. Primary identified metric is labeled “identified-ID event sequence completion”, not evidence order was first placed after checkout. Publish representative comparison and count difference, with examples if material.

Step conversion = qualified next-step sessions / qualified prior-step sessions. Entry completion = terminal sessions / view sessions. Purchase coverage = observed terminal sessions / M06 (96.70% baseline), not conversion. F3 observed completion/view=6.086731…%; qualified checkout→observed purchase=43.379291…%. These are not M09. Report outside-path sessions relative to the corresponding observed or identified cohort, not mixed populations.

F4 cart supporting = view→cart→checkout→purchase on W67; same subsequence engine and observed purchase terminal; `>=` primary, `>` sensitivity. W67 all-candidate sessions=271,118; non-strict path=55,502→14,561→5,179→2,738. W92 F4 is comparison only, not presumed complete cart tracking. Do not globally exclude no-session_start keys.

Open checkout coverage = COUNT(DISTINCT keys in C AND with event E)/COUNT(keys in C), where C is explicitly `has_begin_checkout`, `has_observed_purchase` or `has_identified_purchase` within the SAME window. E shipping/payment presence, no chronology implied. Do not divide independent event-presence volumes. Zero denominator→BLANK. Single- or multi-start exclusion and boundary exclusion are sensitivity only, not default cleaning.

## 5. Product, category and basket contracts

Source = fact_order_items from representative whole orders only; full-period 14,615 item elements, 21,416 units, item revenue $340,100. Order revenue remains $340,145. Net residual $45 retained as diagnostic, never distributed to products.

| ID / metric | Formula / grain | Filter and interpretation |
|---|---|---|
| P01 Recorded Units | SUM(line.quantity) | O or S; product and recorded-line-category filters supported |
| P02 Recorded Item Revenue | SUM(line.item_revenue_usd) | O or S; same supported filters; not order revenue |
| P03 Orders Containing Selection | DISTINCTCOUNT(filtered lines.order_key) | Product/category penetration numerator; nonadditive across products/categories |
| P04 Order Penetration | P03 / all identified orders in same date/device/visitor context with product/category filters removed | State selection; multi-product selection means contains ANY selected product, not ALL |
| P05 Product/Recorded Category Contribution | P02 for selection / P02 with product/category filters removed, retaining time/device/visitor | Unknown included in denominator; label recorded category, not official taxonomy |
| P06 Average Units per Basket | SUM(order-level units)/M03 | No product/category filter; baseline 4.354616… |
| P07 Average Recorded Lines per Basket | SUM(order.item_line_count)/M03 | Baseline 14,615/4,918=2.971736…; line=recorded array element, NOT distinct SKU |
| P08 Unique Products / Basket | AVG(order distinct item_id count) | New derived result; no expected number preassigned |
| P09 Basket Performance | Orders, order revenue, AOV by distinct-product-count bucket: 1, 2, 3+ | Buckets mutually exclusive, derived AFTER order dedup; separate multi-unit flag total_units>1. Never confuse units, lines, SKUs |
| P10 Multi-category Product Exposure | item revenue for IDs with >1 usable recorded category / total item revenue | Determine ambiguity on full W92 representative line history; numerator responds to reporting context, flag fixed to W92. Report amount/share + distinct affected IDs; category missing share separately |

Basket whole-order metrics under product slicer: default BLANK/not applicable. Optional “whole baskets containing selected products” requires explicit semi-join set of order IDs, whole-basket sums and distinct denominator; do not divide selected-line units by all-order count and call basket size. Category dimension is a dictionary of recorded labels; normalize TRIM and placeholders only, no case-fold merging of otherwise valid labels or path parsing without later governed mapping. Item name/brand/variant raw snapshots preserved; display ambiguity flags retained.

## 6. Revenue driver tree and temporal decomposition

In S context: R = S × (P_id/S) × (O/P_id) × (R/O). S=360,129; P_id=4,446; O=4,918; R=$340,145. Use fact_sessions' canonical-order aggregates for all factors; no join fanout. Device/visitor and date filters identical. No product/order-date-only filters for driver page. Observed rate M08 is a separate diagnostic, not interchangeable with identified CVR.

Temporal reporting: daily trends, full calendar-month observed totals (Nov/Dec/Jan), and adjacent complete Monday–Sunday weeks within W92. Partial first/last weeks labeled and excluded from default WoW driver comparison; no annualization. Month lengths differ: show days and revenue/day alongside totals, keep decomposition explicitly totals-based. No seasonality/causality inference from three months.

Decomposition standard: exact symmetric Shapley decomposition of four factors (S, identified CVR, orders/purchasing-session, AOV) between periods A/B. For factor i average its marginal change over all 24 factor substitution orders (or equivalent subset-weighted expression). Contributions sum to R_B−R_A; report dollars and optionally share of change when nonzero. This is an accounting identity explanation, not causal attribution. Do not use one arbitrary substitution order as definitive driver ranking. Input factors unrounded.

If either period has S=0, P_id=0 or O=0, ratio-based decomposition is undefined: show revenue/count change and “insufficient purchasing population for factor decomposition”; do not insert AOV=0 or invent missing ratio. No extra analysis scope needed to handle these cases.

## 7. Optional metrics and governance gates

Geo uses vetted session country/Unknown. First-user acquisition only after tuple stability/coverage gates; no event-derived session proxy in core. Repeat profile: >=2 canonical orders/user within W92, with same-session-multiple and >=2 purchasing sessions as overlapping flags; do not label their complement as all cross-session buyers. Co-occurrence uses unordered distinct product pairs per order (no self-pairs/duplicate quantities), denominator eligible orders. Conditional scenarios use commercial identity with explicit assumptions, never causal lift and never sum overlapping opportunities. These are optional, not required implementations.
