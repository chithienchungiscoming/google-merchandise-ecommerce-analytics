-- GoogleSQL; US. Chạy từng SELECT riêng. Chưa thực thi trong phiên bàn giao.
-- 01 Inventory: toàn bộ bảng trong dataset.
SELECT table_name, table_type, creation_time
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.INFORMATION_SCHEMA.TABLES`
ORDER BY table_name;

-- 02 Top-level schema.
SELECT ordinal_position, column_name, data_type, is_nullable
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'events_20210131'
ORDER BY ordinal_position;

-- 03 Nested schema; kết hợp với query 02.
SELECT column_name, field_path, data_type, description
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.INFORMATION_SCHEMA.COLUMN_FIELD_PATHS`
WHERE table_name = 'events_20210131'
ORDER BY column_name, field_path;

-- 04 Sample không ngẫu nhiên, không dùng để ước lượng tỷ lệ.
SELECT *
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_20210131`
LIMIT 20;

-- 05 Missing days: kết quả rỗng nghĩa là không thiếu bảng ngày trong kỳ.
WITH expected AS (
  SELECT CONCAT('events_', FORMAT_DATE('%Y%m%d', d)) AS table_name
  FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2020-11-01', DATE '2021-01-31')) AS d
)
SELECT e.table_name AS missing_table
FROM expected e
LEFT JOIN `bigquery-public-data.ga4_obfuscated_sample_ecommerce.INFORMATION_SCHEMA.TABLES` t
  USING (table_name)
WHERE t.table_name IS NULL
ORDER BY missing_table;

-- 06 Schema consistency: kiểu STRUCT/ARRAY chứa cả nested type signatures.
-- Giữ ordinal_position để phát hiện cả khác thứ tự cột; không so sánh descriptions.
WITH signatures AS (
  SELECT table_name,
    STRING_AGG(CONCAT(CAST(ordinal_position AS STRING), ':', column_name,
      ':', data_type, ':', is_nullable), '\n' ORDER BY ordinal_position) AS schema_signature
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.INFORMATION_SCHEMA.COLUMNS`
  WHERE REGEXP_CONTAINS(table_name, r'^events_[0-9]{8}$')
    AND table_name BETWEEN 'events_20201101' AND 'events_20210131'
  GROUP BY table_name
)
SELECT schema_signature, COUNT(*) AS table_count,
  MIN(table_name) AS first_table, MAX(table_name) AS last_table,
  ARRAY_AGG(table_name ORDER BY table_name) AS tables
FROM signatures
GROUP BY schema_signature
ORDER BY first_table;

