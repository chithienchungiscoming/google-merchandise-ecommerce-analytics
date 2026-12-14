-- GoogleSQL | US | Phase 3.2 Step 4: Commercial Outcomes & Sequential Funnels (fact_sessions)
-- Run ID: p3_r20261208_01 | Governance: v1.0

CREATE OR REPLACE TABLE `e-commerce-analytics-516910.p3_r20261208_01.fact_sessions` AS
WITH orders_by_session AS (
  SELECT
    session_key,
    COUNT(*) AS identified_order_count,
    SUM(purchase_revenue_usd) AS identified_order_revenue_usd,
    ARRAY_AGG(rep_event_timestamp ORDER BY rep_event_timestamp) AS rep_order_ts_arr,
    ARRAY_AGG(order_key) AS session_order_keys
  FROM `e-commerce-analytics-516910.p3_r20261208_01.canonical_orders_internal`
  GROUP BY session_key
),
session_with_orders AS (
  SELECT
    s.*,
    COALESCE(o.identified_order_count, 0) AS identified_order_count,
    COALESCE(o.identified_order_count, 0) > 0 AS has_identified_order,
    COALESCE(o.identified_order_revenue_usd, 0.0) AS identified_order_revenue_usd,
    o.rep_order_ts_arr,
    -- Filter usable_id_purchase_arr to IDs belonging to canonical identified orders in this session
    ARRAY(
      SELECT u.ts
      FROM UNNEST(s.usable_id_purchase_arr) u
      WHERE u.order_key IN UNNEST(o.session_order_keys)
      ORDER BY u.ts
    ) AS id_obs_purchase_ts_arr
  FROM `e-commerce-analytics-516910.p3_r20261208_01.session_base` s
  LEFT JOIN orders_by_session o
    USING (session_key)
),
step2 AS (
  SELECT
    *,
    -- F3 Step 2: begin_checkout after view_item (non-strict >= primary, strict > sensitivity)
    (SELECT MIN(t) FROM UNNEST(begin_checkout_ts_arr) t WHERE t >= view_item_min_ts) AS f3_nonstrict_checkout_ts,
    (SELECT MIN(t) FROM UNNEST(begin_checkout_ts_arr) t WHERE t > view_item_min_ts) AS f3_strict_checkout_ts
  FROM session_with_orders
),
step3 AS (
  SELECT
    *,
    -- Terminal 1: F3-observed (all purchase timestamps)
    (SELECT MIN(t) FROM UNNEST(observed_purchase_ts_arr) t WHERE t >= f3_nonstrict_checkout_ts) AS f3_obs_nonstrict_purchase_ts,
    (SELECT MIN(t) FROM UNNEST(observed_purchase_ts_arr) t WHERE t > f3_strict_checkout_ts) AS f3_obs_strict_purchase_ts,
    -- Terminal 2: F3-identified-observed (all usable-ID purchase timestamps linked to canonical order in session)
    (SELECT MIN(t) FROM UNNEST(id_obs_purchase_ts_arr) t WHERE t >= f3_nonstrict_checkout_ts) AS f3_id_obs_nonstrict_purchase_ts,
    (SELECT MIN(t) FROM UNNEST(id_obs_purchase_ts_arr) t WHERE t > f3_strict_checkout_ts) AS f3_id_obs_strict_purchase_ts,
    -- Terminal 3: F3-identified-representative (only representative canonical-order timestamps)
    (SELECT MIN(t) FROM UNNEST(rep_order_ts_arr) t WHERE t >= f3_nonstrict_checkout_ts) AS f3_id_rep_nonstrict_purchase_ts,
    (SELECT MIN(t) FROM UNNEST(rep_order_ts_arr) t WHERE t > f3_strict_checkout_ts) AS f3_id_rep_strict_purchase_ts
  FROM step2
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
  has_session_start,
  has_single_session_start,
  has_multi_session_start,
  is_cross_day,
  touches_start_boundary,
  touches_end_boundary,
  device_key,
  visitor_type_key,
  session_number,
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
  has_identified_order,
  identified_order_count,
  identified_order_revenue_usd,
  -- F3 step flags & matched timestamps
  (view_item_min_ts IS NOT NULL) AS f3_step1_view,
  view_item_min_ts,
  (f3_nonstrict_checkout_ts IS NOT NULL) AS f3_nonstrict_step2_checkout,
  f3_nonstrict_checkout_ts,
  (f3_strict_checkout_ts IS NOT NULL) AS f3_strict_step2_checkout,
  f3_strict_checkout_ts,
  (f3_obs_nonstrict_purchase_ts IS NOT NULL) AS f3_obs_nonstrict_complete,
  f3_obs_nonstrict_purchase_ts,
  (f3_obs_strict_purchase_ts IS NOT NULL) AS f3_obs_strict_complete,
  f3_obs_strict_purchase_ts,
  (f3_id_obs_nonstrict_purchase_ts IS NOT NULL) AS f3_id_obs_nonstrict_complete,
  f3_id_obs_nonstrict_purchase_ts,
  (f3_id_obs_strict_purchase_ts IS NOT NULL) AS f3_id_obs_strict_complete,
  f3_id_obs_strict_purchase_ts,
  (f3_id_rep_nonstrict_purchase_ts IS NOT NULL) AS f3_id_rep_nonstrict_complete,
  f3_id_rep_nonstrict_purchase_ts,
  (f3_id_rep_strict_purchase_ts IS NOT NULL) AS f3_id_rep_strict_complete,
  f3_id_rep_strict_purchase_ts,
  'v1.0' AS governance_version,
  'p3_r20261208_01' AS run_id
FROM step3;
