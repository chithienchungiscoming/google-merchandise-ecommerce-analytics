-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Task 3: Alternative Funnel Structures (Core 4-step vs 3-step vs Extended Checkout)
-- Evaluated across both Full 92d and Restricted 67d periods.
-- Read-only; no cleaning or deduplication.

WITH raw_events AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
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
    e.user_pseudo_id,
    e.sid,
    COUNTIF(e.event_name = 'purchase') > 0 AS has_purchase,
    COUNTIF(e.event_name = 'purchase' AND e.param_tx_id IS NOT NULL) > 0 AS has_identified_purchase,
    MIN(IF(e.event_name = 'view_item', e.ts, NULL)) AS min_view_ts,
    MIN(IF(e.event_name = 'begin_checkout', e.ts, NULL)) AS min_checkout_ts,
    ARRAY_AGG(IF(e.event_name = 'add_to_cart', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS cart_arr,
    ARRAY_AGG(IF(e.event_name = 'begin_checkout', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS checkout_arr,
    ARRAY_AGG(IF(e.event_name = 'add_shipping_info', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS shipping_arr,
    ARRAY_AGG(IF(e.event_name = 'add_payment_info', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS payment_arr,
    ARRAY_AGG(IF(e.event_name = 'purchase', e.ts, NULL) IGNORE NULLS ORDER BY e.ts) AS purchase_arr
  FROM periods p
  JOIN raw_events e
    ON e.table_day BETWEEN p.start_day AND p.end_day
  WHERE e.user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(e.user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND e.sid > 0
  GROUP BY p.period_name, e.user_pseudo_id, e.sid
),
step1 AS (
  SELECT
    *,
    -- Core 4-step: view -> cart
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t > min_view_ts) AS c4_s_cart,
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t >= min_view_ts) AS c4_ns_cart,
    -- 3-step: view -> checkout
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t > min_view_ts) AS f3_s_checkout,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t >= min_view_ts) AS f3_ns_checkout,
    -- Extended checkout: checkout -> shipping
    (SELECT MIN(t) FROM UNNEST(shipping_arr) t WHERE t > min_checkout_ts) AS ext_s_shipping,
    (SELECT MIN(t) FROM UNNEST(shipping_arr) t WHERE t >= min_checkout_ts) AS ext_ns_shipping
  FROM session_agg
),
step2 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t > c4_s_cart) AS c4_s_checkout,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t >= c4_ns_cart) AS c4_ns_checkout,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t > f3_s_checkout) AS f3_s_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t >= f3_ns_checkout) AS f3_ns_purchase,
    (SELECT MIN(t) FROM UNNEST(payment_arr) t WHERE t > ext_s_shipping) AS ext_s_payment,
    (SELECT MIN(t) FROM UNNEST(payment_arr) t WHERE t >= ext_ns_shipping) AS ext_ns_payment
  FROM step1
),
step3 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t > c4_s_checkout) AS c4_s_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t >= c4_ns_checkout) AS c4_ns_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t > ext_s_payment) AS ext_s_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t >= ext_ns_payment) AS ext_ns_purchase
  FROM step2
)
SELECT
  period_name,
  COUNT(*) AS candidate_sessions,
  COUNTIF(has_purchase) AS purchase_sessions,
  COUNTIF(has_identified_purchase) AS identified_order_purchase_sessions,
  -- Core 4-step: view_item -> add_to_cart -> begin_checkout -> purchase
  COUNTIF(min_view_ts IS NOT NULL) AS c4_step1_view,
  COUNTIF(c4_s_cart IS NOT NULL) AS c4_strict_step2_cart,
  COUNTIF(c4_s_checkout IS NOT NULL) AS c4_strict_step3_checkout,
  COUNTIF(c4_s_purchase IS NOT NULL) AS c4_strict_step4_purchase,
  COUNTIF(c4_ns_cart IS NOT NULL) AS c4_nonstrict_step2_cart,
  COUNTIF(c4_ns_checkout IS NOT NULL) AS c4_nonstrict_step3_checkout,
  COUNTIF(c4_ns_purchase IS NOT NULL) AS c4_nonstrict_step4_purchase,
  COUNTIF(has_purchase AND c4_s_purchase IS NULL) AS purchase_outside_c4_strict,
  COUNTIF(has_purchase AND c4_ns_purchase IS NULL) AS purchase_outside_c4_nonstrict,
  -- 3-step: view_item -> begin_checkout -> purchase
  COUNTIF(min_view_ts IS NOT NULL) AS f3_step1_view,
  COUNTIF(f3_s_checkout IS NOT NULL) AS f3_strict_step2_checkout,
  COUNTIF(f3_s_purchase IS NOT NULL) AS f3_strict_step3_purchase,
  COUNTIF(f3_ns_checkout IS NOT NULL) AS f3_nonstrict_step2_checkout,
  COUNTIF(f3_ns_purchase IS NOT NULL) AS f3_nonstrict_step3_purchase,
  COUNTIF(has_purchase AND f3_s_purchase IS NULL) AS purchase_outside_f3_strict,
  COUNTIF(has_purchase AND f3_ns_purchase IS NULL) AS purchase_outside_f3_nonstrict,
  -- Extended checkout: begin_checkout -> add_shipping_info -> add_payment_info -> purchase
  COUNTIF(min_checkout_ts IS NOT NULL) AS ext_step1_checkout,
  COUNTIF(ext_s_shipping IS NOT NULL) AS ext_strict_step2_shipping,
  COUNTIF(ext_s_payment IS NOT NULL) AS ext_strict_step3_payment,
  COUNTIF(ext_s_purchase IS NOT NULL) AS ext_strict_step4_purchase,
  COUNTIF(ext_ns_shipping IS NOT NULL) AS ext_nonstrict_step2_shipping,
  COUNTIF(ext_ns_payment IS NOT NULL) AS ext_nonstrict_step3_payment,
  COUNTIF(ext_ns_purchase IS NOT NULL) AS ext_nonstrict_step4_purchase,
  COUNTIF(has_purchase AND ext_s_purchase IS NULL) AS purchase_outside_ext_strict,
  COUNTIF(has_purchase AND ext_ns_purchase IS NULL) AS purchase_outside_ext_nonstrict
FROM step3
GROUP BY period_name
ORDER BY period_name;
