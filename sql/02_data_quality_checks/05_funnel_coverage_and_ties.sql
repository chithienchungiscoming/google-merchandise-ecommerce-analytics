-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 3a: Open Funnel vs Closed Funnel (Strict < vs Non-Strict <= Tie Policy)
-- Read-only; no cleaning or deduplication.

WITH raw_events AS (
  SELECT
    user_pseudo_id,
    event_timestamp AS ts,
    event_name,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid,
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id' AND p.value.int_value IS NOT NULL) AS sid_valid_count,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name IN (
      'session_start', 'view_item_list', 'select_item', 'view_item',
      'add_to_cart', 'begin_checkout', 'add_shipping_info', 'add_payment_info', 'purchase'
    )
),
-- Note: we need all candidate sessions (360,129), including any that have none of the above events!
-- Wait: let's scan all events for session universe or check if any session has none of the above.
-- Scanning just user_pseudo_id, event_name, event_timestamp, and ga_session_id across all events_* ensures exact 360,129 denominator.
all_session_events AS (
  SELECT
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
session_ts AS (
  SELECT
    user_pseudo_id,
    sid,
    COUNTIF(event_name = 'session_start') AS starts,
    -- Open funnel presence
    COUNTIF(event_name = 'view_item_list') > 0 AS has_view_item_list,
    COUNTIF(event_name = 'select_item') > 0 AS has_select_item,
    COUNTIF(event_name = 'view_item') > 0 AS has_view_item,
    COUNTIF(event_name = 'add_to_cart') > 0 AS has_add_to_cart,
    COUNTIF(event_name = 'begin_checkout') > 0 AS has_begin_checkout,
    COUNTIF(event_name = 'add_shipping_info') > 0 AS has_add_shipping_info,
    COUNTIF(event_name = 'add_payment_info') > 0 AS has_add_payment_info,
    COUNTIF(event_name = 'purchase') > 0 AS has_purchase,
    COUNTIF(event_name = 'purchase' AND param_tx_id IS NOT NULL) > 0 AS has_valid_tx_purchase,
    -- Step timestamps for sequential closed funnel
    MIN(IF(event_name = 'view_item', ts, NULL)) AS min_view_ts,
    ARRAY_AGG(IF(event_name = 'add_to_cart', ts, NULL) IGNORE NULLS ORDER BY ts) AS cart_ts_arr,
    ARRAY_AGG(IF(event_name = 'begin_checkout', ts, NULL) IGNORE NULLS ORDER BY ts) AS checkout_ts_arr,
    ARRAY_AGG(IF(event_name = 'purchase', ts, NULL) IGNORE NULLS ORDER BY ts) AS purchase_ts_arr
  FROM all_session_events
  WHERE user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid > 0
  GROUP BY user_pseudo_id, sid
),
seq AS (
  SELECT
    *,
    -- Strict (<) sequential timestamps
    (SELECT MIN(t) FROM UNNEST(cart_ts_arr) t WHERE t > min_view_ts) AS strict_cart_ts,
    -- Non-strict (<=) sequential timestamps
    (SELECT MIN(t) FROM UNNEST(cart_ts_arr) t WHERE t >= min_view_ts) AS nonstrict_cart_ts
  FROM session_ts
),
seq2 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(checkout_ts_arr) t WHERE t > strict_cart_ts) AS strict_checkout_ts,
    (SELECT MIN(t) FROM UNNEST(checkout_ts_arr) t WHERE t >= nonstrict_cart_ts) AS nonstrict_checkout_ts
  FROM seq
),
seq3 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(purchase_ts_arr) t WHERE t > strict_checkout_ts) AS strict_purchase_ts,
    (SELECT MIN(t) FROM UNNEST(purchase_ts_arr) t WHERE t >= nonstrict_checkout_ts) AS nonstrict_purchase_ts
  FROM seq2
)
SELECT
  'all_candidate_sessions' AS cohort,
  COUNT(*) AS sessions,
  COUNTIF(has_view_item_list) AS open_view_item_list,
  COUNTIF(has_select_item) AS open_select_item,
  COUNTIF(has_view_item) AS open_view_item,
  COUNTIF(has_add_to_cart) AS open_add_to_cart,
  COUNTIF(has_begin_checkout) AS open_begin_checkout,
  COUNTIF(has_add_shipping_info) AS open_add_shipping_info,
  COUNTIF(has_add_payment_info) AS open_add_payment_info,
  COUNTIF(has_purchase) AS open_purchase,
  COUNTIF(has_valid_tx_purchase) AS open_valid_tx_purchase,
  COUNTIF(min_view_ts IS NOT NULL) AS closed_step1_view_item,
  COUNTIF(strict_cart_ts IS NOT NULL) AS closed_strict_step2_add_to_cart,
  COUNTIF(strict_checkout_ts IS NOT NULL) AS closed_strict_step3_begin_checkout,
  COUNTIF(strict_purchase_ts IS NOT NULL) AS closed_strict_step4_purchase,
  COUNTIF(nonstrict_cart_ts IS NOT NULL) AS closed_nonstrict_step2_add_to_cart,
  COUNTIF(nonstrict_checkout_ts IS NOT NULL) AS closed_nonstrict_step3_begin_checkout,
  COUNTIF(nonstrict_purchase_ts IS NOT NULL) AS closed_nonstrict_step4_purchase
FROM seq3
UNION ALL
SELECT
  'sessions_with_session_start' AS cohort,
  COUNT(*) AS sessions,
  COUNTIF(has_view_item_list),
  COUNTIF(has_select_item),
  COUNTIF(has_view_item),
  COUNTIF(has_add_to_cart),
  COUNTIF(has_begin_checkout),
  COUNTIF(has_add_shipping_info),
  COUNTIF(has_add_payment_info),
  COUNTIF(has_purchase),
  COUNTIF(has_valid_tx_purchase),
  COUNTIF(min_view_ts IS NOT NULL),
  COUNTIF(strict_cart_ts IS NOT NULL),
  COUNTIF(strict_checkout_ts IS NOT NULL),
  COUNTIF(strict_purchase_ts IS NOT NULL),
  COUNTIF(nonstrict_cart_ts IS NOT NULL),
  COUNTIF(nonstrict_checkout_ts IS NOT NULL),
  COUNTIF(nonstrict_purchase_ts IS NOT NULL)
FROM seq3
WHERE starts > 0;
