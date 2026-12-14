-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Task 4d: Nature of Inconsistent Item Payloads Among Multi-Event param_tx_id
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id,
    TO_JSON_STRING(items) AS raw_items_json,
    ARRAY_LENGTH(items) AS item_count,
    (SELECT SUM(i.quantity) FROM UNNEST(items) i) AS item_qty_sum,
    (SELECT SUM(i.item_revenue_in_usd) FROM UNNEST(items) i) AS item_rev_sum,
    (
      SELECT STRING_AGG(
        CONCAT(
          COALESCE(i.item_id, '[null]'), '|',
          COALESCE(i.item_name, '[null]'), '|',
          COALESCE(CAST(i.quantity AS STRING), '[null]'), '|',
          COALESCE(CAST(i.price_in_usd AS STRING), '[null]'), '|',
          COALESCE(CAST(i.item_revenue_in_usd AS STRING), '[null]')
        ),
        ';' ORDER BY
          COALESCE(i.item_id, ''),
          COALESCE(i.item_name, ''),
          COALESCE(CAST(i.quantity AS STRING), ''),
          COALESCE(CAST(i.price_in_usd AS STRING), ''),
          COALESCE(CAST(i.item_revenue_in_usd AS STRING), '')
      )
      FROM UNNEST(items) i
    ) AS canonical_items_sig
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
by_tx AS (
  SELECT
    param_tx_id,
    COUNT(*) AS event_count,
    COUNT(DISTINCT raw_items_json) AS distinct_raw_payloads,
    COUNT(DISTINCT canonical_items_sig) AS distinct_canonical_sigs,
    COUNT(DISTINCT item_count) AS distinct_item_counts,
    COUNTIF(item_count = 0) AS empty_item_events,
    COUNT(DISTINCT item_qty_sum) AS distinct_qty_sums,
    COUNT(DISTINCT item_rev_sum) AS distinct_rev_sums
  FROM purchases
  WHERE param_tx_id IS NOT NULL
  GROUP BY param_tx_id
  HAVING COUNT(*) > 1
)
SELECT
  COUNT(*) AS multi_event_tx_ids,
  COUNTIF(distinct_raw_payloads > 1) AS diff_raw_json_tx_ids,
  COUNTIF(distinct_raw_payloads > 1 AND distinct_canonical_sigs = 1) AS order_only_diff_tx_ids,
  COUNTIF(distinct_canonical_sigs > 1) AS content_diff_tx_ids,
  COUNTIF(distinct_item_counts > 1) AS diff_item_count_tx_ids,
  COUNTIF(empty_item_events > 0 AND empty_item_events < event_count) AS mixed_empty_nonempty_tx_ids,
  COUNTIF(distinct_qty_sums > 1) AS diff_qty_sum_tx_ids,
  COUNTIF(distinct_rev_sums > 1) AS diff_rev_sum_tx_ids
FROM by_tx;
