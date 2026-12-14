-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 3b: Funnel Sequence Diagnostics (Bypass Paths, Out-of-Order, Event Duplicates, Ties)
-- Read-only; no cleaning or deduplication.

WITH all_session_events AS (
  SELECT
    user_pseudo_id,
    event_timestamp AS ts,
    event_name,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),
session_diag AS (
  SELECT
    user_pseudo_id,
    sid,
    COUNTIF(event_name = 'view_item') AS view_cnt,
    COUNTIF(event_name = 'add_to_cart') AS cart_cnt,
    COUNTIF(event_name = 'begin_checkout') AS checkout_cnt,
    COUNTIF(event_name = 'purchase') AS purchase_cnt,
    MIN(IF(event_name = 'view_item', ts, NULL)) AS min_view_ts,
    MIN(IF(event_name = 'add_to_cart', ts, NULL)) AS min_cart_ts,
    MIN(IF(event_name = 'begin_checkout', ts, NULL)) AS min_checkout_ts,
    MIN(IF(event_name = 'purchase', ts, NULL)) AS min_purchase_ts
  FROM all_session_events
  WHERE user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid > 0
  GROUP BY user_pseudo_id, sid
)
SELECT
  COUNT(*) AS total_sessions,
  -- Multi-event counts per session
  COUNTIF(view_cnt > 1) AS multi_view_item_sessions,
  COUNTIF(cart_cnt > 1) AS multi_add_to_cart_sessions,
  COUNTIF(checkout_cnt > 1) AS multi_begin_checkout_sessions,
  COUNTIF(purchase_cnt > 1) AS multi_purchase_sessions,
  -- Bypass / missing prior step diagnostics for purchase sessions
  COUNTIF(purchase_cnt > 0) AS purchase_sessions,
  COUNTIF(purchase_cnt > 0 AND checkout_cnt = 0) AS purchase_without_checkout,
  COUNTIF(purchase_cnt > 0 AND cart_cnt = 0) AS purchase_without_cart,
  COUNTIF(purchase_cnt > 0 AND view_cnt = 0) AS purchase_without_view,
  COUNTIF(purchase_cnt > 0 AND view_cnt > 0 AND cart_cnt > 0 AND checkout_cnt > 0) AS purchase_with_all_4_steps,
  -- Bypass diagnostics for begin_checkout sessions
  COUNTIF(checkout_cnt > 0) AS checkout_sessions,
  COUNTIF(checkout_cnt > 0 AND cart_cnt = 0) AS checkout_without_cart,
  COUNTIF(checkout_cnt > 0 AND view_cnt = 0) AS checkout_without_view,
  -- Out-of-order (min timestamp inversion)
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_cart_ts < min_view_ts) AS cart_before_view_sessions,
  COUNTIF(min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_checkout_ts < min_cart_ts) AS checkout_before_cart_sessions,
  COUNTIF(min_checkout_ts IS NOT NULL AND min_purchase_ts IS NOT NULL AND min_purchase_ts < min_checkout_ts) AS purchase_before_checkout_sessions,
  -- Exact timestamp ties (min timestamps equal)
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_cart_ts = min_view_ts) AS tie_view_cart_sessions,
  COUNTIF(min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_checkout_ts = min_cart_ts) AS tie_cart_checkout_sessions,
  COUNTIF(min_checkout_ts IS NOT NULL AND min_purchase_ts IS NOT NULL AND min_purchase_ts = min_checkout_ts) AS tie_checkout_purchase_sessions
FROM session_diag;
