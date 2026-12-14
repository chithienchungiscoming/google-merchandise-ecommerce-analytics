-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Independent Review Validation 11: Device, Geo, User ID & New/Returning Coverage
-- Read-only; no cleaning or deduplication.

WITH events_base AS (
  SELECT
    user_pseudo_id,
    user_id,
    device.category AS device_category,
    geo.country AS geo_country,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_number') AS session_num
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),
session_agg AS (
  SELECT
    user_pseudo_id,
    sid,
    COUNT(*) AS events,
    COUNTIF(user_id IS NOT NULL AND LOWER(TRIM(user_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')) AS usable_user_id_events,
    COUNT(DISTINCT IF(device_category IS NOT NULL AND LOWER(TRIM(device_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'), device_category, NULL)) AS distinct_devices,
    ANY_VALUE(IF(device_category IS NOT NULL AND LOWER(TRIM(device_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'), device_category, NULL)) AS sample_device,
    COUNT(DISTINCT IF(geo_country IS NOT NULL AND LOWER(TRIM(geo_country)) NOT IN ('', '(not set)', '<other>', '(data deleted)'), geo_country, NULL)) AS distinct_countries,
    COUNTIF(geo_country IS NULL OR LOWER(TRIM(geo_country)) IN ('', '(not set)', '<other>', '(data deleted)')) AS unusable_country_events,
    MIN(session_num) AS min_session_num,
    MAX(session_num) AS max_session_num
  FROM events_base
  WHERE user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid > 0
  GROUP BY user_pseudo_id, sid
)
SELECT
  COUNT(*) AS candidate_sessions,
  COUNT(DISTINCT user_pseudo_id) AS distinct_users,
  COUNTIF(usable_user_id_events > 0) AS sessions_with_user_id,
  COUNTIF(distinct_devices = 0) AS sessions_missing_device,
  COUNTIF(distinct_devices = 1) AS sessions_single_device,
  COUNTIF(distinct_devices > 1) AS sessions_multi_device,
  COUNTIF(distinct_devices = 1 AND sample_device = 'desktop') AS desktop_sessions,
  COUNTIF(distinct_devices = 1 AND sample_device = 'mobile') AS mobile_sessions,
  COUNTIF(distinct_devices = 1 AND sample_device = 'tablet') AS tablet_sessions,
  COUNTIF(distinct_countries = 0) AS sessions_missing_country,
  COUNTIF(distinct_countries = 1) AS sessions_single_country,
  COUNTIF(distinct_countries > 1) AS sessions_multi_country,
  COUNTIF(min_session_num = 1) AS new_user_sessions_num1,
  COUNTIF(min_session_num > 1) AS returning_user_sessions_gt1,
  COUNTIF(min_session_num IS NULL OR min_session_num <= 0) AS invalid_session_num_sessions,
  COUNTIF(min_session_num != max_session_num) AS sessions_with_changing_session_num
FROM session_agg;
