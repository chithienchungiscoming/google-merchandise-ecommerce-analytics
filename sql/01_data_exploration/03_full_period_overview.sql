-- GoogleSQL | US | 2020-11-01 through 2021-01-31.
-- Run this file independently. Read-only; no cleaning or deduplication.
-- Not yet executed on BigQuery. Inspect estimated bytes before Run.
-- Placeholder flags are diagnostic: NULL, blank, (not set), <Other>, (data deleted).

SELECT IF(GROUPING(_TABLE_SUFFIX)=1,'ALL',_TABLE_SUFFIX) AS table_day,
  COUNT(*) AS events, COUNT(DISTINCT user_pseudo_id) AS raw_distinct_pseudo_ids,
  COUNT(DISTINCT event_name) AS event_types,
  COUNTIF((user_pseudo_id IS NULL OR LOWER(TRIM(user_pseudo_id)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_user_id_events,
  COUNTIF(event_timestamp IS NULL) AS null_timestamp_events,
  COUNTIF(SAFE.PARSE_DATE('%Y%m%d',event_date) IS NULL) AS invalid_event_dates,
  COUNTIF(event_date != _TABLE_SUFFIX) AS event_date_table_mismatches,
  COUNTIF(event_name='purchase') AS purchase_events,
  COUNTIF(event_name='refund') AS refund_events,
  COUNTIF(platform IS NULL OR platform!='WEB') AS null_or_non_web_events
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
GROUP BY GROUPING SETS ((_TABLE_SUFFIX),())
ORDER BY table_day;
