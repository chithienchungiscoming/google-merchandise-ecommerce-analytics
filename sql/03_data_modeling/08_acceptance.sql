-- GoogleSQL | US | Phase 3.2 Step 8: Automated Data Validation & Acceptance Suite (A01-A11, N01-N13)
-- Run ID: p3_r20261208_01 | Governance: v1.0
-- Returns one row per acceptance gate with measured values.

WITH
  stg_stats AS (
    SELECT
      COUNT(*) AS source_events,
      COUNTIF(is_session_eligible) AS eligible_events,
      COUNTIF(NOT is_session_eligible) AS ineligible_events,
      COUNT(DISTINCT IF(is_session_eligible, user_pseudo_id, NULL)) AS distinct_pseudo_users,
      COUNT(DISTINCT IF(is_session_eligible, session_key, NULL)) AS distinct_session_keys,
      COUNT(DISTINCT IF(is_session_eligible, TO_JSON_STRING(STRUCT(user_pseudo_id, ga_session_id)), NULL)) AS distinct_session_structs,
      COUNTIF(event_name = 'purchase') AS raw_purchase_events,
      COUNTIF(event_name = 'purchase' AND canonical_transaction_id IS NOT NULL) AS identified_purchase_events,
      COUNTIF(event_name = 'purchase' AND canonical_transaction_id IS NULL) AS unidentified_purchase_events,
      COUNTIF(event_name = 'purchase' AND canonical_tx_id_source = 'STRING') AS purchase_string_ids,
      COUNTIF(event_name = 'purchase' AND canonical_tx_id_source = 'INT64') AS purchase_int64_ids,
      SUM(IF(event_name = 'purchase', ecommerce.purchase_revenue_in_usd, 0.0)) AS raw_purchase_usd
    FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed`
  ),
  sess_stats AS (
    SELECT
      COUNT(*) AS candidate_sessions,
      COUNT(DISTINCT session_key) AS distinct_session_keys,
      COUNTIF(has_session_start) AS sessions_with_start,
      COUNTIF(has_multi_session_start) AS multi_start_sessions,
      COUNTIF(NOT has_session_start) AS no_start_sessions,
      COUNTIF(is_cross_day) AS cross_day_sessions,
      COUNTIF(touches_start_boundary OR touches_end_boundary) AS boundary_union_sessions,
      COUNTIF(has_observed_purchase) AS observed_purchasing_sessions,
      COUNTIF(has_identified_order) AS identified_purchasing_sessions,
      SUM(identified_order_count) AS session_sum_orders,
      SUM(identified_order_revenue_usd) AS session_sum_revenue,
      -- F3 Observed
      COUNTIF(f3_step1_view) AS f3_step1_view,
      COUNTIF(f3_nonstrict_step2_checkout) AS f3_ns_step2_checkout,
      COUNTIF(f3_strict_step2_checkout) AS f3_s_step2_checkout,
      COUNTIF(f3_obs_nonstrict_complete) AS f3_obs_ns_complete,
      COUNTIF(f3_obs_strict_complete) AS f3_obs_s_complete,
      -- F3 Identified Observed
      COUNTIF(f3_id_obs_nonstrict_complete) AS f3_id_obs_ns_complete,
      COUNTIF(f3_id_obs_strict_complete) AS f3_id_obs_s_complete,
      -- F3 Identified Representative
      COUNTIF(f3_id_rep_nonstrict_complete) AS f3_id_rep_ns_complete,
      COUNTIF(f3_id_rep_strict_complete) AS f3_id_rep_s_complete,
      -- Subset invariant violations (must be 0)
      COUNTIF(f3_id_rep_nonstrict_complete AND NOT f3_id_obs_nonstrict_complete) AS viol_rep_not_in_id_obs_ns,
      COUNTIF(f3_id_obs_nonstrict_complete AND NOT f3_obs_nonstrict_complete) AS viol_id_obs_not_in_obs_ns,
      COUNTIF(f3_id_rep_strict_complete AND NOT f3_id_obs_strict_complete) AS viol_rep_not_in_id_obs_s,
      COUNTIF(f3_id_obs_strict_complete AND NOT f3_obs_strict_complete) AS viol_id_obs_not_in_obs_s,
      -- Device & Visitor counts
      COUNTIF(device_key = 'desktop') AS dev_desktop,
      COUNTIF(device_key = 'mobile') AS dev_mobile,
      COUNTIF(device_key = 'tablet') AS dev_tablet,
      COUNTIF(device_key = 'Unknown') AS dev_unknown,
      COUNTIF(device_key = 'CONFLICT_EXCEPTION') AS dev_conflict,
      COUNTIF(visitor_type_key = 'New') AS vis_new,
      COUNTIF(visitor_type_key = 'Returning') AS vis_returning,
      COUNTIF(visitor_type_key = 'Unknown') AS vis_unknown
    FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_sessions`
  ),
  order_stats AS (
    SELECT
      COUNT(*) AS identified_orders,
      COUNT(DISTINCT order_key) AS distinct_order_keys,
      COUNTIF(has_identity_or_revenue_conflict) AS conflict_orders,
      SUM(source_event_count) AS sum_source_events,
      SUM(duplicate_count) AS sum_duplicates,
      SUM(purchase_revenue_usd) AS recorded_order_revenue_usd,
      SUM(order_item_revenue_usd) AS sum_order_item_revenue_usd,
      SUM(order_item_residual_usd) AS net_order_item_residual_usd,
      SUM(ABS(order_item_residual_usd)) AS sum_abs_residual_usd,
      COUNTIF(ABS(order_item_residual_usd) > 0.01) AS rep_mismatch_orders,
      COUNTIF(order_item_residual_usd IS NULL OR IS_NAN(order_item_residual_usd) OR IS_INF(order_item_residual_usd)) AS nonfinite_residual_orders,
      SUM(order_units) AS sum_order_units,
      SUM(order_item_line_count) AS sum_order_lines,
      COUNTIF(basket_bucket_key = 'Unknown') AS unknown_basket_orders
    FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_orders`
  ),
  item_stats AS (
    SELECT
      COUNT(*) AS rep_item_rows,
      COUNT(DISTINCT order_item_key) AS distinct_order_item_keys,
      SUM(quantity) AS recorded_units,
      SUM(item_revenue_usd) AS recorded_item_revenue_usd,
      COUNT(DISTINCT IF(product_key != 'Unknown', product_key, NULL)) AS distinct_usable_products,
      COUNTIF(product_key = 'Unknown') AS unknown_product_rows,
      COUNTIF(recorded_category_key = 'Unknown') AS missing_category_rows,
      SUM(IF(recorded_category_key = 'Unknown', item_revenue_usd, 0.0)) AS missing_category_revenue_usd,
      COUNTIF(raw_item_brand IS NULL OR LOWER(TRIM(raw_item_brand)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_brand_rows
    FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items`
  ),
  prod_exposure AS (
    SELECT
      COUNT(*) AS dim_product_rows,
      COUNT(DISTINCT product_key) AS distinct_dim_product_keys,
      COUNTIF(is_multi_name) AS multi_name_products,
      COUNTIF(is_multi_raw_category) AS multi_raw_category_products,
      COUNTIF(is_multi_usable_category) AS multi_usable_category_products,
      SUM(IF(is_multi_usable_category, w92_rep_item_revenue_usd, 0.0)) AS multi_usable_cat_exposed_rev_usd,
      SUM(w92_rep_item_revenue_usd) AS total_dim_prod_rev_usd
    FROM `e-commerce-analytics-516910.p3_r20261208_01.dim_product`
  ),
  w67_stats AS (
    SELECT
      COUNT(*) AS w67_sessions,
      COUNT(DISTINCT cart_session_key) AS distinct_w67_keys,
      COUNTIF(has_observed_purchase) AS w67_observed_purchase,
      COUNTIF(has_identified_purchase_in_w67) AS w67_identified_purchase,
      COUNTIF(f4_step1_view) AS w67_f4_step1_view,
      COUNTIF(f4_nonstrict_step2_cart) AS w67_f4_ns_step2_cart,
      COUNTIF(f4_nonstrict_step3_checkout) AS w67_f4_ns_step3_checkout,
      COUNTIF(f4_nonstrict_step4_purchase) AS w67_f4_ns_step4_purchase,
      COUNTIF(f4_strict_step2_cart) AS w67_f4_s_step2_cart,
      COUNTIF(f4_strict_step3_checkout) AS w67_f4_s_step3_checkout,
      COUNTIF(f4_strict_step4_purchase) AS w67_f4_s_step4_purchase,
      COUNTIF(w67_touches_start_boundary OR w67_touches_end_boundary) AS w67_boundary_union
    FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_cart_sessions_67d`
  ),
  fk_checks AS (
    SELECT
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_orders` o LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.fact_sessions` s USING (session_key) WHERE s.session_key IS NULL) AS orphan_orders_session,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items` i LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.fact_orders` o USING (order_key) WHERE o.order_key IS NULL) AS orphan_items_order,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items` i LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.dim_product` p USING (product_key) WHERE p.product_key IS NULL) AS orphan_items_product,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items` i LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.dim_recorded_category` c USING (recorded_category_key) WHERE c.recorded_category_key IS NULL) AS orphan_items_category,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_sessions` s LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.dim_session_date` d ON s.first_observed_session_date = d.session_date_key WHERE d.session_date_key IS NULL) AS orphan_sessions_date,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_orders` o LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.dim_order_date` d ON o.order_date = d.order_date_key WHERE d.order_date_key IS NULL) AS orphan_orders_date,
      (SELECT COUNT(*) FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_cart_sessions_67d` w LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.dim_cart_date_67d` d ON w.first_observed_67d_date = d.cart_date_67d_key WHERE d.cart_date_67d_key IS NULL) AS orphan_w67_date
  )
SELECT 'A01' AS gate_id, 'Source and Session Universe' AS gate_name,
  IF(st.source_events = 4295584 AND st.ineligible_events = 0 AND ss.candidate_sessions = 360129 AND st.distinct_pseudo_users = 270154 AND st.distinct_session_keys = st.distinct_session_structs, 'PASS', 'FAIL') AS status,
  TO_JSON_STRING(STRUCT(st.source_events, st.ineligible_events, ss.candidate_sessions, st.distinct_pseudo_users, st.distinct_session_keys, st.distinct_session_structs)) AS details
FROM stg_stats st, sess_stats ss
UNION ALL
SELECT 'A02_A05', 'Transaction ID Recovery & Unidentified Events',
  IF(st.raw_purchase_events = 5692 AND st.identified_purchase_events = 5242 AND st.unidentified_purchase_events = 450 AND st.purchase_string_ids = 4786 AND st.purchase_int64_ids = 456, 'PASS', 'FAIL'),
  TO_JSON_STRING(STRUCT(st.raw_purchase_events, st.identified_purchase_events, st.unidentified_purchase_events, st.purchase_string_ids, st.purchase_int64_ids, st.raw_purchase_usd))
FROM stg_stats st
UNION ALL
SELECT 'A03_A04_N01', 'Order Grain, Revenue & Canonical Provenance',
  IF(os.identified_orders = 4918 AND os.distinct_order_keys = 4918 AND os.conflict_orders = 0 AND os.sum_source_events = 5242 AND os.sum_duplicates = 324 AND ABS(os.recorded_order_revenue_usd - 340145.0) <= 0.01 AND ABS(ss.session_sum_revenue - os.recorded_order_revenue_usd) <= 0.01 AND ss.session_sum_orders = os.identified_orders, 'PASS', 'FAIL'),
  TO_JSON_STRING(STRUCT(os.identified_orders, os.conflict_orders, os.sum_source_events, os.sum_duplicates, os.recorded_order_revenue_usd, ss.session_sum_orders, ss.session_sum_revenue))
FROM order_stats os, sess_stats ss
UNION ALL
SELECT 'A06_A07_N02_N03', 'Session Outcomes & All Three F3 Terminals',
  IF(ss.observed_purchasing_sessions = 4848 AND ss.identified_purchasing_sessions = 4446 AND ss.f3_step1_view = 77020 AND ss.f3_ns_step2_checkout = 10807 AND ss.f3_obs_ns_complete = 4688 AND ss.f3_obs_s_complete = 4688 AND ss.viol_rep_not_in_id_obs_ns = 0 AND ss.viol_id_obs_not_in_obs_ns = 0 AND ss.viol_rep_not_in_id_obs_s = 0 AND ss.viol_id_obs_not_in_obs_s = 0, 'PASS', 'FAIL'),
  TO_JSON_STRING(STRUCT(ss.observed_purchasing_sessions, ss.identified_purchasing_sessions, ss.sessions_with_start, ss.multi_start_sessions, ss.no_start_sessions, ss.cross_day_sessions, ss.boundary_union_sessions, ss.f3_step1_view, ss.f3_ns_step2_checkout, ss.f3_s_step2_checkout, ss.f3_obs_ns_complete, ss.f3_id_obs_ns_complete, ss.f3_id_rep_ns_complete, ss.f3_obs_s_complete, ss.f3_id_obs_s_complete, ss.f3_id_rep_s_complete, ss.viol_rep_not_in_id_obs_ns, ss.viol_id_obs_not_in_obs_ns))
FROM sess_stats ss
UNION ALL
SELECT 'A08_N08', 'W67 Event-Window Cart Sensitivity',
  IF(w.w67_sessions = 271118 AND w.w67_observed_purchase = 3626 AND w.w67_identified_purchase = 3256 AND w.w67_f4_step1_view = 55502 AND w.w67_f4_ns_step2_cart = 14561 AND w.w67_f4_ns_step3_checkout = 5179 AND w.w67_f4_ns_step4_purchase = 2738 AND w.w67_f4_s_step2_cart = 13814 AND w.w67_f4_s_step3_checkout = 4962 AND w.w67_f4_s_step4_purchase = 2684, 'PASS', 'FAIL'),
  TO_JSON_STRING(w)
FROM w67_stats w
UNION ALL
SELECT 'A09_A11_N07_N13', 'Representative Items, Residuals & Basket Partition',
  IF(it.rep_item_rows = 14615 AND it.distinct_order_item_keys = 14615 AND it.recorded_units = 21416 AND ABS(it.recorded_item_revenue_usd - 340100.0) <= 0.01 AND ABS(os.net_order_item_residual_usd - 45.0) <= 0.01 AND os.nonfinite_residual_orders = 0 AND os.sum_order_units = it.recorded_units AND os.sum_order_lines = it.rep_item_rows AND os.unknown_basket_orders = 0, 'PASS', 'FAIL'),
  TO_JSON_STRING(STRUCT(it.rep_item_rows, it.recorded_units, it.recorded_item_revenue_usd, os.net_order_item_residual_usd, os.sum_abs_residual_usd, os.rep_mismatch_orders, os.nonfinite_residual_orders, os.unknown_basket_orders))
FROM item_stats it, order_stats os
UNION ALL
SELECT 'A10_N05_N06', 'Dimensions, Product Display & Category Exposure',
  IF(ss.dev_desktop = 208942 AND ss.dev_mobile = 143185 AND ss.dev_tablet = 8002 AND ss.dev_conflict = 0 AND ss.vis_new = 261238 AND ss.vis_returning = 98891 AND pe.dim_product_rows = 809 AND pe.distinct_dim_product_keys = 809, 'PASS', 'FAIL'),
  TO_JSON_STRING(STRUCT(ss.dev_desktop, ss.dev_mobile, ss.dev_tablet, ss.dev_unknown, ss.vis_new, ss.vis_returning, ss.vis_unknown, pe.dim_product_rows, pe.multi_name_products, pe.multi_raw_category_products, pe.multi_usable_category_products, pe.multi_usable_cat_exposed_rev_usd, ROUND(100 * SAFE_DIVIDE(pe.multi_usable_cat_exposed_rev_usd, pe.total_dim_prod_rev_usd), 2) AS multi_usable_cat_rev_pct, it.missing_category_rows, it.missing_category_revenue_usd, it.unusable_brand_rows))
FROM sess_stats ss, prod_exposure pe, item_stats it
UNION ALL
SELECT 'N10', 'PK Uniqueness & FK Completeness',
  IF(fk.orphan_orders_session = 0 AND fk.orphan_items_order = 0 AND fk.orphan_items_product = 0 AND fk.orphan_items_category = 0 AND fk.orphan_sessions_date = 0 AND fk.orphan_orders_date = 0 AND fk.orphan_w67_date = 0 AND ss.candidate_sessions = ss.distinct_session_keys AND os.identified_orders = os.distinct_order_keys AND it.rep_item_rows = it.distinct_order_item_keys, 'PASS', 'FAIL'),
  TO_JSON_STRING(fk)
FROM fk_checks fk, sess_stats ss, order_stats os, item_stats it
ORDER BY gate_id;
