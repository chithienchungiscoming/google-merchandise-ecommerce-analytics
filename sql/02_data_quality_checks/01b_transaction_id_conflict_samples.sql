-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 1b: Inspect why ecommerce.transaction_id and event_params.transaction_id differ on 4,785 events

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    user_pseudo_id,
    event_timestamp,
    ecommerce.transaction_id AS ecom_tx_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_str,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS param_int
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
    AND ecommerce.transaction_id IS NOT NULL
    AND LOWER(TRIM(ecommerce.transaction_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
)
SELECT
  table_day,
  ecom_tx_id,
  param_str,
  param_int,
  usd_rev,
  (ecom_tx_id = param_str) AS is_exact_match,
  LENGTH(ecom_tx_id) AS ecom_len,
  LENGTH(param_str) AS param_len
FROM purchases
ORDER BY is_exact_match DESC, table_day, event_timestamp
LIMIT 20;
