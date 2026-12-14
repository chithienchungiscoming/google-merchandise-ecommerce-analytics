-- GoogleSQL | US | Phase 3.2 Step 5: W67 Cart Sensitivity (fact_cart_sessions_67d)
-- Run ID: p3_r20261208_01 | Governance: v1.0
-- Filters events to W67 (20201126-20210131) BEFORE session reconstruction.

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.fact_cart_sessions_67d` AS
WITH w67_events AS (
  SELECT e.*
  FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed` e
  WHERE e.source_table_suffix BETWEEN '20201126' AND '20210131'
    AND e.is_session_eligible = TRUE
),
w67_agg AS (
  SELECT
    session_key,
    'W67' AS period_name,
    user_pseudo_id,
    ga_session_id,
    CAST(ga_session_id AS STRING) AS ga_session_id_text,
    MIN(event_date_parsed) AS first_observed_67d_date,
    MIN(event_date) AS first_observed_67d_date_str,
    MIN(event_timestamp) AS w67_min_ts,
    MAX(event_timestamp) AS w67_max_ts,
    COUNT(*) AS w67_event_count,
    COUNTIF(event_name = 'session_start') AS w67_start_count,
    COUNT(DISTINCT event_date) > 1 AS w67_is_cross_day,
    MIN(source_table_suffix) = '20201126' AS w67_touches_start_boundary,
    MAX(source_table_suffix) = '20210131' AS w67_touches_end_boundary,
    -- Presence flags within W67
    COUNTIF(event_name = 'view_item') > 0 AS has_view_item,
    COUNTIF(event_name = 'add_to_cart') > 0 AS has_add_to_cart,
    COUNTIF(event_name = 'begin_checkout') > 0 AS has_begin_checkout,
    COUNTIF(event_name = 'add_shipping_info') > 0 AS has_add_shipping_info,
    COUNTIF(event_name = 'add_payment_info') > 0 AS has_add_payment_info,
    COUNTIF(event_name = 'purchase') > 0 AS has_observed_purchase,
    COUNTIF(event_name = 'purchase' AND canonical_transaction_id IS NOT NULL) > 0 AS has_identified_purchase_in_w67,
    -- W67 sequential path timestamps
    MIN(IF(event_name = 'view_item', event_timestamp, NULL)) AS view_item_min_ts,
    ARRAY_AGG(IF(event_name = 'add_to_cart', event_timestamp, NULL) IGNORE NULLS ORDER BY event_timestamp) AS cart_ts_arr,
    ARRAY_AGG(IF(event_name = 'begin_checkout', event_timestamp, NULL) IGNORE NULLS ORDER BY event_timestamp) AS checkout_ts_arr,
    ARRAY_AGG(IF(event_name = 'purchase', event_timestamp, NULL) IGNORE NULLS ORDER BY event_timestamp) AS purchase_ts_arr
  FROM w67_events
  GROUP BY session_key, user_pseudo_id, ga_session_id
),
s1 AS (
  SELECT
    w.*,
    sb.first_observed_session_date AS full_w92_first_observed_date,
    sb.device_key,
    sb.visitor_type_key,
    (SELECT MIN(t) FROM UNNEST(w.cart_ts_arr) t WHERE t >= w.view_item_min_ts) AS f4_ns_cart_ts,
    (SELECT MIN(t) FROM UNNEST(w.cart_ts_arr) t WHERE t > w.view_item_min_ts) AS f4_s_cart_ts
  FROM w67_agg w
  JOIN `e-commerce-analytics-516910.p3_r20261208_01.session_base` sb
    USING (session_key)
),
s2 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(checkout_ts_arr) t WHERE t >= f4_ns_cart_ts) AS f4_ns_checkout_ts,
    (SELECT MIN(t) FROM UNNEST(checkout_ts_arr) t WHERE t > f4_s_cart_ts) AS f4_s_checkout_ts
  FROM s1
),
s3 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(purchase_ts_arr) t WHERE t >= f4_ns_checkout_ts) AS f4_ns_purchase_ts,
    (SELECT MIN(t) FROM UNNEST(purchase_ts_arr) t WHERE t > f4_s_checkout_ts) AS f4_s_purchase_ts
  FROM s2
)
SELECT
  CONCAT(session_key, '|', period_name) AS cart_session_key,
  session_key,
  period_name,
  user_pseudo_id,
  ga_session_id_text,
  first_observed_67d_date,
  first_observed_67d_date_str,
  full_w92_first_observed_date,
  device_key,
  visitor_type_key,
  w67_min_ts,
  w67_max_ts,
  w67_event_count,
  w67_start_count,
  (w67_start_count >= 1) AS w67_has_session_start,
  w67_is_cross_day,
  w67_touches_start_boundary,
  w67_touches_end_boundary,
  has_view_item,
  has_add_to_cart,
  has_begin_checkout,
  has_add_shipping_info,
  has_add_payment_info,
  has_observed_purchase,
  has_identified_purchase_in_w67,
  (view_item_min_ts IS NOT NULL) AS f4_step1_view,
  view_item_min_ts,
  (f4_ns_cart_ts IS NOT NULL) AS f4_nonstrict_step2_cart,
  f4_ns_cart_ts,
  (f4_ns_checkout_ts IS NOT NULL) AS f4_nonstrict_step3_checkout,
  f4_ns_checkout_ts,
  (f4_ns_purchase_ts IS NOT NULL) AS f4_nonstrict_step4_purchase,
  f4_ns_purchase_ts,
  (f4_s_cart_ts IS NOT NULL) AS f4_strict_step2_cart,
  f4_s_cart_ts,
  (f4_s_checkout_ts IS NOT NULL) AS f4_strict_step3_checkout,
  f4_s_checkout_ts,
  (f4_s_purchase_ts IS NOT NULL) AS f4_strict_step4_purchase,
  f4_s_purchase_ts,
  'v1.0' AS governance_version,
  'p3_r20261208_01' AS run_id
FROM s3;
