-- GoogleSQL; US; chỉ một ngày ở lần chạy đầu. Chưa thực thi.
-- Sau schema validation, mở rộng nguồn thành events_* với _TABLE_SUFFIX
-- BETWEEN '20201101' AND '20210131' và kiểm tra estimated bytes.
-- Mỗi event đóng góp tối đa một row cho mỗi key, kể cả khi key bị lặp.
WITH per_event AS (
  SELECT event_name,
    ARRAY(
      SELECT AS STRUCT p.key, COUNT(*) AS occurrences,
        COUNTIF(p.value.string_value IS NOT NULL) AS string_slots,
        COUNTIF(p.value.int_value IS NOT NULL) AS int_slots,
        COUNTIF(p.value.float_value IS NOT NULL) AS float_slots,
        COUNTIF(p.value.double_value IS NOT NULL) AS double_slots,
        COUNTIF(p.value.string_value IS NULL AND p.value.int_value IS NULL
          AND p.value.float_value IS NULL AND p.value.double_value IS NULL) AS empty_slots
      FROM UNNEST(event_params) p
      GROUP BY p.key
    ) AS keys
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_20210131`
), totals AS (
  SELECT event_name, COUNT(*) AS event_count
  FROM per_event GROUP BY event_name
)
SELECT e.event_name, k.key, t.event_count,
  COUNT(*) AS events_with_key,
  SAFE_DIVIDE(COUNT(*), t.event_count) AS event_coverage,
  SUM(k.occurrences) AS parameter_occurrences,
  COUNTIF(k.occurrences > 1) AS events_with_duplicate_key,
  SUM(k.string_slots) AS string_slots,
  SUM(k.int_slots) AS int_slots,
  SUM(k.float_slots) AS float_slots,
  SUM(k.double_slots) AS double_slots,
  SUM(k.empty_slots) AS empty_slots
FROM per_event e
CROSS JOIN UNNEST(e.keys) k
JOIN totals t USING (event_name)
GROUP BY e.event_name, k.key, t.event_count
ORDER BY e.event_name, events_with_key DESC, k.key;

