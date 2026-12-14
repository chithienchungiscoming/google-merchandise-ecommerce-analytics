-- GoogleSQL | US | Phase 3.2 Step 8: Supporting Data Quality Outputs (Event Date, Device, Visitor Type)
-- Run ID: p3_r20261208_01 | Governance: v1.0
-- Preserves Event Date separately from Session Date and Order Date.

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.dq_daily_purchase_coverage` AS
WITH purchase_events AS (
  SELECT
    e.event_date_parsed AS event_date,
    e.event_date AS event_date_str,
    COALESCE(sb.device_key, 'Unknown') AS device_key,
    COALESCE(sb.visitor_type_key, 'Unknown') AS visitor_type_key,
    e.canonical_transaction_id IS NOT NULL AS is_identified_event,
    e.canonical_tx_id_source,
    e.ecommerce.purchase_revenue_in_usd AS raw_purchase_revenue_usd
  FROM `e-commerce-analytics-516910.p3_r20261208_01.stg_events_typed` e
  LEFT JOIN `e-commerce-analytics-516910.p3_r20261208_01.session_base` sb
    USING (session_key)
  WHERE e.event_name = 'purchase'
)
SELECT
  event_date,
  event_date_str,
  device_key,
  visitor_type_key,
  COUNT(*) AS raw_purchase_events,
  COUNTIF(is_identified_event) AS identified_purchase_events,
  COUNTIF(NOT is_identified_event) AS unidentified_purchase_events,
  COUNTIF(canonical_tx_id_source = 'STRING') AS string_id_purchase_events,
  COUNTIF(canonical_tx_id_source = 'INT64') AS int64_id_purchase_events,
  ROUND(SUM(raw_purchase_revenue_usd), 2) AS raw_event_revenue_usd,
  ROUND(SUM(IF(is_identified_event, raw_purchase_revenue_usd, 0.0)), 2) AS identified_event_revenue_usd,
  ROUND(SUM(IF(NOT is_identified_event, raw_purchase_revenue_usd, 0.0)), 2) AS unidentified_event_revenue_usd,
  'Event Date (separate from Session Date and Order Date)' AS date_role,
  'v1.0' AS governance_version,
  'p3_r20261208_01' AS run_id
FROM purchase_events
GROUP BY event_date, event_date_str, device_key, visitor_type_key;
