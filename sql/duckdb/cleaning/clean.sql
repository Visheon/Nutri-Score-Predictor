-- Open Food Facts cleaning pipeline (UK products).
-- Run from the project folder:  .read sql/duckdb/clean.sql
-- Each step builds a new table from the one before, so the raw data is never changed.
-- Run sql/duckdb/report.sql afterwards to see what each step did.


-- 1. Extract: read the raw export and keep only UK products (all columns as text).

CREATE OR REPLACE VIEW off_all AS
SELECT * FROM read_csv('data/en.openfoodfacts.org.products.csv.gz',
                       delim = '\t', all_varchar = true);

CREATE OR REPLACE TABLE uk_raw AS
SELECT
    code                              AS barcode,
    product_name,
    brands,
    nutriscore_grade,
    "energy-kcal_100g"                AS kcal_100g,
    fat_100g,
    "saturated-fat_100g"              AS sat_fat_100g,
    carbohydrates_100g                AS carbs_100g,
    sugars_100g,
    fiber_100g                        AS fibre_100g,
    proteins_100g                     AS protein_100g,
    salt_100g,
    "fruits-vegetables-legumes_100g"  AS fruit_veg_pct
FROM off_all
WHERE countries_tags LIKE '%en:united-kingdom%';


-- 2. Types: convert nutrient text to numbers. Values that can't convert become NULL.

CREATE OR REPLACE TABLE uk_typed AS
SELECT
    barcode,
    product_name,
    brands,
    nutriscore_grade,
    TRY_CAST(kcal_100g     AS DECIMAL(6,2)) AS kcal_100g,
    TRY_CAST(fat_100g      AS DECIMAL(6,2)) AS fat_100g,
    TRY_CAST(sat_fat_100g  AS DECIMAL(6,2)) AS sat_fat_100g,
    TRY_CAST(carbs_100g    AS DECIMAL(6,2)) AS carbs_100g,
    TRY_CAST(sugars_100g   AS DECIMAL(6,2)) AS sugars_100g,
    TRY_CAST(fibre_100g    AS DECIMAL(6,2)) AS fibre_100g,
    TRY_CAST(protein_100g  AS DECIMAL(6,2)) AS protein_100g,
    TRY_CAST(salt_100g     AS DECIMAL(6,3)) AS salt_100g,
    TRY_CAST(fruit_veg_pct AS DECIMAL(6,2)) AS fruit_veg_pct
FROM uk_raw;


-- 3. Ranges: impossible values become NULL. Fruit/veg above 100% is capped at 100.

CREATE OR REPLACE TABLE uk_ranged AS
SELECT
    barcode,
    product_name,
    brands,
    nutriscore_grade,
    CASE WHEN kcal_100g     BETWEEN 0 AND 900 THEN kcal_100g     END AS kcal_100g,
    CASE WHEN fat_100g      BETWEEN 0 AND 100 THEN fat_100g      END AS fat_100g,
    CASE WHEN sat_fat_100g  BETWEEN 0 AND 100 THEN sat_fat_100g  END AS sat_fat_100g,
    CASE WHEN carbs_100g    BETWEEN 0 AND 100 THEN carbs_100g    END AS carbs_100g,
    CASE WHEN sugars_100g   BETWEEN 0 AND 100 THEN sugars_100g   END AS sugars_100g,
    CASE WHEN fibre_100g    BETWEEN 0 AND 100 THEN fibre_100g    END AS fibre_100g,
    CASE WHEN protein_100g  BETWEEN 0 AND 100 THEN protein_100g  END AS protein_100g,
    CASE WHEN salt_100g     BETWEEN 0 AND 100 THEN salt_100g     END AS salt_100g,
    CASE WHEN fruit_veg_pct < 0   THEN NULL
         WHEN fruit_veg_pct > 100 THEN 100
         ELSE fruit_veg_pct END                                     AS fruit_veg_pct
FROM uk_typed;


-- 4. Rows: drop products with no barcode or name, or with contradictory labels.
--    Tidy the text columns. Ungraded products are kept with a NULL grade.

CREATE OR REPLACE TABLE uk_rows AS
SELECT
    trim(barcode)                                   AS barcode,
    trim(product_name)                              AS name,
    nullif(trim(brands), '')                        AS brands,
    CASE WHEN lower(trim(nutriscore_grade)) IN ('a', 'b', 'c', 'd', 'e')
         THEN lower(trim(nutriscore_grade)) END     AS nutriscore_grade,
    kcal_100g, fat_100g, sat_fat_100g, carbs_100g, sugars_100g,
    fibre_100g, protein_100g, salt_100g, fruit_veg_pct
FROM uk_ranged
WHERE nullif(trim(barcode), '')      IS NOT NULL
  AND nullif(trim(product_name), '') IS NOT NULL
  AND coalesce(sat_fat_100g <= fat_100g, true)
  AND coalesce(sugars_100g <= carbs_100g, true)
  -- The separate parts of 100 g cannot add up to much more than 100 g
  -- (5 g allowed for rounding on labels; missing values count as 0).
  AND coalesce(fat_100g, 0) + coalesce(carbs_100g, 0) + coalesce(protein_100g, 0)
      + coalesce(fibre_100g, 0) + coalesce(salt_100g, 0) <= 105;


-- 5. Duplicates: one row per barcode, keeping the most complete copy.

CREATE OR REPLACE TABLE foods_clean AS
SELECT *
FROM uk_rows
QUALIFY row_number() OVER (
    PARTITION BY barcode
    ORDER BY
        (nutriscore_grade IS NOT NULL)::INT + (brands IS NOT NULL)::INT
      + (kcal_100g IS NOT NULL)::INT + (fat_100g IS NOT NULL)::INT
      + (sat_fat_100g IS NOT NULL)::INT + (carbs_100g IS NOT NULL)::INT
      + (sugars_100g IS NOT NULL)::INT + (fibre_100g IS NOT NULL)::INT
      + (protein_100g IS NOT NULL)::INT + (salt_100g IS NOT NULL)::INT
      + (fruit_veg_pct IS NOT NULL)::INT DESC,
        name
) = 1;


-- 6. Modelling set and export.
--    The model needs a grade plus energy, saturated fat, sugars, salt and protein.
--    Fibre and fruit/veg may be missing.

CREATE OR REPLACE VIEW foods_labelled AS
SELECT *
FROM foods_clean
WHERE nutriscore_grade IS NOT NULL
  AND kcal_100g    IS NOT NULL
  AND sat_fat_100g IS NOT NULL
  AND sugars_100g  IS NOT NULL
  AND salt_100g    IS NOT NULL
  AND protein_100g IS NOT NULL;

COPY foods_clean TO 'data/foods_clean.csv' (HEADER);