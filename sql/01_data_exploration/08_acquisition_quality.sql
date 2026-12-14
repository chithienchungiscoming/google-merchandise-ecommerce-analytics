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
scoped AS (
 SELECT *,ARRAY(
   SELECT AS STRUCT field,raw_value
   FROM UNNEST([
    STRUCT('source' AS field,traffic_source.source AS raw_value),
    STRUCT('medium' AS field,traffic_source.medium AS raw_value),
    STRUCT('campaign' AS field,traffic_source.name AS raw_value)
   ])
 ) AS first_user_fields
 FROM base
), observations AS (
 SELECT table_day,event_name,user_pseudo_id,s,eligible,'first_user' AS scope,
 f.field,f.raw_value,1 AS key_count,TRUE AS is_string_slot
 FROM scoped CROSS JOIN UNNEST(first_user_fields) f
 UNION ALL
 SELECT table_day,event_name,user_pseudo_id,s,eligible,'event_parameter',field,
 (SELECT MAX(p.value.string_value) FROM UNNEST(acquisition) p WHERE p.key=field),
 (SELECT COUNT(*) FROM UNNEST(acquisition) p WHERE p.key=field),
 (SELECT COUNTIF(p.value.string_value IS NOT NULL)>0 FROM UNNEST(acquisition) p WHERE p.key=field)
 FROM scoped CROSS JOIN UNNEST(['source','medium','campaign']) AS field
)
SELECT scope,field,event_name,COUNT(*) AS events,
 COUNTIF(key_count=0) AS missing_key,
 COUNTIF(key_count>1) AS duplicate_key,
 COUNTIF(raw_value IS NULL) AS null_value,
 COUNTIF(TRIM(raw_value)='') AS blank_value,
 COUNTIF(LOWER(TRIM(raw_value))='(not set)') AS not_set_value,
 COUNTIF(LOWER(TRIM(raw_value))='<other>') AS other_placeholder,
 COUNTIF(LOWER(TRIM(raw_value))='(data deleted)') AS deleted_placeholder,
 COUNTIF(key_count=1 AND is_string_slot AND NOT (raw_value IS NULL OR LOWER(TRIM(raw_value)) IN ('', '(not set)', '<other>', '(data deleted)'))) AS usable_label_events,
 COUNTIF(raw_value IN ('(direct)','(none)','(organic)','(referral)')) AS recognized_special_labels,
 COUNT(DISTINCT IF(key_count=1 AND NOT (raw_value IS NULL OR LOWER(TRIM(raw_value)) IN ('', '(not set)', '<other>', '(data deleted)')),raw_value,NULL)) AS distinct_usable_labels
FROM observations GROUP BY scope,field,event_name ORDER BY scope,field,event_name;
-- Do not equate event parameters with session attribution.
-- (direct)/(none)/(organic)/(referral) are retained; not marked as missing.
-- Missing key/null_value overlap; do not add diagnostic counts.
