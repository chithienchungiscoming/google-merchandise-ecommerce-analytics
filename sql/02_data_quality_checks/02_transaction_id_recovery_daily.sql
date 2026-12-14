-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 1: Transaction ID Recovery Evidence (Daily Coverage)
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    ecommerce.transaction_id AS ecom_tx_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_str,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_int
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
classified AS (
  SELECT
    table_day,
    usd_rev,
    NOT (
      ecom_tx_id IS NULL
      OR LOWER(TRIM(ecom_tx_id)) IN ('', '(not set)', '<other>', '(data deleted)')
    ) AS ecom_usable,
    TRIM(ecom_tx_id) AS ecom_clean,
    CASE
      WHEN param_str IS NOT NULL AND LOWER(TRIM(param_str)) NOT IN ('', '(not set)', '<other>', '(data deleted)') THEN TRIM(param_str)
      WHEN param_int IS NOT NULL THEN CAST(param_int AS STRING)
      ELSE NULL
    END AS param_clean,
    (param_int IS NOT NULL AND param_str IS NULL) AS param_is_int
  FROM purchases
)
SELECT
  table_day,
  COUNT(*) AS purchase_events,
  COUNTIF(ecom_usable) AS ecom_usable_events,
  COUNTIF(NOT ecom_usable AND param_clean IS NOT NULL) AS recovered_from_param_events,
  COUNTIF(NOT ecom_usable AND param_clean IS NOT NULL AND param_is_int) AS recovered_int64_events,
  COUNTIF(NOT ecom_usable AND param_clean IS NULL) AS unrecovered_events,
  COUNTIF(NOT ecom_usable AND param_clean IS NULL AND usd_rev > 0) AS unrecovered_positive_usd_events,
  COUNTIF(NOT ecom_usable AND param_clean IS NULL AND usd_rev = 0) AS unrecovered_zero_usd_events,
  COUNTIF(ecom_usable AND param_clean IS NOT NULL AND ecom_clean != param_clean) AS conflict_events,
  COUNT(DISTINCT COALESCE(IF(ecom_usable, ecom_clean, NULL), param_clean)) AS distinct_recovered_tx_ids
FROM classified
GROUP BY table_day
ORDER BY table_day;
