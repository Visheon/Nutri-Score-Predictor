-- Cleaning report: shows what each step of clean.sql did.
-- Run after clean.sql:  .read sql/duckdb/report.sql


.print
.print ===== Rows at each stage =====
SELECT '1 uk_raw (UK products)'          AS stage, count(*) AS rows FROM uk_raw
UNION ALL
SELECT '2 uk_typed (numbers)',            count(*) FROM uk_typed
UNION ALL
SELECT '3 uk_ranged (impossible values)', count(*) FROM uk_ranged
UNION ALL
SELECT '4 uk_rows (bad rows removed)',    count(*) FROM uk_rows
UNION ALL
SELECT '5 foods_clean (duplicates removed)', count(*) FROM foods_clean
UNION ALL
SELECT '6 foods_labelled (modelling set)',  count(*) FROM foods_labelled
ORDER BY stage;


.print
.print ===== Step 2: values that failed to convert to numbers =====
SELECT
    count(kcal_100g)     - count(TRY_CAST(kcal_100g     AS DECIMAL(6,2))) AS kcal_lost,
    count(fat_100g)      - count(TRY_CAST(fat_100g      AS DECIMAL(6,2))) AS fat_lost,
    count(sat_fat_100g)  - count(TRY_CAST(sat_fat_100g  AS DECIMAL(6,2))) AS sat_fat_lost,
    count(carbs_100g)    - count(TRY_CAST(carbs_100g    AS DECIMAL(6,2))) AS carbs_lost,
    count(sugars_100g)   - count(TRY_CAST(sugars_100g   AS DECIMAL(6,2))) AS sugars_lost,
    count(fibre_100g)    - count(TRY_CAST(fibre_100g    AS DECIMAL(6,2))) AS fibre_lost,
    count(protein_100g)  - count(TRY_CAST(protein_100g  AS DECIMAL(6,2))) AS protein_lost,
    count(salt_100g)     - count(TRY_CAST(salt_100g     AS DECIMAL(6,3))) AS salt_lost,
    count(fruit_veg_pct) - count(TRY_CAST(fruit_veg_pct AS DECIMAL(6,2))) AS fruit_veg_lost
FROM uk_raw;


.print
.print ===== Step 3: impossible values set to NULL =====
SELECT
    count(*) FILTER (WHERE kcal_100g     NOT BETWEEN 0 AND 900) AS kcal_bad,
    count(*) FILTER (WHERE fat_100g      NOT BETWEEN 0 AND 100) AS fat_bad,
    count(*) FILTER (WHERE sat_fat_100g  NOT BETWEEN 0 AND 100) AS sat_fat_bad,
    count(*) FILTER (WHERE carbs_100g    NOT BETWEEN 0 AND 100) AS carbs_bad,
    count(*) FILTER (WHERE sugars_100g   NOT BETWEEN 0 AND 100) AS sugars_bad,
    count(*) FILTER (WHERE fibre_100g    NOT BETWEEN 0 AND 100) AS fibre_bad,
    count(*) FILTER (WHERE protein_100g  NOT BETWEEN 0 AND 100) AS protein_bad,
    count(*) FILTER (WHERE salt_100g     NOT BETWEEN 0 AND 100) AS salt_bad
FROM uk_typed;

.print
.print ===== Step 3: fruit/veg values capped at 100 or removed =====
SELECT
    count(*) FILTER (WHERE fruit_veg_pct > 100) AS capped_at_100,
    count(*) FILTER (WHERE fruit_veg_pct < 0)   AS negative_removed,
    max(fruit_veg_pct)                          AS biggest_before_cap
FROM uk_typed;


.print
.print ===== Step 4: rows caught by each rule (rules can overlap) =====
SELECT
    count(*) FILTER (WHERE nullif(trim(barcode), '') IS NULL)      AS no_barcode,
    count(*) FILTER (WHERE nullif(trim(product_name), '') IS NULL) AS no_name,
    count(*) FILTER (WHERE sat_fat_100g > fat_100g)                AS sat_fat_over_fat,
    count(*) FILTER (WHERE sugars_100g > carbs_100g)               AS sugars_over_carbs,
    count(*) FILTER (WHERE coalesce(fat_100g, 0) + coalesce(carbs_100g, 0)
                         + coalesce(protein_100g, 0) + coalesce(fibre_100g, 0)
                         + coalesce(salt_100g, 0) > 105)           AS parts_over_105g
FROM uk_ranged;


.print
.print ===== Step 5: duplicate barcodes =====
SELECT
    count(*)                   AS barcodes_with_duplicates,
    coalesce(sum(n) - count(*), 0) AS extra_rows
FROM (
    SELECT barcode, count(*) AS n
    FROM uk_rows
    GROUP BY barcode
    HAVING count(*) > 1
);

.print
.print ===== Step 5: proof every barcode is unique (the two numbers must match) =====
SELECT count(*) AS rows_kept, count(DISTINCT barcode) AS distinct_barcodes
FROM foods_clean;


.print
.print ===== Step 6: how complete each column is in foods_clean =====
SELECT
    count(*)               AS total,
    count(nutriscore_grade) AS has_grade,
    count(kcal_100g)       AS has_kcal,
    count(fat_100g)        AS has_fat,
    count(sat_fat_100g)    AS has_sat_fat,
    count(carbs_100g)      AS has_carbs,
    count(sugars_100g)     AS has_sugars,
    count(fibre_100g)      AS has_fibre,
    count(protein_100g)    AS has_protein,
    count(salt_100g)       AS has_salt,
    count(fruit_veg_pct)   AS has_fruit_veg
FROM foods_clean;

.print
.print ===== Step 6: grade spread in the modelling set =====
SELECT nutriscore_grade, count(*) AS n
FROM foods_labelled
GROUP BY nutriscore_grade
ORDER BY nutriscore_grade;

.print
.print ===== Step 6: optional inputs present in the modelling set =====
SELECT
    count(*)             AS labelled_rows,
    count(fibre_100g)    AS has_fibre,
    count(fruit_veg_pct) AS has_fruit_veg
FROM foods_labelled;