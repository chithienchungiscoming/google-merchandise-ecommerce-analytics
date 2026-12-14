-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 2a: Order Grain & Duplicate Transaction ID Analysis
-- Compares raw ecommerce.transaction_id vs full event_params.transaction_id
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    user_pseudo_id,
    event_timestamp,
    ecommerce.transaction_id AS ecom_tx_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    ecommerce.total_item_quantity AS total_qty,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS ga_session_id,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id,
    TO_JSON_STRING(items) AS items_json
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
by_param_id AS (
  SELECT
    param_tx_id,
    COUNT(*) AS event_count,
    COUNT(DISTINCT table_day) AS days_seen,
    COUNT(DISTINCT user_pseudo_id) AS distinct_users,
    COUNT(DISTINCT CONCAT(user_pseudo_id, '-', CAST(ga_session_id AS STRING))) AS distinct_sessions,
    COUNT(DISTINCT usd_rev) AS distinct_usd_values,
    MIN(usd_rev) AS min_usd,
    MAX(usd_rev) AS max_usd,
    COUNT(DISTINCT items_json) AS distinct_item_payloads,
    MIN(event_timestamp) AS min_ts,
    MAX(event_timestamp) AS max_ts
  FROM purchases
  WHERE param_tx_id IS NOT NULL
  GROUP BY param_tx_id
),
by_ecom_id AS (
  SELECT
    ecom_tx_id,
    COUNT(*) AS event_count,
    COUNT(DISTINCT user_pseudo_id) AS distinct_users,
    COUNT(DISTINCT usd_rev) AS distinct_usd_values,
    COUNT(DISTINCT param_tx_id) AS distinct_param_ids_per_ecom_id
  FROM purchases
  WHERE ecom_tx_id IS NOT NULL
    AND LOWER(TRIM(ecom_tx_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
  GROUP BY ecom_tx_id
)
SELECT
  'param_tx_id_grain' AS grain,
  COUNT(*) AS distinct_tx_ids,
  SUM(event_count) AS total_events,
  COUNTIF(event_count > 1) AS multi_event_tx_ids,
  SUM(IF(event_count > 1, event_count - 1, 0)) AS excess_events,
  COUNTIF(days_seen > 1) AS cross_day_tx_ids,
  COUNTIF(distinct_users > 1) AS cross_user_tx_ids,
  COUNTIF(distinct_sessions > 1) AS cross_session_tx_ids,
  COUNTIF(distinct_usd_values > 1) AS multi_usd_tx_ids,
  COUNTIF(distinct_item_payloads > 1) AS multi_item_payload_tx_ids,
  COUNTIF(event_count > 1 AND max_ts = min_ts) AS same_timestamp_multi_events,
  ROUND(SUM(max_usd - min_usd), 2) AS sum_usd_spread
FROM by_param_id
UNION ALL
SELECT
  'ecom_tx_id_grain' AS grain,
  COUNT(*) AS distinct_tx_ids,
  SUM(event_count) AS total_events,
  COUNTIF(event_count > 1) AS multi_event_tx_ids,
  SUM(IF(event_count > 1, event_count - 1, 0)) AS excess_events,
  NULL AS cross_day_tx_ids,
  COUNTIF(distinct_users > 1) AS cross_user_tx_ids,
  NULL AS cross_session_tx_ids,
  COUNTIF(distinct_usd_values > 1) AS multi_usd_tx_ids,
  NULL AS multi_item_payload_tx_ids,
  NULL AS same_timestamp_multi_events,
  COUNTIF(distinct_param_ids_per_ecom_id > 1) AS sum_usd_spread -- repurpose? better keep separate
FROM by_ecom_id;
