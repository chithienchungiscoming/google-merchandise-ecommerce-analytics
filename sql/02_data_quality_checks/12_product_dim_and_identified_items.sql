-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Independent Review Validation 12: Product Dimension & Identified-Order Item Quality
-- Read-only; no cleaning or deduplication of raw data.

WITH purchases AS (
  SELECT
    event_timestamp,
    COALESCE(
      NULLIF(TRIM((SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id')), ''),
      CAST((SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS STRING)
    ) AS param_tx_id,
    items
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
dedup_orders AS (
  SELECT
    param_tx_id,
    ARRAY_AGG(STRUCT(items) ORDER BY event_timestamp ASC, ARRAY_LENGTH(items) DESC LIMIT 1)[OFFSET(0)].items AS items
  FROM purchases
  WHERE param_tx_id IS NOT NULL
  GROUP BY param_tx_id
),
order_items AS (
  SELECT
    o.param_tx_id,
    ARRAY_LENGTH(o.items) AS order_item_rows,
    i.item_id,
    i.item_name,
    i.item_category,
    i.item_brand,
    i.item_variant,
    i.quantity,
    i.price_in_usd,
    i.item_revenue_in_usd
  FROM dedup_orders o
  CROSS JOIN UNNEST(o.items) i
),
by_item_id AS (
  SELECT
    item_id,
    COUNT(DISTINCT item_name) AS distinct_names,
    COUNT(DISTINCT item_category) AS distinct_categories
  FROM order_items
  WHERE item_id IS NOT NULL
    AND LOWER(TRIM(item_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
  GROUP BY item_id
)
SELECT
  (SELECT COUNT(*) FROM dedup_orders) AS identified_orders,
  (SELECT COUNTIF(ARRAY_LENGTH(items) = 0) FROM dedup_orders) AS identified_orders_without_items,
  COUNT(*) AS total_identified_item_rows,
  COUNT(DISTINCT param_tx_id) AS orders_with_items,
  COUNTIF(item_id IS NULL OR LOWER(TRIM(item_id)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_item_id_rows,
  COUNTIF(item_name IS NULL OR LOWER(TRIM(item_name)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_item_name_rows,
  COUNTIF(item_category IS NULL OR LOWER(TRIM(item_category)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_item_category_rows,
  COUNTIF(item_brand IS NULL OR LOWER(TRIM(item_brand)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_item_brand_rows,
  COUNTIF(item_variant IS NULL OR LOWER(TRIM(item_variant)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_item_variant_rows,
  COUNTIF(quantity IS NULL OR quantity <= 0) AS invalid_quantity_rows,
  COUNTIF(price_in_usd IS NULL OR price_in_usd < 0) AS invalid_price_rows,
  COUNTIF(item_revenue_in_usd IS NULL OR item_revenue_in_usd < 0) AS invalid_item_rev_rows,
  SUM(quantity) AS total_units_sold,
  ROUND(SUM(item_revenue_in_usd), 2) AS total_item_revenue_usd,
  (SELECT COUNT(*) FROM by_item_id) AS distinct_usable_item_ids,
  (SELECT COUNTIF(distinct_names > 1) FROM by_item_id) AS item_ids_with_multiple_names,
  (SELECT COUNTIF(distinct_categories > 1) FROM by_item_id) AS item_ids_with_multiple_categories
FROM order_items;
