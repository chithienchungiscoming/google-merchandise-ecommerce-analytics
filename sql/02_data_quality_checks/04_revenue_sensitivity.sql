-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 2b: Revenue Sensitivity & Item-to-Event Reconciliation
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    user_pseudo_id,
    event_timestamp,
    ecommerce.transaction_id AS ecom_tx_id,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    ecommerce.tax_value_in_usd AS tax_usd,
    ecommerce.shipping_value_in_usd AS shipping_usd,
    ecommerce.total_item_quantity AS total_qty,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id,
    (SELECT SUM(i.item_revenue_in_usd) FROM UNNEST(items) i) AS item_rev_sum,
    (SELECT COUNT(*) FROM UNNEST(items) i) AS item_row_count,
    (SELECT COUNTIF(i.item_revenue_in_usd IS NULL) FROM UNNEST(items) i) AS item_null_rev_count
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
param_agg AS (
  SELECT
    param_tx_id,
    ARRAY_AGG(usd_rev ORDER BY event_timestamp ASC, item_row_count DESC LIMIT 1)[OFFSET(0)] AS first_usd,
    ARRAY_AGG(usd_rev ORDER BY event_timestamp DESC, item_row_count DESC LIMIT 1)[OFFSET(0)] AS last_usd,
    MIN(usd_rev) AS min_usd,
    MAX(usd_rev) AS max_usd,
    AVG(usd_rev) AS avg_usd,
    ARRAY_AGG(item_rev_sum ORDER BY event_timestamp ASC, item_row_count DESC LIMIT 1)[OFFSET(0)] AS first_item_rev
  FROM purchases
  WHERE param_tx_id IS NOT NULL
  GROUP BY param_tx_id
),
ecom_agg AS (
  SELECT
    ecom_tx_id,
    ARRAY_AGG(usd_rev ORDER BY event_timestamp ASC LIMIT 1)[OFFSET(0)] AS first_usd,
    ARRAY_AGG(usd_rev ORDER BY event_timestamp DESC LIMIT 1)[OFFSET(0)] AS last_usd,
    MIN(usd_rev) AS min_usd,
    MAX(usd_rev) AS max_usd
  FROM purchases
  WHERE ecom_tx_id IS NOT NULL
    AND LOWER(TRIM(ecom_tx_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
  GROUP BY ecom_tx_id
)
SELECT
  'raw_all_purchases' AS scenario,
  COUNT(*) AS record_count,
  ROUND(SUM(usd_rev), 2) AS total_usd_revenue,
  ROUND(SAFE_DIVIDE(SUM(usd_rev), COUNT(*)), 2) AS implied_aov,
  ROUND(SUM(item_rev_sum), 2) AS total_item_usd_revenue,
  COUNTIF(tax_usd IS NOT NULL) AS nonnull_tax_events,
  COUNTIF(shipping_usd IS NOT NULL) AS nonnull_shipping_events,
  COUNTIF(item_row_count > 0 AND item_null_rev_count = 0 AND usd_rev IS NOT NULL AND ABS(usd_rev - item_rev_sum) > 0.01) AS item_rev_mismatch_events,
  ROUND(SUM(IF(item_row_count > 0 AND item_null_rev_count = 0 AND usd_rev IS NOT NULL AND ABS(usd_rev - item_rev_sum) > 0.01, usd_rev - item_rev_sum, 0)), 2) AS sum_mismatch_diff_usd
FROM purchases
UNION ALL
SELECT
  'param_tx_id_dedup_first',
  COUNT(*),
  ROUND(SUM(first_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(first_usd), COUNT(*)), 2),
  ROUND(SUM(first_item_rev), 2),
  NULL, NULL, NULL, NULL
FROM param_agg
UNION ALL
SELECT
  'param_tx_id_dedup_last',
  COUNT(*),
  ROUND(SUM(last_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(last_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM param_agg
UNION ALL
SELECT
  'param_tx_id_dedup_min',
  COUNT(*),
  ROUND(SUM(min_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(min_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM param_agg
UNION ALL
SELECT
  'param_tx_id_dedup_max',
  COUNT(*),
  ROUND(SUM(max_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(max_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM param_agg
UNION ALL
SELECT
  'ecom_tx_id_dedup_first',
  COUNT(*),
  ROUND(SUM(first_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(first_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM ecom_agg
UNION ALL
SELECT
  'ecom_tx_id_dedup_min',
  COUNT(*),
  ROUND(SUM(min_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(min_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM ecom_agg
UNION ALL
SELECT
  'ecom_tx_id_dedup_max',
  COUNT(*),
  ROUND(SUM(max_usd), 2),
  ROUND(SAFE_DIVIDE(SUM(max_usd), COUNT(*)), 2),
  NULL, NULL, NULL, NULL, NULL
FROM ecom_agg;
