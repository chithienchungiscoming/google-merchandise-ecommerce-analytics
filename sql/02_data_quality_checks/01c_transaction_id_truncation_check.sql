-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 1c: Verify truncation relationship between ecommerce.transaction_id and event_params.transaction_id
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    ecommerce.transaction_id AS ecom_tx_id,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_str,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_int
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
    AND ecommerce.transaction_id IS NOT NULL
    AND LOWER(TRIM(ecommerce.transaction_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
)
SELECT
  COUNT(*) AS total_ecom_usable_events,
  COUNTIF(SAFE_CAST(ecom_tx_id AS INT64) = MOD(SAFE_CAST(param_str AS INT64), 1000000)) AS mod_1m_matches,
  COUNTIF(SAFE_CAST(ecom_tx_id AS INT64) != MOD(SAFE_CAST(param_str AS INT64), 1000000)
          OR SAFE_CAST(ecom_tx_id AS INT64) IS NULL
          OR SAFE_CAST(param_str AS INT64) IS NULL) AS non_mod_1m_events,
  COUNT(DISTINCT ecom_tx_id) AS distinct_ecom_ids,
  COUNT(DISTINCT param_str) AS distinct_param_str_ids
FROM purchases;
