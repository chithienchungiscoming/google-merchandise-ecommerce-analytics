-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 1: Transaction ID Recovery Evidence (Summary & Conflict Check)
-- Read-only; no cleaning or deduplication.

WITH raw_tx_events AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    event_name,
    user_pseudo_id,
    event_timestamp,
    ecommerce.transaction_id AS ecom_tx_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_key_count,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_str,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_int,
    (SELECT MAX(p.value.float_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_flt,
    (SELECT MAX(p.value.double_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_dbl
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND (
      event_name = 'purchase'
      OR EXISTS (SELECT 1 FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')
    )
),
classified AS (
  SELECT
    *,
    NOT (
      ecom_tx_id IS NULL
      OR LOWER(TRIM(ecom_tx_id)) IN ('', '(not set)', '<other>', '(data deleted)')
    ) AS ecom_usable,
    COALESCE(
      NULLIF(TRIM(param_str), ''),
      CAST(param_int AS STRING),
      CAST(param_flt AS STRING),
      CAST(param_dbl AS STRING)
    ) AS param_coalesced_raw,
    CASE
      WHEN param_key_count = 0 THEN 'missing_key'
      WHEN param_key_count > 1 THEN 'duplicate_key'
      WHEN param_str IS NOT NULL AND LOWER(TRIM(param_str)) NOT IN ('', '(not set)', '<other>', '(data deleted)') THEN 'usable_string'
      WHEN param_int IS NOT NULL THEN 'usable_int64'
      WHEN param_flt IS NOT NULL OR param_dbl IS NOT NULL THEN 'usable_float_double'
      ELSE 'placeholder_or_null_value'
    END AS param_status
  FROM raw_tx_events
)
SELECT
  event_name,
  ecom_usable,
  param_status,
  CASE
    WHEN usd_rev IS NULL THEN 'null'
    WHEN usd_rev > 0 THEN 'positive'
    WHEN usd_rev = 0 THEN 'zero'
    ELSE 'negative'
  END AS usd_bucket,
  CASE
    WHEN ecom_usable AND param_status IN ('usable_string', 'usable_int64', 'usable_float_double') THEN
      IF(TRIM(ecom_tx_id) = TRIM(param_coalesced_raw), 'exact_match', 'conflict')
    WHEN ecom_usable THEN 'ecom_only'
    WHEN param_status IN ('usable_string', 'usable_int64', 'usable_float_double') THEN 'param_recovered'
    ELSE 'unrecovered'
  END AS mapping_outcome,
  COUNT(*) AS events,
  COUNT(DISTINCT IF(ecom_usable, TRIM(ecom_tx_id), NULL)) AS distinct_ecom_ids,
  COUNT(DISTINCT IF(param_status IN ('usable_string', 'usable_int64', 'usable_float_double'), TRIM(param_coalesced_raw), NULL)) AS distinct_param_ids,
  COUNTIF(ecom_usable AND ecom_tx_id != TRIM(ecom_tx_id)) AS ecom_whitespace_events,
  COUNTIF(param_str IS NOT NULL AND param_str != TRIM(param_str)) AS param_whitespace_events,
  ROUND(SUM(usd_rev), 2) AS sum_usd_rev
FROM classified
GROUP BY 1, 2, 3, 4, 5
ORDER BY 1, 2 DESC, 3, 4, 5;
