-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Independent Review Validation 13: User-Level Repeat Purchase Profile
-- Read-only; no cleaning or deduplication of raw data.

WITH purchases AS (
  SELECT
    user_pseudo_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
dedup_orders AS (
  SELECT
    param_tx_id,
    ANY_VALUE(user_pseudo_id) AS user_pseudo_id,
    ANY_VALUE(sid) AS sid,
    MAX(usd_rev) AS usd_rev
  FROM purchases
  WHERE param_tx_id IS NOT NULL
  GROUP BY param_tx_id
),
by_user AS (
  SELECT
    user_pseudo_id,
    COUNT(*) AS orders_count,
    COUNT(DISTINCT sid) AS purchasing_sessions_count,
    SUM(usd_rev) AS user_revenue_usd
  FROM dedup_orders
  GROUP BY user_pseudo_id
)
SELECT
  COUNT(*) AS distinct_purchasing_users,
  SUM(orders_count) AS total_identified_orders,
  ROUND(SUM(user_revenue_usd), 2) AS total_revenue_usd,
  COUNTIF(orders_count = 1) AS single_order_users,
  COUNTIF(orders_count >= 2) AS repeat_order_users,
  MAX(orders_count) AS max_orders_per_user,
  SUM(IF(orders_count >= 2, orders_count, 0)) AS orders_from_repeat_users,
  ROUND(SUM(IF(orders_count >= 2, user_revenue_usd, 0)), 2) AS revenue_from_repeat_users,
  COUNTIF(orders_count > purchasing_sessions_count) AS users_with_multi_order_session
FROM by_user;
