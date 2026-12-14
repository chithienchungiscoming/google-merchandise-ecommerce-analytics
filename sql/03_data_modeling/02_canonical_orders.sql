-- GoogleSQL | US | Phase 3.2 Step 2: Canonical Orders & Purchase Exception Layer
-- Run ID: p3_r20261208_01 | Governance: v1.0

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.canonical_orders_internal` AS
WITH purchase_events AS (
  SELECT *
  FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed`
  WHERE event_name = 'purchase'
    AND canonical_transaction_id IS NOT NULL
),
group_stats AS (
  SELECT
    canonical_transaction_id,
    COUNT(*) AS source_event_count,
    COUNT(*) - 1 AS duplicate_count,
    MIN(event_timestamp) AS first_source_timestamp,
    MAX(event_timestamp) AS last_source_timestamp,
    MIN(event_ts_utc) AS first_source_ts_utc,
    MAX(event_ts_utc) AS last_source_ts_utc,
    COUNTIF(canonical_tx_id_source = 'STRING') AS string_id_event_count,
    COUNTIF(canonical_tx_id_source = 'INT64') AS int64_id_event_count,
    COUNT(DISTINCT user_pseudo_id) AS distinct_users,
    COUNT(DISTINCT session_key) AS distinct_sessions,
    COUNT(DISTINCT event_date) AS distinct_event_dates,
    COUNT(DISTINCT ecommerce.purchase_revenue_in_usd) AS distinct_usd_values,
    COUNTIF(ecommerce.purchase_revenue_in_usd IS NULL) AS null_usd_event_count,
    MIN(ecommerce.purchase_revenue_in_usd) AS min_usd_rev,
    MAX(ecommerce.purchase_revenue_in_usd) AS max_usd_rev
  FROM purchase_events
  GROUP BY canonical_transaction_id
),
ranked AS (
  SELECT
    p.*,
    g.source_event_count,
    g.duplicate_count,
    g.first_source_timestamp,
    g.last_source_timestamp,
    g.first_source_ts_utc,
    g.last_source_ts_utc,
    g.string_id_event_count,
    g.int64_id_event_count,
    g.distinct_users,
    g.distinct_sessions,
    g.distinct_event_dates,
    g.distinct_usd_values,
    g.null_usd_event_count,
    g.min_usd_rev,
    g.max_usd_rev,
    ROW_NUMBER() OVER (
      PARTITION BY p.canonical_transaction_id
      ORDER BY p.event_timestamp ASC, p.purchase_record_sha256 ASC, p.purchase_full_serialization ASC
    ) AS rn
  FROM purchase_events p
  JOIN group_stats g
    USING (canonical_transaction_id)
)
SELECT
  canonical_transaction_id AS order_key,
  canonical_transaction_id,
  canonical_tx_id_source AS representative_id_source,
  session_key,
  user_pseudo_id,
  ga_session_id,
  CAST(ga_session_id AS STRING) AS ga_session_id_text,
  is_session_eligible,
  source_table_suffix AS rep_source_table_suffix,
  event_date AS rep_event_date,
  event_date_parsed AS order_date,
  event_timestamp AS rep_event_timestamp,
  event_ts_utc AS rep_event_ts_utc,
  purchase_record_sha256 AS rep_record_sha256,
  source_event_count,
  duplicate_count,
  first_source_timestamp,
  last_source_timestamp,
  first_source_ts_utc,
  last_source_ts_utc,
  string_id_event_count,
  int64_id_event_count,
  distinct_users,
  distinct_sessions,
  distinct_event_dates,
  distinct_usd_values,
  null_usd_event_count,
  min_usd_rev,
  max_usd_rev,
  (distinct_users > 1 OR distinct_sessions > 1 OR distinct_event_dates > 1 OR distinct_usd_values > 1 OR null_usd_event_count > 0) AS has_identity_or_revenue_conflict,
  ecommerce.transaction_id AS rep_raw_ecom_transaction_id,
  ecommerce.purchase_revenue_in_usd AS purchase_revenue_usd,
  ecommerce.purchase_revenue AS raw_local_purchase_revenue,
  ecommerce.total_item_quantity AS raw_total_item_quantity,
  ecommerce.tax_value_in_usd AS raw_tax_value_usd,
  ecommerce.shipping_value_in_usd AS raw_shipping_value_usd,
  raw_currency,
  items
FROM ranked
WHERE rn = 1;

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dq_purchase_exceptions` AS
SELECT
  source_table_suffix,
  event_date,
  event_date_parsed AS event_date_iso,
  event_timestamp,
  event_ts_utc,
  user_pseudo_id,
  CAST(ga_session_id AS STRING) AS ga_session_id_text,
  session_key,
  is_session_eligible,
  raw_device_category,
  ga_session_number,
  canonical_tx_id_source,
  ecommerce.transaction_id AS raw_ecom_transaction_id,
  ecommerce.purchase_revenue_in_usd AS purchase_revenue_usd,
  ecommerce.purchase_revenue AS raw_local_purchase_revenue,
  ecommerce.total_item_quantity AS raw_total_item_quantity,
  raw_currency,
  ARRAY_LENGTH(items) AS item_array_length,
  purchase_record_sha256,
  CASE
    WHEN canonical_transaction_id IS NULL THEN CONCAT('MISSING_OR_INVALID_CANONICAL_TX_ID:', canonical_tx_id_source)
    WHEN NOT is_session_eligible THEN 'INELIGIBLE_SESSION'
    ELSE 'OTHER'
  END AS exception_reason
FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed`
WHERE event_name = 'purchase'
  AND (canonical_transaction_id IS NULL OR NOT is_session_eligible);
