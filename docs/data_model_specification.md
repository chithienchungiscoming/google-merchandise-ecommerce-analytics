# Data Model Specification — authoritative v1.0

Fact constellation, Import mode target; specification only. Metric semantics in [dictionary](METRIC_DICTIONARY.md); gates in [acceptance](DATA_VALIDATION_ACCEPTANCE_CRITERIA.md). No direct fact-to-fact relationships in the baseline model. Keys stored as text with unambiguous serialization; do not rely on delimiter concatenation without collision checks.

## 1. Tables, grain and required fields

| Table | Grain / key | Required business and audit fields |
|---|---|---|
| fact_sessions | one eligible W92 user_pseudo_id + ga_session_id; session_key | Raw IDs/text sid, first_observed_session_date, min/max timestamp, start_count, cross_day, touches_start/end, device_key, visitor_type_key, session_number, any-purchase flag/count, identified-order flag/count/revenue, unresolved-event count, presence flags, F3 observed/all-ID/representative terminal timestamps and flags, strict variants, lineage/version |
| fact_orders | one canonical order_key | Entire representative purchase event retained in SQL layer; exported selected fields: session_key/pseudo ID, order_date, first_observed_session_date, representative timestamp/fingerprint, first/last source timestamps, source_event_count, duplicate_count=N−1, STRING/INT counts and ID provenance, USD revenue, source quantity/tax/shipping raw values, derived units/line/unique-product counts, basket_bucket_key, inherited device/visitor, DQ flags |
| fact_order_items | one representative array element; order_key + item_offset | order_key, order_item_key, session_key/pseudo ID, offset, product_key/item_id, raw name/category/brand/variant, display recorded_category_key, quantity, price_usd, item_revenue_usd, order_date + first_observed_session_date, inherited device/visitor/basket keys, representative fingerprint |
| fact_cart_sessions_67d | one eligible composite key reconstructed from W67 events | session_key and period name composite diagnostic key, first_observed_67d_date, full_W92_first_observed_date lineage, W67 min/max/start_count/boundaries, W67 presence, strict/non-strict F4 matched timestamps/flags, observed/identified purchase flags within W67, inherited conformed device/visitor (check W67 consistency) |
| dq_purchase_exceptions | raw unidentified/invalid purchase events; staging/export audit only | Full event/provenance/reason code; no synthetic order key, no model link pretending order identity |

Counts: sessions 360,129; orders 4,918; items 14,615; W67 sessions 271,118. These are baseline assertions, not hardcoded transformation outputs. FKs such as session_key/order_key may remain for audit even without active fact relationships.

`fact_orders` owns authoritative order-level monetary totals. Session-level revenue/count columns are explicitly preaggregated copies for driver measures only; never add revenue across facts. Whole representative event (including items) remains accessible to downstream canonical extraction; exported fact_orders need not contain nested JSON in Power BI.

## 2. Conformed dimensions

| Dimension | Key / rule | Targets |
|---|---|---|
| dim_date | date_key, 92 calendar dates, month/week boundaries, complete-week flag | Source for role-playing reference copies below, no extra active relationships itself |
| dim_session_date | reference copy dim_date; label First-observed Session Date | Sessions, orders, items via W92 first-observed date |
| dim_order_date | reference copy dim_date; label Order Date | Orders and items only |
| dim_cart_date_67d | calendar reference restricted to W67 dates; label First-observed Date within 67d Event Window | W67 diagnostic fact only |
| dim_device | stable dictionary of recorded category; current desktop/mobile/tablet, Unknown reserved | All four facts |
| dim_visitor_type | New / Returning / Unknown keys; stable session-number rule | All four facts |
| dim_product | unique usable item_id; ID preserved as text | Order items only |
| dim_recorded_category | unique usable TRIM label + Unknown, raw field retained in fact | Order items only; not linked to dim_product |
| dim_basket_size | distinct products/order buckets 1 / 2 / 3+; Unknown reserved for violations | Orders and items only; not sessions |

Product display: if exactly one usable name for an ID in representative W92 items, display that name; if >1, use explicit ID-based label “<item_id> — multiple recorded names”, preserve names in detail/audit. No forced canonical brand/category/variant. Include fixed-W92 distinct name/category/brand/variant counts and ambiguity flags. 809 product IDs expected, 1 multi-name and154 multi-usable-category under the documented quality predicates; reconcile count-definition differences if historical T12 counted placeholder categories. Do not hardcode a flag for 154 IDs. Record both raw COUNT DISTINCT categories (T12 reproduction) and usable-category count (exposure metric), which can differ.

Device has exactly one usable value/session in current evidence; choose that value, Unknown if none, violation if >1. Visitor type from validated constant positive session number. No `ANY_VALUE` over conflicting usable values. Optional country adopts same usable-value rule. First-user acquisition/dim_user only when optional gate passes; no session-acquisition dimension in core.

No mandatory dim_user for distinct-user measures: pseudo ID on session fact supports scoped DISTINCTCOUNT. If added, unique pseudo-ID dimension and single-direction links, no whole-window user revenue treated as dynamic measures. Fixed W92 flags must carry snapshot label. A user can appear in New and Returning session segments; do not sum their distinct counts.

## 3. Relationship/filter contract

All listed dimension→fact relationships are 1:* single-direction. No dim_product→orders/sessions, no item→order filter propagation, no fact→fact links, no dim_product↔category bridge. No inactive alternate role on one shared date table in baseline. Date-role copies are physically separate tables; conformed definitions, distinct semantic roles.

Both role dates can filter orders/items if both are selected: this is an AND intersection, valid only on an explicitly labeled audit view. Core pages must prevent accidental intersections. Device and visitor keys are inherited consistently so one conformed slicer filters each fact directly, without fact chain propagation.

Product Orders/Penetration use distinct order_key in filtered item fact. Overall identified-order count still comes from orders fact when no product filter. No bidirectional relationship introduced to fix a measure. Product-selected sessions/CVR/funnel/driver are BLANK/not shown: source does not validate product exposure population. Whole-order revenue for orders containing a selection is not default Product Revenue; if later added it requires explicit order-ID semi-join and nonadditivity label.

## 4. Page/slicer design

| Page | Permitted dates/segments | Measures | Hidden/blocked filters |
|---|---|---|---|
| Commercial order performance (BQ1) | Order Date, device, visitor | Orders/revenue/AOV, order coverage context separately labeled Event Date | Session Date not synced into page; no session rates |
| Revenue driver (BQ1) | First-observed Session Date, device, visitor | All four factors + revenue on session aggregates; matching orders by S-date for reconciliation | Order Date, product, category, basket filters absent; measures guard invalid context |
| Journey/segments (BQ2/BQ3) | First-observed Session Date, device, visitor | Behavioral/identified rates, F3 observed/all-ID/representative, DQ | No order-date or product filters |
| Cart sensitivity | W67 event-window date, device, visitor | W67 counts/F4 and strict difference; W92 comparator separately labeled | No shared/synced W92 date slicer; no combined fact count |
| Product/category/basket (BQ4) | Order Date default; device/visitor; product/recorded category for item panels | Item revenue/units, penetration; whole-basket metrics separate panel with product selection cleared or BLANK | No session/CVR metric; basket buckets not synced to driver/journey |
| Prioritization (BQ5) | Explicit source-context labels | Evidence synthesis references source metrics | No silently changing periods across compared opportunities |

Whole-basket panels use M03/M04 and order-derived counts; when product/category selection active display explanation instead of misleading basket average. Category contribution is over transaction lines; percentages use the denominator contract in dictionary, include Unknown. Date roles never renamed generically “Date” across pages.

## 5. Example filter-context tests (implementation-stage, not executed)

1. **Cross-midnight fixture:** session starts 30 Nov, representative order on 1 Dec, revenue $100. S-date Nov view: one session, one identified purchase session, one order, revenue $100. O-date Dec view: one order/$100. O-date Nov: no order. Driver Nov remains reconciled; commercial Dec has no session-CVR card. An explicit dual-role audit intersection Nov session/Dec order includes the order; hidden old-date selection must not silently exclude it.
2. **Product selection fixture:** order A has P1/P2, order B only P2. P1 penetration=1/2, P2=2/2; summed product order counts=3, total orders=2. Product-filtered session/CVR=BLANK. Item revenue only selected lines; order revenue not multiplied by item count.
3. **Category ambiguity fixture:** same P1 appears under C1 and C2 in separate representative lines. Both labels retained; product dimension one row; category revenue follows lines, not modal remap. Unknown category remains denominator. Quantity/revenue totals unchanged.
4. **Repeated IDs/lines:** duplicate purchase event cannot duplicate order or line quantities. Repeated item_id at two offsets inside representative event remains two rows, unique-products=1 but recorded-lines=2. Item key uniqueness guaranteed by order+offset.
5. **Temporal eligibility fixture:** identified purchase at t=2, view t=3, checkout t=4, unidentified purchase t=5 → observed completion true, both identified terminal completions false. A duplicate usable-ID purchase at t=6 makes all-ID completion true, representative completion false; difference is exposed, not silently treated as new order.
6. **W67 boundary fixture:** session begins 25 Nov, view/cart/checkout/purchase on26 Nov. Included in W67 reconstruction regardless of full session date; W92 path and W67 path may differ. If view only25 Nov, W67 does not inherit that view.
7. **User distinct-count fixture:** one pseudo ID appears on two days/devices and both visitor types; total user count one, not sum of subgroup distinct counts. Optional user snapshot flags do not change meaning under date slicer.
8. **Rate/revenue fixture:** a session has two orders, another none. CVR=1/2; orders/purchasing-session=2. Tree reconciles total revenue; product or basket selection invalidates driver scope instead of changing only order numerator.
9. **Zero denominator/filters:** empty segment and no-purchase period produce BLANK rates/AOV as defined; no infinite/NaN outputs; decomposition suppressed rather than synthetic zero ratios.
10. **Open coverage:** numerator intersects checkout or purchase cohort, including event only sessions outside cohort never increases numerator. Every coverage rate in [0,1].

If model needs a direct fact link later, document precise measure/filter requirement and demonstrate why dimension/measure solution cannot satisfy it; do not add it implicitly during implementation.
