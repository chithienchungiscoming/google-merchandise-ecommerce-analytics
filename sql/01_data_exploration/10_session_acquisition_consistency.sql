-- GoogleSQL | US | Read-only. Not yet executed. Inspect estimated bytes.
-- Companion to 07 and 08: candidate sessions with all-events acquisition coverage.
WITH raw AS (
 SELECT user_pseudo_id,event_timestamp,event_name,
  (SELECT AS STRUCT COUNT(*) AS n,COUNTIF(p.value.int_value IS NOT NULL) AS ints,
     MAX(p.value.int_value) AS id
   FROM UNNEST(event_params) p WHERE p.key='ga_session_id') AS sid,
  ARRAY(SELECT AS STRUCT k,
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key=k) AS n,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key=k) AS v
   FROM UNNEST(['source','medium','campaign']) k) AS labels
 FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
 WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
), sessions AS (
 SELECT user_pseudo_id,sid.id,l.k,
  COUNT(*) AS events,
  COUNTIF(l.n>1) AS duplicate_key_events,
  COUNTIF(l.n=1 AND l.v IS NOT NULL AND LOWER(TRIM(l.v)) NOT IN
    ('','(not set)','<other>','(data deleted)')) AS usable_events,
  COUNT(DISTINCT IF(l.n=1 AND l.v IS NOT NULL AND LOWER(TRIM(l.v)) NOT IN
    ('','(not set)','<other>','(data deleted)'),l.v,NULL)) AS usable_label_variants,
  COUNTIF(event_name='session_start') AS start_events,
  COUNTIF(event_name='session_start' AND l.n=1 AND l.v IS NOT NULL
    AND LOWER(TRIM(l.v)) NOT IN ('','(not set)','<other>','(data deleted)')) AS starts_with_label
 FROM raw CROSS JOIN UNNEST(labels) l
 WHERE user_pseudo_id IS NOT NULL AND LOWER(TRIM(user_pseudo_id)) NOT IN
   ('','(not set)','<other>','(data deleted)')
   AND sid.n=1 AND sid.ints=1 AND sid.id>0
 GROUP BY user_pseudo_id,sid.id,l.k
)
SELECT k AS parameter_key,COUNT(*) AS candidate_sessions,
 COUNTIF(usable_events=0) AS no_usable_label_anywhere,
 COUNTIF(usable_events>0) AS has_usable_label_somewhere,
 COUNTIF(usable_events=events) AS every_event_has_usable_label,
 COUNTIF(usable_label_variants>1) AS multiple_usable_labels_within_session,
 COUNTIF(duplicate_key_events>0) AS sessions_with_duplicate_parameter_keys,
 COUNTIF(start_events=0) AS sessions_without_start,
 COUNTIF(start_events>0 AND starts_with_label=0) AS start_exists_but_label_unavailable,
 COUNTIF(start_events>0 AND starts_with_label=0 AND usable_events>0)
   AS label_only_found_outside_start
FROM sessions GROUP BY k ORDER BY k;
-- Multiple labels are an attribution investigation, not automatically bad data.
-- Candidate key is user_pseudo_id + ga_session_id; inspect cross-stream flags in 07.
