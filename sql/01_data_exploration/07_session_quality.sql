-- GoogleSQL | US | 2020-11-01 through 2021-01-31.
-- Run this file independently. Read-only; no cleaning or deduplication.
-- Not yet executed on BigQuery. Inspect estimated bytes before Run.
-- Placeholder flags are diagnostic: NULL, blank, (not set), <Other>, (data deleted).

WITH raw AS (
 SELECT _TABLE_SUFFIX AS table_day,event_date,event_timestamp,event_name,user_pseudo_id,stream_id,
 traffic_source,ecommerce,
 (SELECT AS STRUCT COUNT(*) AS key_count,COUNTIF(p.value.int_value IS NOT NULL) AS int_count,
   MAX(p.value.int_value) AS sid
  FROM UNNEST(event_params) p WHERE p.key='ga_session_id') AS s,
 ARRAY(SELECT AS STRUCT p.key,p.value FROM UNNEST(event_params) p
       WHERE p.key IN ('source','medium','campaign')) AS acquisition
 FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
), base AS (
 SELECT *,NOT (user_pseudo_id IS NULL OR LOWER(TRIM(user_pseudo_id)) IN ('', '(not set)', '<other>', '(data deleted)')) AND s.key_count=1 AND s.int_count=1 AND s.sid>0 AS eligible
 FROM raw
)
,
sessions AS (
 SELECT user_pseudo_id,s.sid,
 COUNT(*) AS events,COUNTIF(event_name='session_start') AS starts,
 COUNTIF(event_name='purchase') AS purchases,
 COUNT(DISTINCT IF(NOT (ecommerce.transaction_id IS NULL OR LOWER(TRIM(ecommerce.transaction_id)) IN ('', '(not set)', '<other>', '(data deleted)')),ecommerce.transaction_id,NULL)) AS candidate_ids,
 COUNT(DISTINCT stream_id) AS streams,COUNTIF(stream_id IS NULL) AS null_stream_events,
 COUNT(DISTINCT event_date) AS event_dates,
 MIN(event_timestamp) AS first_ts,MAX(event_timestamp) AS last_ts,
 MIN(table_day) AS first_day,MAX(table_day) AS last_day,
 COUNTIF(event_timestamp IS NULL) AS null_timestamp_events
 FROM base WHERE eligible GROUP BY user_pseudo_id,s.sid
)
SELECT 'event_eligibility' AS section,TO_JSON_STRING(STRUCT(
 COUNT(*) AS events,COUNTIF(NOT eligible) AS excluded_events,
 COUNTIF((user_pseudo_id IS NULL OR LOWER(TRIM(user_pseudo_id)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS unusable_user_events,
 COUNTIF(s.key_count=0) AS missing_session_key,
 COUNTIF(s.key_count>1) AS duplicate_session_key,
 COUNTIF(s.key_count=1 AND s.int_count=0) AS single_key_without_integer,
 COUNTIF(s.key_count=1 AND s.int_count=1 AND s.sid<=0) AS nonpositive_session_id,
 COUNTIF(event_name='purchase' AND NOT eligible) AS excluded_purchase_events
)) AS metrics_json FROM base
UNION ALL
SELECT 'candidate_sessions',TO_JSON_STRING(STRUCT(
 COUNT(*) AS candidate_sessions,COUNTIF(starts=0) AS no_session_start,
 COUNTIF(starts>1) AS multiple_session_starts,
 COUNTIF(purchases>0) AS sessions_with_purchase_events,
 COUNTIF(purchases>1) AS multiple_purchase_events,
 COUNTIF(candidate_ids>1) AS multiple_candidate_transaction_ids,
 COUNTIF(streams>1) AS cross_stream_candidates,
 COUNTIF(null_stream_events>0) AS candidates_with_null_stream,
 COUNTIF(event_dates>1) AS crosses_event_dates,
 COUNTIF(last_ts-first_ts>86400000000) AS observed_span_over_24h,
 COUNTIF(null_timestamp_events>0) AS candidates_with_null_timestamp,
 COUNTIF(first_day='20201101') AS touches_start_boundary,
 COUNTIF(last_day='20210131') AS touches_end_boundary
)) FROM sessions;
-- Candidate key: (user_pseudo_id, integer ga_session_id), not sid alone.
-- Span >24h is an investigation flag, NOT an automatic invalid-session rule.
-- Observation boundaries can hide starts or later purchases.
