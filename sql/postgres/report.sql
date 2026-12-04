-- PostgreSQL checks: did the import arrive complete and unchanged?
-- Run after 01_create_tables.sql, 02_load_foods.sql and 03_seed.sql:
--   & "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -d food_ai -f sql/postgres/report.sql

\encoding UTF8

\echo
\echo ===== Database encoding (expect UTF8) =====
SHOW server_encoding;

\echo ===== Rows loaded (expect 183561 rows and 183561 barcodes) =====
SELECT count(*)                AS rows,
       count(DISTINCT barcode) AS distinct_barcodes,
       min(food_id)            AS first_id,
       max(food_id)            AS last_id
FROM foods;

\echo ===== Values present in each column (compare with DuckDB report, Step 6) =====
SELECT count(brands)           AS brands,
       count(nutriscore_grade) AS grade,
       count(kcal_100g)        AS kcal,
       count(fat_100g)         AS fat,
       count(sat_fat_100g)     AS sat_fat,
       count(carbs_100g)       AS carbs,
       count(sugars_100g)      AS sugars,
       count(fibre_100g)       AS fibre,
       count(protein_100g)     AS protein,
       count(salt_100g)        AS salt,
       count(fruit_veg_pct)    AS fruit_veg
FROM foods;

\echo ===== Modelling set, foods_labelled view (expect 54785: a 9635, b 7555, c 13694, d 11909, e 11992) =====
SELECT nutriscore_grade AS grade, count(*) AS rows
FROM foods_labelled
GROUP BY ROLLUP (nutriscore_grade)
ORDER BY nutriscore_grade NULLS LAST;

\echo ===== Barcodes with a leading zero (expect more than 0: the zeros survived) =====
SELECT count(*) AS leading_zero_barcodes
FROM foods
WHERE barcode LIKE '0%';

\echo ===== Accented names (junk_pair should be tiny next to accents; close to equal means the import garbled them) =====
SELECT count(*) FILTER (WHERE octet_length(name) > char_length(name)) AS accents,
       count(*) FILTER (WHERE name LIKE '%' || chr(195) || '%')       AS junk_pair
FROM foods;

\echo ===== Sample food log (expect 5 rows, every food named, kcal filled in) =====
SELECT u.name                                AS person,
       l.eaten_at::date                      AS day,
       l.meal_slot,
       f.name                                AS food,
       l.grams,
       round(l.grams * f.kcal_100g / 100)    AS kcal
FROM food_log l
JOIN users u ON u.user_id = l.user_id
JOIN foods f ON f.food_id = l.food_id
ORDER BY person, l.eaten_at;