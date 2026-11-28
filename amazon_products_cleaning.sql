-- ============================================================================
-- AMAZON PRODUCTS 2023 — PERSIAPAN DATA DI BIGQUERY
-- ============================================================================
-- Tujuan : mengubah data mentah hasil scraping menjadi tabel bersih
--          `amazon_products_clean`, yang kemudian dianalisis di notebook Python.
-- Alur   : 1) Profiling  ->  2) Pembersihan  ->  3) Validasi
--
-- Catatan: penghapusan produk kembar (berdasarkan kode ASIN) dan penyaringan
-- harga tidak wajar dilakukan di notebook Python (Bagian 2),
-- sehingga tabel ini masih memuat seluruh baris asli.
-- ============================================================================


-- ============================================================================
-- 1. PROFILING — seberapa rapi data mentahnya?
-- ============================================================================

-- 1.1 Jumlah baris dan data kosong per kolom
SELECT
  COUNT(*)                          AS total_baris,
  COUNTIF(ratings IS NULL)          AS rating_kosong,
  COUNTIF(no_of_ratings IS NULL)    AS jumlah_review_kosong,
  COUNTIF(discount_price IS NULL)   AS harga_diskon_kosong,
  COUNTIF(actual_price IS NULL)     AS harga_asli_kosong
FROM `product_analiysis.amazon_product`;

-- 1.2 Jumlah produk kembar (satu produk = satu kode ASIN di dalam link)
WITH kode AS (
  SELECT REGEXP_EXTRACT(link, r'/dp/([A-Z0-9]{10})') AS asin
  FROM `product_analiysis.amazon_product`
)
SELECT
  COUNT(*)                        AS total_baris,
  COUNT(DISTINCT asin)            AS produk_unik,
  COUNT(*) - COUNT(DISTINCT asin) AS baris_kembar
FROM kode;

-- 1.3 Jumlah produk per kategori (cek penulisan kategori yang tidak konsisten)
SELECT main_category, COUNT(*) AS jumlah_produk
FROM `product_analiysis.amazon_product`
GROUP BY main_category
ORDER BY jumlah_produk DESC;


-- ============================================================================
-- 2. PEMBERSIHAN — membuat tabel amazon_products_clean
-- ============================================================================
-- Yang dilakukan:
--   * mengubah teks menjadi angka (hapus simbol/koma, nilai tak valid -> NULL)
--   * merapikan penulisan kategori (huruf kecil, tanpa spasi berlebih)
--   * menghitung selisih dan persentase diskon
--   * menandai harga tidak wajar (harga asli = 0)
-- Data kosong TIDAK dibuang: produk tanpa rating berarti belum pernah diulas.

CREATE OR REPLACE TABLE `product_analiysis.amazon_products_clean` AS

WITH angka AS (
  SELECT
    int64_field_0                              AS source_id,
    TRIM(name)                                 AS name,
    LOWER(TRIM(main_category))                 AS main_category,
    LOWER(TRIM(sub_category))                  AS sub_category,
    TRIM(link)                                 AS link,

    SAFE_CAST(REGEXP_REPLACE(CAST(ratings AS STRING), r'[^0-9.]', '') AS FLOAT64)
                                               AS rating_mentah,
    SAFE_CAST(REGEXP_REPLACE(CAST(no_of_ratings AS STRING), r'[^0-9]', '') AS INT64)
                                               AS review_count,
    SAFE_CAST(REGEXP_REPLACE(CAST(discount_price AS STRING), r'[^0-9.]', '') AS FLOAT64)
                                               AS discount_price,
    SAFE_CAST(REGEXP_REPLACE(CAST(actual_price AS STRING), r'[^0-9.]', '') AS FLOAT64)
                                               AS actual_price
  FROM `product_analiysis.amazon_product`
)

SELECT
  source_id,
  name,
  main_category,
  sub_category,
  link,

  -- Rating hanya valid pada rentang 1-5
  IF(rating_mentah BETWEEN 1 AND 5, rating_mentah, NULL)   AS rating,
  review_count,
  discount_price,
  actual_price,

  -- Selisih harga dan persentase diskon (hanya jika kedua harga tersedia)
  IF(discount_price IS NOT NULL AND actual_price IS NOT NULL,
     actual_price - discount_price, NULL)                  AS discount_amount,
  IF(discount_price IS NOT NULL AND actual_price > 0,
     ROUND(SAFE_DIVIDE(actual_price - discount_price, actual_price) * 100, 2), NULL)
                                                           AS discount_pct,

  -- Penanda harga tidak wajar (1 = harga asli 0)
  IF(actual_price = 0, 1, 0)                               AS price_anomaly
FROM angka;


-- ============================================================================
-- 3. VALIDASI — pastikan hasilnya masuk akal
-- ============================================================================

-- 3.1 Jumlah baris harus sama dengan data mentah (tidak ada yang hilang)
SELECT
  (SELECT COUNT(*) FROM `product_analiysis.amazon_product`)        AS baris_mentah,
  (SELECT COUNT(*) FROM `product_analiysis.amazon_products_clean`) AS baris_bersih;

-- 3.2 Ringkasan kualitas tabel bersih
SELECT
  COUNTIF(rating IS NULL)            AS tanpa_rating,
  COUNTIF(price_anomaly = 1)         AS harga_tidak_wajar,
  COUNTIF(discount_pct < 0)          AS diskon_negatif,
  COUNTIF(discount_pct > 100)        AS diskon_di_atas_100,
  ROUND(AVG(discount_pct), 1)        AS rata2_diskon_pct
FROM `product_analiysis.amazon_products_clean`;
