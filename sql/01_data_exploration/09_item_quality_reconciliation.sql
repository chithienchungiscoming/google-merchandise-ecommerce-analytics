-- GoogleSQL | US | 2020-11-01 through 2021-01-31.
-- Run this file independently. Read-only; no cleaning or deduplication.
-- Not yet executed on BigQuery. Inspect estimated bytes before Run.
-- Placeholder flags are diagnostic: NULL, blank, (not set), <Other>, (data deleted).

WITH event_items AS (
 SELECT _TABLE_SUFFIX AS table_day,event_name,ecommerce,
 ARRAY_LENGTH(items) AS item_rows,
 (SELECT AS STRUCT COUNT(*) AS n,
   COUNTIF((i.item_id IS NULL OR LOWER(TRIM(i.item_id)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_ids,
   COUNTIF((i.item_name IS NULL OR LOWER(TRIM(i.item_name)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_names,
   COUNTIF((i.item_category IS NULL OR LOWER(TRIM(i.item_category)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_categories,
   COUNTIF(i.quantity IS NULL) AS null_quantity,
   COUNTIF(i.quantity<=0) AS nonpositive_quantity,
   COUNTIF(i.price_in_usd IS NULL) AS null_price,
   COUNTIF(i.price_in_usd<0) AS negative_price,
   COUNTIF(i.item_revenue_in_usd IS NULL) AS null_revenue,
   COUNTIF(IS_NAN(i.item_revenue_in_usd) OR IS_INF(i.item_revenue_in_usd)) AS nonfinite_revenue,
   COUNTIF(IS_NAN(i.price_in_usd) OR IS_INF(i.price_in_usd)) AS nonfinite_price,
   COUNTIF(i.item_revenue_in_usd<0) AS negative_revenue,
   COUNTIF(i.item_revenue_in_usd=0) AS zero_revenue,
   COUNT(DISTINCT IF(NOT (i.item_id IS NULL OR LOWER(TRIM(i.item_id)) IN ('', '(not set)', '<other>', '(data deleted)')),i.item_id,NULL)) AS distinct_usable_ids,
   SUM(i.quantity) AS quantity_sum,
   SUM(i.item_revenue_in_usd) AS revenue_sum,
   COUNTIF(i.quantity IS NOT NULL AND i.price_in_usd IS NOT NULL AND i.item_revenue_in_usd IS NOT NULL
     AND ABS(i.quantity*i.price_in_usd-i.item_revenue_in_usd)>0.01) AS price_quantity_mismatches
  FROM UNNEST(items) i) AS q
 FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
 WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
 AND event_name IN ('view_item_list','select_item','view_item','add_to_cart',
 'begin_checkout','add_shipping_info','add_payment_info','purchase','refund')
)
SELECT IF(GROUPING(table_day)=1,'ALL',table_day) AS report_day,event_name,
 COUNT(*) AS events,COUNTIF(q.n=0) AS events_without_items,
 SUM(q.n) AS item_rows,SUM(q.unusable_ids) AS unusable_item_id_rows,
 SUM(q.unusable_names) AS unusable_item_name_rows,
 SUM(q.unusable_categories) AS unusable_category_rows,
 SUM(q.null_quantity) AS null_quantity_rows,SUM(q.nonpositive_quantity) AS nonpositive_quantity_rows,
 SUM(q.null_price) AS null_usd_price_rows,SUM(q.negative_price) AS negative_usd_price_rows,
 SUM(q.null_revenue) AS null_usd_item_revenue_rows,
 SUM(q.negative_revenue) AS negative_usd_item_revenue_rows,
 SUM(q.zero_revenue) AS zero_usd_item_revenue_rows,
 SUM(q.nonfinite_revenue) AS nonfinite_revenue_rows,SUM(q.nonfinite_price) AS nonfinite_price_rows,
 COUNTIF(q.n-q.unusable_ids>q.distinct_usable_ids) AS events_with_repeated_usable_item_id,
 COUNTIF(event_name='purchase' AND q.n>0 AND q.null_quantity=0
  AND ecommerce.total_item_quantity IS NOT NULL) AS quantity_comparable_events,
 COUNTIF(event_name='purchase' AND q.n>0 AND q.null_quantity=0
  AND ecommerce.total_item_quantity IS NOT NULL
  AND q.quantity_sum!=ecommerce.total_item_quantity) AS quantity_mismatch_events,
 COUNTIF(event_name='purchase' AND q.n>0 AND q.null_revenue=0 AND q.nonfinite_revenue=0
  AND ecommerce.purchase_revenue_in_usd IS NOT NULL
  AND NOT IS_NAN(ecommerce.purchase_revenue_in_usd) AND NOT IS_INF(ecommerce.purchase_revenue_in_usd))
 AS revenue_comparable_events,
 COUNTIF(event_name='purchase' AND q.n>0 AND q.null_revenue=0 AND q.nonfinite_revenue=0
  AND ecommerce.purchase_revenue_in_usd IS NOT NULL
  AND NOT IS_NAN(ecommerce.purchase_revenue_in_usd) AND NOT IS_INF(ecommerce.purchase_revenue_in_usd)
  AND ABS(q.revenue_sum-ecommerce.purchase_revenue_in_usd)>0.01) AS revenue_mismatch_events,
 SUM(IF(event_name='purchase',q.price_quantity_mismatches,0)) AS purchase_price_quantity_mismatch_rows
FROM event_items
GROUP BY GROUPING SETS ((table_day,event_name),(event_name))
ORDER BY report_day,event_name;
-- Revenue mismatch threshold USD 0.01 is a diagnostic tolerance, not a business target.
-- Repeated item IDs may be legitimate lines/variants: do not auto-deduplicate.
-- Missing item revenue on non-purchase events is not automatically a tracking error.
-- Reconciliation uses full nonnull item arrays, never converts missing values to zero.
