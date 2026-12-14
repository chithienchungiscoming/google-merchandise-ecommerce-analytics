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
,
by_id AS (
 SELECT ecommerce.transaction_id AS transaction_id,COUNT(*) AS purchase_events,
 COUNT(DISTINCT table_day) AS days_seen,MIN(table_day) AS first_day,MAX(table_day) AS last_day,
 COUNT(DISTINCT user_pseudo_id) AS distinct_raw_users,
 COUNTIF((user_pseudo_id IS NULL OR LOWER(TRIM(user_pseudo_id)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_user_events,
 COUNT(DISTINCT currency_status) AS currency_variants,
 COUNT(DISTINCT ecommerce.purchase_revenue_in_usd) AS nonnull_usd_variants,
 COUNTIF(ecommerce.purchase_revenue_in_usd IS NULL) AS null_usd_events,
 MIN(ecommerce.purchase_revenue_in_usd) AS min_usd,MAX(ecommerce.purchase_revenue_in_usd) AS max_usd,
 COUNT(DISTINCT ecommerce.purchase_revenue) AS nonnull_local_variants,
 COUNT(DISTINCT TO_JSON_STRING(items)) AS item_payload_variants,
 COUNTIF(ecommerce.transaction_id!=TRIM(ecommerce.transaction_id)) AS whitespace_id_events
 FROM classified WHERE NOT unusable_transaction_id GROUP BY transaction_id
)
SELECT * FROM by_id
ORDER BY purchase_events DESC,transaction_id;
-- Each row is one candidate ID across the full period.
-- >1 event may be a repeated send, reuse or conflict: do not auto-delete.
-- COUNT DISTINCT ignores NULL; null_usd_events is reported separately.
-- Item array order differences can create different payloads without a business conflict.
