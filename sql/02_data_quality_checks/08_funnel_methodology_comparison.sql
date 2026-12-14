-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Task 2: Funnel Methodology Comparison (Co-occurrence vs First-Occurrence vs Valid Subsequence)
-- Read-only; no cleaning or deduplication.

WITH all_session_events AS (
  SELECT
    user_pseudo_id,
    event_timestamp AS ts,
    event_name,
    (SELECT MAX(p.value.int_value) FROM UNNEST(event_params) p WHERE p.key = 'ga_session_id') AS sid
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),
session_agg AS (
  SELECT
    user_pseudo_id,
    sid,
    MIN(IF(event_name = 'view_item', ts, NULL)) AS min_view_ts,
    MIN(IF(event_name = 'add_to_cart', ts, NULL)) AS min_cart_ts,
    MIN(IF(event_name = 'begin_checkout', ts, NULL)) AS min_checkout_ts,
    MIN(IF(event_name = 'purchase', ts, NULL)) AS min_purchase_ts,
    ARRAY_AGG(IF(event_name = 'add_to_cart', ts, NULL) IGNORE NULLS ORDER BY ts) AS cart_arr,
    ARRAY_AGG(IF(event_name = 'begin_checkout', ts, NULL) IGNORE NULLS ORDER BY ts) AS checkout_arr,
    ARRAY_AGG(IF(event_name = 'purchase', ts, NULL) IGNORE NULLS ORDER BY ts) AS purchase_arr
  FROM all_session_events
  WHERE user_pseudo_id IS NOT NULL
    AND LOWER(TRIM(user_pseudo_id)) NOT IN ('', '(not set)', '<other>', '(data deleted)')
    AND sid > 0
  GROUP BY user_pseudo_id, sid
),
seq1 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t > min_view_ts) AS s_cart,
    (SELECT MIN(t) FROM UNNEST(cart_arr) t WHERE t >= min_view_ts) AS ns_cart
  FROM session_agg
),
seq2 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t > s_cart) AS s_checkout,
    (SELECT MIN(t) FROM UNNEST(checkout_arr) t WHERE t >= ns_cart) AS ns_checkout
  FROM seq1
),
seq3 AS (
  SELECT
    *,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t > s_checkout) AS s_purchase,
    (SELECT MIN(t) FROM UNNEST(purchase_arr) t WHERE t >= ns_checkout) AS ns_purchase
  FROM seq2
)
SELECT
  COUNT(*) AS candidate_sessions,
  -- 1. Event co-occurrence (all steps present in session, any order)
  COUNTIF(min_view_ts IS NOT NULL) AS coocc_step1_view,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL) AS coocc_step2_cart,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL) AS coocc_step3_checkout,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_purchase_ts IS NOT NULL) AS coocc_step4_purchase,
  -- 2a. First-occurrence timestamp comparison (strict <)
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_view_ts < min_cart_ts) AS first_strict_step2_cart,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_view_ts < min_cart_ts AND min_cart_ts < min_checkout_ts) AS first_strict_step3_checkout,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_purchase_ts IS NOT NULL AND min_view_ts < min_cart_ts AND min_cart_ts < min_checkout_ts AND min_checkout_ts < min_purchase_ts) AS first_strict_step4_purchase,
  -- 2b. First-occurrence timestamp comparison (non-strict <=)
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_view_ts <= min_cart_ts) AS first_nonstrict_step2_cart,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_view_ts <= min_cart_ts AND min_cart_ts <= min_checkout_ts) AS first_nonstrict_step3_checkout,
  COUNTIF(min_view_ts IS NOT NULL AND min_cart_ts IS NOT NULL AND min_checkout_ts IS NOT NULL AND min_purchase_ts IS NOT NULL AND min_view_ts <= min_cart_ts AND min_cart_ts <= min_checkout_ts AND min_checkout_ts <= min_purchase_ts) AS first_nonstrict_step4_purchase,
  -- 3a. Valid sequential subsequence detection (strict <)
  COUNTIF(s_cart IS NOT NULL) AS subseq_strict_step2_cart,
  COUNTIF(s_checkout IS NOT NULL) AS subseq_strict_step3_checkout,
  COUNTIF(s_purchase IS NOT NULL) AS subseq_strict_step4_purchase,
  -- 3b. Valid sequential subsequence detection (non-strict <=)
  COUNTIF(ns_cart IS NOT NULL) AS subseq_nonstrict_step2_cart,
  COUNTIF(ns_checkout IS NOT NULL) AS subseq_nonstrict_step3_checkout,
  COUNTIF(ns_purchase IS NOT NULL) AS subseq_nonstrict_step4_purchase,
  -- Specific recovery count: qualifies for valid subsequence (strict) but fails first-occurrence (strict)
  COUNTIF(s_purchase IS NOT NULL AND NOT (min_view_ts < min_cart_ts AND min_cart_ts < min_checkout_ts AND min_checkout_ts < min_purchase_ts)) AS recovered_by_subseq_strict_vs_first,
  COUNTIF(ns_purchase IS NOT NULL AND NOT (min_view_ts <= min_cart_ts AND min_cart_ts <= min_checkout_ts AND min_checkout_ts <= min_purchase_ts)) AS recovered_by_subseq_nonstrict_vs_first
FROM seq3;
