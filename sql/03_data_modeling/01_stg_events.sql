-- GoogleSQL | US | Phase 3.2 Step 1: Shared Typed Event Staging (W92: 2020-11-01 to 2021-01-31)
-- Run ID: p3_r20261208_01 | Governance: v1.0
-- Preserves all 4,295,584 source rows; derives canonical_transaction_id once.

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed` AS
WITH extracted AS (
  SELECT
    _TABLE_SUFFIX AS source_table_suffix,
    event_date,
    SAFE.PARSE_DATE('%Y%m%d', event_date) AS event_date_parsed,
    event_timestamp,
    TIMESTAMP_MICROS(event_timestamp) AS event_ts_utc,
    event_name,
    user_pseudo_id,
    stream_id,
    platform,
    device.category AS raw_device_category,
    geo.country AS raw_geo_country,
    ecommerce,
    items,
    -- Extract ga_session_id
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid_key_count,
    (SELECT COUNTIF(p.value.int_value IS NOT NULL) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid_int_count,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS ga_session_id,
    -- Extract ga_session_number
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_number') AS snum_key_count,
    (SELECT COUNTIF(p.value.int_value IS NOT NULL) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_number') AS snum_int_count,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_number') AS ga_session_number,
    -- Extract transaction_id parameter slots
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_key_count,
    (SELECT COUNTIF(
        (CASE WHEN p.value.string_value IS NOT NULL THEN 1 ELSE 0 END) +
        (CASE WHEN p.value.int_value IS NOT NULL THEN 1 ELSE 0 END) +
        (CASE WHEN p.value.float_value IS NOT NULL THEN 1 ELSE 0 END) +
        (CASE WHEN p.value.double_value IS NOT NULL THEN 1 ELSE 0 END) > 1
      ) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_multityped_count,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_str,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_int,
    (SELECT MAX(p.value.float_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_flt,
    (SELECT MAX(p.value.double_value) FROM UNNEST(event_params) p WHERE p.key = 'transaction_id') AS tx_param_dbl,
    -- Extract currency parameter
    (SELECT COUNT(*) FROM UNNEST(event_params) p WHERE p.key = 'currency') AS currency_key_count,
    (SELECT MAX(p.value.string_value) FROM UNNEST(event_params) p WHERE p.key = 'currency') AS raw_currency,
    -- Compact deterministic row serialization for purchase/audit lineage
    IF(
      event_name = 'purchase',
      TO_JSON_STRING(STRUCT(
        _TABLE_SUFFIX, event_date, event_timestamp, event_name, user_pseudo_id, stream_id, platform,
        device.category AS device_category, geo.country AS geo_country, ecommerce, items, event_params
      )),
      NULL
    ) AS purchase_full_serialization
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)
SELECT
  *,
  -- Session eligibility
  (
    user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid_key_count = 1
    AND sid_int_count = 1
    AND ga_session_id > 0
  ) AS is_session_eligible,
  IF(
    user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid_key_count = 1
    AND sid_int_count = 1
    AND ga_session_id > 0,
    CONCAT(user_pseudo_id, '|', CAST(ga_session_id AS STRING)),
    NULL
  ) AS session_key,
  -- Canonical transaction_id derived ONCE per governance (STRING else INT64 CAST AS STRING)
  CASE
    WHEN tx_param_key_count = 0 THEN NULL
    WHEN tx_param_key_count > 1 OR tx_param_multityped_count > 0 THEN NULL
    WHEN tx_param_str IS NOT NULL AND LOWER(TRIM(tx_param_str)) NOT IN ('', '(not set)', '<other>', '(data deleted)') THEN TRIM(tx_param_str)
    WHEN tx_param_int IS NOT NULL THEN CAST(tx_param_int AS STRING)
    ELSE NULL
  END AS canonical_transaction_id,
  CASE
    WHEN tx_param_key_count = 0 THEN 'NONE'
    WHEN tx_param_key_count > 1 OR tx_param_multityped_count > 0 THEN 'CONFLICT'
    WHEN tx_param_str IS NOT NULL AND LOWER(TRIM(tx_param_str)) NOT IN ('', '(not set)', '<other>', '(data deleted)') THEN 'STRING'
    WHEN tx_param_int IS NOT NULL THEN 'INT64'
    WHEN tx_param_flt IS NOT NULL OR tx_param_dbl IS NOT NULL THEN 'UNSUPPORTED_FLOAT_DOUBLE'
    ELSE 'PLACEHOLDER_OR_NULL'
  END AS canonical_tx_id_source,
  IF(purchase_full_serialization IS NOT NULL, TO_HEX(SHA256(purchase_full_serialization)), NULL) AS purchase_record_sha256
FROM extracted;
