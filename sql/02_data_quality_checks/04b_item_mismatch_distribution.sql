-- GoogleSQL | US | 2020-11-01 through 2021-01-31
-- Workstream 2c: Absolute and Relative Distribution of Event vs Item Revenue Mismatches
-- Read-only; no cleaning or deduplication.

WITH purchases AS (
  SELECT
    _TABLE_SUFFIX AS table_day,
    ecommerce.purchase_revenue_in_usd AS usd_rev,
    ecommerce.tax_value_in_usd AS tax_usd,
    (SELECT SUM(i.item_revenue_in_usd) FROM UNNEST(items) i) AS item_rev_sum,
    (SELECT COUNT(*) FROM UNNEST(items) i) AS item_row_count,
    (SELECT COUNTIF(i.item_revenue_in_usd IS NULL) FROM UNNEST(items) i) AS item_null_rev_count
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
comparable AS (
  SELECT
    *,
    usd_rev - item_rev_sum AS diff_usd,
    ABS(usd_rev - item_rev_sum) AS abs_diff_usd,
    SAFE_DIVIDE(ABS(usd_rev - item_rev_sum), usd_rev) AS rel_diff
  FROM purchases
  WHERE item_row_count > 0
    AND item_null_rev_count = 0
    AND usd_rev IS NOT NULL
)
SELECT
  COUNT(*) AS comparable_events,
  COUNTIF(abs_diff_usd <= 0.01) AS exact_within_1_cent,
  COUNTIF(abs_diff_usd > 0.01) AS mismatch_events,
  COUNTIF(abs_diff_usd > 0.01 AND abs_diff_usd <= 1.0) AS mismatch_le_1_usd,
  COUNTIF(abs_diff_usd > 1.0 AND abs_diff_usd <= 5.0) AS mismatch_1_to_5_usd,
  COUNTIF(abs_diff_usd > 5.0) AS mismatch_gt_5_usd,
  ROUND(MIN(diff_usd), 2) AS min_signed_diff_usd,
  ROUND(MAX(diff_usd), 2) AS max_signed_diff_usd,
  ROUND(SUM(diff_usd), 2) AS net_diff_usd,
  ROUND(SUM(abs_diff_usd), 2) AS sum_abs_diff_usd,
  ROUND(AVG(IF(abs_diff_usd > 0.01, abs_diff_usd, NULL)), 2) AS avg_abs_diff_on_mismatches_usd,
  ROUND(MAX(IF(abs_diff_usd > 0.01, rel_diff, NULL)) * 100, 2) AS max_rel_diff_pct,
  ROUND(AVG(IF(abs_diff_usd > 0.01, rel_diff, NULL)) * 100, 2) AS avg_rel_diff_on_mismatches_pct
FROM comparable;
