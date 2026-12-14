-- GoogleSQL | US | Phase 3.2 Step 3: W92 Session Base
-- Run ID: p3_r20261208_01 | Governance: v1.0

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.session_base` AS
WITH eligible_events AS (
  SELECT *
  FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed`
  WHERE is_session_eligible = TRUE
),
agg AS (
  SELECT
    session_key,
    user_pseudo_id,
    ga_session_id,
    CAST(ga_session_id AS STRING) AS ga_session_id_text,
    MIN(event_date_parsed) AS first_observed_session_date,
    MIN(event_date) AS first_observed_session_date_str,
    MIN(event_timestamp) AS session_min_ts,
    MAX(event_timestamp) AS session_max_ts,
    MIN(event_ts_utc) AS session_min_ts_utc,
    MAX(event_ts_utc) AS session_max_ts_utc,
    COUNT(*) AS event_count,
    COUNTIF(event_name = 'session_start') AS session_start_count,
    COUNT(DISTINCT event_date) > 1 AS is_cross_day,
    MIN(source_table_suffix) = '20201101' AS touches_start_boundary,
    MAX(source_table_suffix) = '20210131' AS touches_end_boundary,
    -- Device validation
    COUNT(DISTINCT IF(
      raw_device_category IS NOT NULL
      AND LOWER(TRIM(raw_device_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      LOWER(TRIM(raw_device_category)),
      NULL
    )) AS usable_device_count,
    MAX(IF(
      raw_device_category IS NOT NULL
      AND LOWER(TRIM(raw_device_category)) NOT IN ('', '(not set)', '<other>', '(data deleted)'),
      LOWER(TRIM(raw_device_category)),
      NULL
    )) AS single_usable_device,
    -- Visitor type validation (from ga_session_number)
    COUNT(DISTINCT IF(
      snum_key_count = 1 AND snum_int_count = 1 AND ga_session_number > 0,
      ga_session_number,
      NULL
    )) AS usable_snum_count,
    MAX(IF(
      snum_key_count = 1 AND snum_int_count = 1 AND ga_session_number > 0,
      ga_session_number,
      NULL
    )) AS single_usable_snum,
    -- Event presence flags
    COUNTIF(event_name = 'view_item_list') > 0 AS has_view_item_list,
    COUNTIF(event_name = 'select_item') > 0 AS has_select_item,
    COUNTIF(event_name = 'view_item') > 0 AS has_view_item,
    COUNTIF(event_name = 'add_to_cart') > 0 AS has_add_to_cart,
    COUNTIF(event_name = 'begin_checkout') > 0 AS has_begin_checkout,
    COUNTIF(event_name = 'add_shipping_info') > 0 AS has_add_shipping_info,
    COUNTIF(event_name = 'add_payment_info') > 0 AS has_add_payment_info,
    COUNTIF(event_name = 'purchase') > 0 AS has_observed_purchase,
    COUNTIF(event_name = 'purchase') AS observed_purchase_event_count,
    COUNTIF(event_name = 'purchase' AND canonical_transaction_id IS NULL) AS unidentified_purchase_event_count,
    -- Sequential F3 arrays & timestamps
    MIN(IF(event_name = 'view_item', event_timestamp, NULL)) AS view_item_min_ts,
    ARRAY_AGG(IF(event_name = 'begin_checkout', event_timestamp, NULL) IGNORE NULLS ORDER BY event_timestamp) AS begin_checkout_ts_arr,
    ARRAY_AGG(IF(event_name = 'purchase', event_timestamp, NULL) IGNORE NULLS ORDER BY event_timestamp) AS observed_purchase_ts_arr,
    ARRAY_AGG(
      IF(event_name = 'purchase' AND canonical_transaction_id IS NOT NULL,
         STRUCT(event_timestamp AS ts, canonical_transaction_id AS order_key),
         NULL)
      IGNORE NULLS ORDER BY event_timestamp
    ) AS usable_id_purchase_arr
  FROM eligible_events
  GROUP BY session_key, user_pseudo_id, ga_session_id
)
SELECT
  session_key,
  user_pseudo_id,
  ga_session_id,
  ga_session_id_text,
  first_observed_session_date,
  first_observed_session_date_str,
  session_min_ts,
  session_max_ts,
  session_min_ts_utc,
  session_max_ts_utc,
  event_count,
  session_start_count,
  (session_start_count >= 1) AS has_session_start,
  (session_start_count = 1) AS has_single_session_start,
  (session_start_count > 1) AS has_multi_session_start,
  is_cross_day,
  touches_start_boundary,
  touches_end_boundary,
  usable_device_count,
  CASE
    WHEN usable_device_count = 1 THEN single_usable_device
    WHEN usable_device_count = 0 THEN 'Unknown'
    ELSE 'CONFLICT_EXCEPTION'
  END AS device_key,
  usable_snum_count,
  IF(usable_snum_count = 1, single_usable_snum, NULL) AS session_number,
  CASE
    WHEN usable_snum_count = 1 AND single_usable_snum = 1 THEN 'New'
    WHEN usable_snum_count = 1 AND single_usable_snum > 1 THEN 'Returning'
    ELSE 'Unknown'
  END AS visitor_type_key,
  has_view_item_list,
  has_select_item,
  has_view_item,
  has_add_to_cart,
  has_begin_checkout,
  has_add_shipping_info,
  has_add_payment_info,
  has_observed_purchase,
  observed_purchase_event_count,
  unidentified_purchase_event_count,
  view_item_min_ts,
  begin_checkout_ts_arr,
  observed_purchase_ts_arr,
  usable_id_purchase_arr
FROM agg;
