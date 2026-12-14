-- GoogleSQL | US | 2020-11-01 through 2021-01-31.
-- Run this file independently. Read-only; no cleaning or deduplication.
-- Not yet executed on BigQuery. Inspect estimated bytes before Run.
-- Placeholder flags are diagnostic: NULL, blank, (not set), <Other>, (data deleted).

WITH purchases AS (
 SELECT _TABLE_SUFFIX AS table_day,user_pseudo_id,event_timestamp,ecommerce,items,
  (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key='currency') AS currency_key_count,
  (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key='currency') AS raw_currency
 FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131' AND event_name='purchase'
), classified AS (
 SELECT *, (ecommerce.transaction_id IS NULL OR LOWER(TRIM(ecommerce.transaction_id)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_transaction_id,
  CASE WHEN currency_key_count=0 THEN '[missing key]'
       WHEN currency_key_count>1 THEN '[duplicate key]'
       WHEN (raw_currency IS NULL OR LOWER(TRIM(raw_currency)) IN ('', '(not set)', '<other>', '(data deleted)')) THEN '[empty/placeholder]'
       ELSE UPPER(TRIM(raw_currency)) END AS currency_status
 FROM purchases
)

SELECT IF(GROUPING(table_day)=1,'ALL',table_day) AS report_day,currency_status,
 COUNT(*) AS purchase_events,
 COUNTIF(unusable_transaction_id) AS unusable_id_events,
 ROUND(100*SAFE_DIVIDE(COUNTIF(unusable_transaction_id),COUNT(*)),2) AS unusable_id_pct,
 COUNT(DISTINCT IF(NOT unusable_transaction_id,ecommerce.transaction_id,NULL)) AS candidate_transaction_ids,
 COUNTIF(ecommerce.purchase_revenue_in_usd IS NULL) AS usd_null,
 COUNTIF(ecommerce.purchase_revenue_in_usd=0) AS usd_zero,
 COUNTIF(ecommerce.purchase_revenue_in_usd<0) AS usd_negative,
 COUNTIF(ecommerce.purchase_revenue_in_usd>0) AS usd_positive,
 COUNTIF(IS_NAN(ecommerce.purchase_revenue_in_usd) OR IS_INF(ecommerce.purchase_revenue_in_usd)) AS usd_nonfinite,
 COUNTIF(ecommerce.purchase_revenue IS NULL) AS local_revenue_null,
 COUNTIF(ecommerce.purchase_revenue=0) AS local_revenue_zero,
 COUNTIF(ecommerce.purchase_revenue<0) AS local_revenue_negative,
 COUNTIF(IS_NAN(ecommerce.purchase_revenue) OR IS_INF(ecommerce.purchase_revenue)) AS local_revenue_nonfinite,
 SUM(ecommerce.purchase_revenue_in_usd) AS raw_event_usd_sum_NOT_validated_sales,
 SUM(ecommerce.purchase_revenue) AS raw_event_local_sum_within_currency,
 COUNTIF(ARRAY_LENGTH(items)=0 OR items IS NULL) AS events_without_items,
 COUNTIF(unusable_transaction_id AND ecommerce.purchase_revenue_in_usd>0) AS positive_usd_without_usable_id
FROM classified
GROUP BY GROUPING SETS ((table_day,currency_status),(currency_status))
ORDER BY report_day,currency_status;
-- Do not sum local revenue across currency_status.
-- Candidate IDs are NOT validated orders. ALL and daily rows overlap.
