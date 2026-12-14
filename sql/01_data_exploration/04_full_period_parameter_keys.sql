-- GoogleSQL | US | 2020-11-01 through 2021-01-31.
-- Run this file independently. Read-only; no cleaning or deduplication.
-- Not yet executed on BigQuery. Inspect estimated bytes before Run.
-- Placeholder flags are diagnostic: NULL, blank, (not set), <Other>, (data deleted).

WITH event_keys AS (
 SELECT event_name, ARRAY(
   SELECT AS STRUCT p.key, COUNT(*) AS occurrences,
    COUNTIF(p.value.string_value IS NOT NULL) AS strings,
    COUNTIF(p.value.int_value IS NOT NULL) AS integers,
    COUNTIF(p.value.float_value IS NOT NULL) AS floats,
    COUNTIF(p.value.double_value IS NOT NULL) AS doubles,
    COUNTIF(p.value.string_value IS NULL AND p.value.int_value IS NULL
      AND p.value.float_value IS NULL AND p.value.double_value IS NULL) AS empty_values,
    COUNTIF(IF(p.value.string_value IS NOT NULL,1,0)+IF(p.value.int_value IS NOT NULL,1,0)
      +IF(p.value.float_value IS NOT NULL,1,0)+IF(p.value.double_value IS NOT NULL,1,0)>1) AS multi_typed_values
   FROM UNNEST(event_params) p GROUP BY p.key
 ) AS keys
 FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
), totals AS (SELECT event_name,COUNT(*) AS events FROM event_keys GROUP BY event_name)
SELECT e.event_name,k.key,t.events,COUNT(*) AS events_with_key,
 ROUND(100*SAFE_DIVIDE(COUNT(*),t.events),2) AS coverage_pct,
 COUNTIF(k.occurrences>1) AS events_with_duplicate_key,
 SUM(k.strings) AS string_values,SUM(k.integers) AS integer_values,
 SUM(k.floats) AS float_values,SUM(k.doubles) AS double_values,
 SUM(k.empty_values) AS empty_values,SUM(k.multi_typed_values) AS multi_typed_values
FROM event_keys e CROSS JOIN UNNEST(e.keys) k JOIN totals t USING(event_name)
GROUP BY e.event_name,k.key,t.events ORDER BY k.key,e.event_name;
