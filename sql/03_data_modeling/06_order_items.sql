-- GoogleSQL | US | Phase 3.2 Step 6: Representative Order Items & Basket Aggregates (fact_order_items, fact_orders)
-- Run ID: p3_r20261208_01 | Governance: v1.0

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.order_basket_agg_internal` AS
WITH unnested AS (
  SELECT
    o.order_key,
    item_offset,
    item.item_id AS raw_item_id,
    item.item_name AS raw_item_name,
    item.item_category AS raw_item_category,
    item.item_brand AS raw_item_brand,
    item.item_variant AS raw_item_variant,
    item.quantity,
    item.price_in_usd AS price_usd,
    item.item_revenue_in_usd AS item_revenue_usd,
    IF(
      item.item_id IS NOT NULL AND LOWER(TRIM(item.item_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(item.item_id),
      'Unknown'
    ) AS product_key,
    IF(
      item.item_category IS NOT NULL AND LOWER(TRIM(item.item_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(item.item_category),
      'Unknown'
    ) AS recorded_category_key
  FROM `e-commerce-analytics-516910.p3_r20261208_01.canonical_orders_internal` o
  CROSS JOIN UNNEST(o.items) AS item WITH OFFSET AS item_offset
)
SELECT
  order_key,
  COUNT(*) AS order_item_line_count,
  SUM(quantity) AS order_units,
  COUNT(DISTINCT IF(product_key != 'Unknown', product_key, NULL)) AS order_distinct_products,
  SUM(item_revenue_usd) AS order_item_revenue_usd,
  CASE
    WHEN COUNT(DISTINCT IF(product_key != 'Unknown', product_key, NULL)) = 1 THEN '1'
    WHEN COUNT(DISTINCT IF(product_key != 'Unknown', product_key, NULL)) = 2 THEN '2'
    WHEN COUNT(DISTINCT IF(product_key != 'Unknown', product_key, NULL)) >= 3 THEN '3+'
    ELSE 'Unknown'
  END AS basket_bucket_key,
  (SUM(quantity) > 1) AS is_multi_unit_basket
FROM unnested
GROUP BY order_key;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.fact_orders` AS
SELECT
  o.order_key,
  o.canonical_transaction_id,
  o.representative_id_source,
  o.session_key,
  o.user_pseudo_id,
  o.ga_session_id_text,
  o.order_date,
  o.rep_event_date AS order_date_str,
  s.first_observed_session_date,
  s.first_observed_session_date_str,
  s.device_key,
  s.visitor_type_key,
  o.rep_event_timestamp,
  o.rep_event_ts_utc,
  o.rep_record_sha256,
  o.first_source_timestamp,
  o.last_source_timestamp,
  o.source_event_count,
  o.duplicate_count,
  o.string_id_event_count,
  o.int64_id_event_count,
  o.has_identity_or_revenue_conflict,
  o.rep_raw_ecom_transaction_id,
  o.purchase_revenue_usd,
  o.raw_local_purchase_revenue,
  o.raw_total_item_quantity,
  o.raw_tax_value_usd,
  o.raw_shipping_value_usd,
  o.raw_currency,
  b.order_units,
  b.order_item_line_count,
  b.order_distinct_products,
  b.basket_bucket_key,
  b.is_multi_unit_basket,
  b.order_item_revenue_usd,
  (o.purchase_revenue_usd - b.order_item_revenue_usd) AS order_item_residual_usd,
  'v1.0' AS governance_version,
  'p3_r20261208_01' AS run_id
FROM `e-commerce-analytics-516910.p3_r20261208_01.canonical_orders_internal` o
JOIN `e-commerce-analytics-516910.p3_r20261208_01.session_base` s
  USING (session_key)
JOIN `e-commerce-analytics-516910.p3_r20261208_01.order_basket_agg_internal` b
  USING (order_key);

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items` AS
SELECT
  o.order_key,
  CONCAT(o.order_key, '|', CAST(item_offset AS STRING)) AS order_item_key,
  item_offset,
  o.session_key,
  o.user_pseudo_id,
  o.order_date,
  s.first_observed_session_date,
  s.device_key,
  s.visitor_type_key,
  b.basket_bucket_key,
  IF(
    item.item_id IS NOT NULL AND LOWER(TRIM(item.item_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
    TRIM(item.item_id),
    'Unknown'
  ) AS product_key,
  IF(
    item.item_category IS NOT NULL AND LOWER(TRIM(item.item_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
    TRIM(item.item_category),
    'Unknown'
  ) AS recorded_category_key,
  item.item_id AS raw_item_id,
  item.item_name AS raw_item_name,
  item.item_category AS raw_item_category,
  item.item_brand AS raw_item_brand,
  item.item_variant AS raw_item_variant,
  item.quantity,
  item.price_in_usd AS price_usd,
  item.item_revenue_in_usd AS item_revenue_usd,
  o.rep_record_sha256,
  'v1.0' AS governance_version,
  'p3_r20261208_01' AS run_id
FROM `e-commerce-analytics-516910.p3_r20261208_01.canonical_orders_internal` o
JOIN `e-commerce-analytics-516910.p3_r20261208_01.session_base` s
  USING (session_key)
JOIN `e-commerce-analytics-516910.p3_r20261208_01.order_basket_agg_internal` b
  USING (order_key)
CROSS JOIN UNNEST(o.items) AS item WITH OFFSET AS item_offset;
