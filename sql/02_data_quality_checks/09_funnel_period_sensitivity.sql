-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Task 1: Funnel Period Sensitivity (Full 92d: 20201101-20210131 vs Restricted 67d: 20201126-20210131)
-- Read-only; no cleaning or deduplication.

WITH raw_events AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    event_date,
    user_pseudo_id,
    event_timestamp AS ts,
    event_name,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),
periods AS (
  SELECT 'full_92d' AS period_name, '20201101' AS start_day, '20210131' AS end_day
  UNION ALL
  SELECT 'restricted_67d' AS period_name, '20201126' AS start_day, '20210131' AS end_day
),
session_agg AS (
  SELECT
    p.period_name,
    p.start_day,
    p.end_day,
    e.user_pseudo_id,
    e.sid,
    COUNTIF(e.event_name = 'session_start') AS starts,
    COUNT(DISTINCT e.event_date) > 1 AS is_cross_day,
    MIN(e.table_day) = p.start_day AS touches_start_boundary,
    MAX(e.table_day) = p.end_day AS touches_end_boundary,
    -- Open funnel presence
    COUNTIF(e.event_name = 'view_item_list') > 0 AS has_view_item_list,
    COUNTIF(e.event_name = 'select_item') > 0 AS has_select_item,
    COUNTIF(e.event_name = 'view_item') > 0 AS has_view_item,
    COUNTIF(e.event_name = 'add_to_cart') > 0 AS has_add_to_cart,
    COUNTIF(e.event_name = 'begin_checkout') > 0 AS has_begin_checkout,
    COUNTIF(e.event_name = 'add_shipping_info') > 0 AS has_add_shipping_info,
    COUNTIF(e.event_name = 'add_payment_info') > 0 AS has_add_payment_info,
    COUNTIF(e.event_name = 'purchase') > 0 AS has_purchase,
    COUNTIF(e.event_name = 'purchase' AND e.param_tx_id IS NOT NULL) > 0 AS has_identified_purchase,
    -- Sequential funnel arrays
    MIN(IF(e.event_name = 'view_item', e.ts, NULL)) AS min_view_ts,
    ARRAY_AGG(IF(e.event_name = 'add_to_cart', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS cart_arr,
    ARRAY_AGG(IF(e.event_name = 'begin_checkout', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS checkout_arr,
    ARRAY_AGG(IF(e.event_name = 'purchase', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS purchase_arr
  FROM periods p
  JOIN raw_events e
    ON e.table_day BETWEEN p.start_day AND p.end_day
  WHERE e.user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(e.user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND e.sid > 0
  GROUP BY p.period_name, p.start_day, p.end_day, e.user_pseudo_id, e.sid
),
seq1 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t > min_view_ts) AS s_cart,
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t >= min_view_ts) AS ns_cart
  FROM session_agg
),
seq2 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t > s_cart) AS s_checkout,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t >= ns_cart) AS ns_checkout
  FROM seq1
),
seq3 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t > s_checkout) AS s_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t >= ns_checkout) AS ns_purchase
  FROM seq2
)
SELECT
  period_name,
  COUNT(*) AS candidate_sessions,
  COUNTIF(starts >= 1) AS sessions_with_session_start,
  COUNTIF(starts = 1) AS sessions_with_single_session_start,
  COUNTIF(starts > 1) AS sessions_with_multi_session_start,
  COUNTIF(is_cross_day) AS cross_day_sessions,
  COUNTIF(touches_start_boundary) AS touches_start_boundary,
  COUNTIF(touches_end_boundary) AS touches_end_boundary,
  -- Open funnel
  COUNTIF(has_view_item_list) AS open_view_item_list,
  COUNTIF(has_select_item) AS open_select_item,
  COUNTIF(has_view_item) AS open_view_item,
  COUNTIF(has_add_to_cart) AS open_add_to_cart,
  COUNTIF(has_begin_checkout) AS open_begin_checkout,
  COUNTIF(has_add_shipping_info) AS open_add_shipping_info,
  COUNTIF(has_add_payment_info) AS open_add_payment_info,
  COUNTIF(has_purchase) AS purchase_sessions,
  COUNTIF(has_identified_purchase) AS identified_order_purchase_sessions,
  -- Purchase sessions missing intermediate events
  COUNTIF(has_purchase AND NOT has_view_item) AS purchase_without_view,
  COUNTIF(has_purchase AND NOT has_add_to_cart) AS purchase_without_cart,
  COUNTIF(has_purchase AND NOT has_begin_checkout) AS purchase_without_checkout,
  -- Closed sequential strict (<)
  COUNTIF(min_view_ts IS NOT NULL) AS closed_step1_view,
  COUNTIF(s_cart IS NOT NULL) AS closed_strict_step2_cart,
  COUNTIF(s_checkout IS NOT NULL) AS closed_strict_step3_checkout,
  COUNTIF(s_purchase IS NOT NULL) AS closed_strict_step4_purchase,
  -- Closed sequential non-strict (<=)
  COUNTIF(ns_cart IS NOT NULL) AS closed_nonstrict_step2_cart,
  COUNTIF(ns_checkout IS NOT NULL) AS closed_nonstrict_step3_checkout,
  COUNTIF(ns_purchase IS NOT NULL) AS closed_nonstrict_step4_purchase,
  -- Step-to-step conversion rates (%)
  ROUND(100 * SAFE_DIVIDE(COUNTIF(s_cart IS NOT NULL), COUNTIF(min_view_ts IS NOT NULL)), 2) AS strict_view_to_cart_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(s_checkout IS NOT NULL), COUNTIF(s_cart IS NOT NULL)), 2) AS strict_cart_to_checkout_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(s_purchase IS NOT NULL), COUNTIF(s_checkout IS NOT NULL)), 2) AS strict_checkout_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(s_purchase IS NOT NULL), COUNTIF(min_view_ts IS NOT NULL)), 2) AS strict_view_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(ns_cart IS NOT NULL), COUNTIF(min_view_ts IS NOT NULL)), 2) AS nonstrict_view_to_cart_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(ns_checkout IS NOT NULL), COUNTIF(ns_cart IS NOT NULL)), 2) AS nonstrict_cart_to_checkout_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(ns_purchase IS NOT NULL), COUNTIF(ns_checkout IS NOT NULL)), 2) AS nonstrict_checkout_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(ns_purchase IS NOT NULL), COUNTIF(min_view_ts IS NOT NULL)), 2) AS nonstrict_view_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(has_purchase), COUNT(*)), 2) AS session_purchase_rate_pct,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(has_identified_purchase), COUNT(*)), 2) AS session_identified_purchase_rate_pct
FROM seq3
GROUP BY period_name
ORDER BY period_name;
