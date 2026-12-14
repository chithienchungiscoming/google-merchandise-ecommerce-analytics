-- GoogleSQL | US | Phase 3.2 Step 7: Conformed Dimensions & Role-Playing Date Tables
-- Run ID: p3_r20261208_01 | Governance: v1.0

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_date` AS
WITH dates AS (
  SELECT d AS date_key
  FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2020-11-01', DATE '2021-01-31')) AS d
)
SELECT
  date_key,
  FORMAT_DATE('%Y%m%d', date_key) AS date_str,
  EXTRACT(YEAR FROM date_key) AS year,
  EXTRACT(MONTH FROM date_key) AS month,
  FORMAT_DATE('%Y-%m', date_key) AS year_month,
  FORMAT_DATE('%b %Y', date_key) AS month_label,
  EXTRACT(DAY FROM LAST_DAY(date_key, MONTH)) AS month_days,
  EXTRACT(DAY FROM date_key) AS day_of_month,
  MOD(EXTRACT(DAYOFWEEK FROM date_key) + 5, 7) + 1 AS iso_day_of_week,
  FORMAT_DATE('%a', date_key) AS day_name,
  DATE_TRUNC(date_key, WEEK(MONDAY)) AS iso_week_start,
  DATE_ADD(DATE_TRUNC(date_key, WEEK(MONDAY)), INTERVAL 6 DAY) AS iso_week_end,
  (
    DATE_TRUNC(date_key, WEEK(MONDAY)) >= DATE '2020-11-01'
    AND DATE_ADD(DATE_TRUNC(date_key, WEEK(MONDAY)), INTERVAL 6 DAY) <= DATE '2021-01-31'
  ) AS is_complete_week,
  (date_key >= DATE '2020-11-26') AS is_w67_window
FROM dates;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_session_date` AS
SELECT
  date_key AS session_date_key,
  'First-observed Session Date' AS date_role,
  * EXCEPT (date_key)
FROM `e-commerce-analytics-516910.p3_r20261208_01.dim_date`;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_order_date` AS
SELECT
  date_key AS order_date_key,
  'Order Date' AS date_role,
  * EXCEPT (date_key)
FROM `e-commerce-analytics-516910.p3_r20261208_01.dim_date`;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_cart_date_67d` AS
SELECT
  date_key AS cart_date_67d_key,
  'First-observed Date within 67d Event Window' AS date_role,
  * EXCEPT (date_key)
FROM `e-commerce-analytics-516910.p3_r20261208_01.dim_date`
WHERE date_key >= DATE '2020-11-26';

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_device` AS
SELECT device_key, device_label, sort_order
FROM UNNEST([
  STRUCT('desktop' AS device_key, 'Desktop' AS device_label, 1 AS sort_order),
  STRUCT('mobile', 'Mobile', 2),
  STRUCT('tablet', 'Tablet', 3),
  STRUCT('Unknown', 'Unknown', 99)
]);

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_visitor_type` AS
SELECT visitor_type_key, visitor_type_label, sort_order
FROM UNNEST([
  STRUCT('New' AS visitor_type_key, 'New (session_number = 1)' AS visitor_type_label, 1 AS sort_order),
  STRUCT('Returning', 'Returning (session_number > 1)', 2),
  STRUCT('Unknown', 'Unknown', 99)
]);

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_basket_size` AS
SELECT basket_bucket_key, basket_bucket_label, sort_order
FROM UNNEST([
  STRUCT('1' AS basket_bucket_key, '1 Distinct Product' AS basket_bucket_label, 1 AS sort_order),
  STRUCT('2', '2 Distinct Products', 2),
  STRUCT('3+', '3+ Distinct Products', 3),
  STRUCT('Unknown', 'Unknown / Violation', 99)
]);

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_product` AS
WITH prod_stats AS (
  SELECT
    product_key,
    COUNT(*) AS w92_rep_line_count,
    COUNT(DISTINCT order_key) AS w92_rep_order_count,
    SUM(quantity) AS w92_rep_units,
    SUM(item_revenue_usd) AS w92_rep_item_revenue_usd,
    COUNT(DISTINCT raw_item_name) AS distinct_raw_name_count,
    COUNT(DISTINCT IF(
      raw_item_name IS NOT NULL AND LOWER(TRIM(raw_item_name)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_name),
      NULL
    )) AS distinct_usable_name_count,
    MAX(IF(
      raw_item_name IS NOT NULL AND LOWER(TRIM(raw_item_name)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_name),
      NULL
    )) AS single_usable_name,
    STRING_AGG(DISTINCT IF(
      raw_item_name IS NOT NULL AND LOWER(TRIM(raw_item_name)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_name),
      NULL
    ), ' | ' ORDER BY IF(
      raw_item_name IS NOT NULL AND LOWER(TRIM(raw_item_name)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_name),
      NULL
    )) AS recorded_names_all,
    COUNT(DISTINCT raw_item_category) AS distinct_raw_category_count,
    COUNT(DISTINCT IF(recorded_category_key != 'Unknown', recorded_category_key, NULL)) AS distinct_usable_category_count,
    COUNT(DISTINCT IF(
      raw_item_brand IS NOT NULL AND LOWER(TRIM(raw_item_brand)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_brand),
      NULL
    )) AS distinct_usable_brand_count,
    COUNT(DISTINCT IF(
      raw_item_variant IS NOT NULL AND LOWER(TRIM(raw_item_variant)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      TRIM(raw_item_variant),
      NULL
    )) AS distinct_usable_variant_count
  FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items`
  GROUP BY product_key
)
SELECT
  product_key,
  CASE
    WHEN product_key = 'Unknown' THEN 'Unknown'
    WHEN distinct_usable_name_count = 1 THEN single_usable_name
    WHEN distinct_usable_name_count > 1 THEN CONCAT(product_key, ' - multiple recorded names')
    ELSE CONCAT(product_key, ' - Unknown')
  END AS product_display_name,
  (distinct_usable_name_count > 1) AS is_multi_name,
  (distinct_usable_category_count > 1) AS is_multi_usable_category,
  (distinct_raw_category_count > 1) AS is_multi_raw_category,
  (distinct_usable_brand_count > 1) AS is_multi_usable_brand,
  (distinct_usable_variant_count > 1) AS is_multi_usable_variant,
  distinct_raw_name_count,
  distinct_usable_name_count,
  distinct_raw_category_count,
  distinct_usable_category_count,
  distinct_usable_brand_count,
  distinct_usable_variant_count,
  recorded_names_all,
  w92_rep_line_count,
  w92_rep_order_count,
  w92_rep_units,
  w92_rep_item_revenue_usd,
  'W92_SNAPSHOT_FIXED' AS snapshot_scope
FROM prod_stats;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dim_recorded_category` AS
SELECT
  recorded_category_key,
  (recorded_category_key = 'Unknown') AS is_unknown,
  COUNT(*) AS w92_rep_line_count,
  SUM(item_revenue_usd) AS w92_rep_item_revenue_usd
FROM `e-commerce-analytics-516910.p3_r20261208_01.fact_order_items`
GROUP BY recorded_category_key;
