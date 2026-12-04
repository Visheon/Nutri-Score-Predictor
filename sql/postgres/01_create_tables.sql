-- Rebuild the schema so foods matches the cleaned Open Food Facts data.
-- Drop order matters: food_log points at users and foods, so it goes first.
\set ON_ERROR_STOP on
DROP VIEW IF EXISTS foods_labelled;

DROP TABLE IF EXISTS food_log;
DROP TABLE IF EXISTS users;
DROP TABLE IF EXISTS foods;

CREATE TABLE foods (
    food_id          integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    barcode          text NOT NULL UNIQUE,
    name             text NOT NULL,
    brands           text,
    nutriscore_grade text CHECK (nutriscore_grade IN ('a', 'b', 'c', 'd', 'e')),
    kcal_100g        numeric(6,2) CHECK (kcal_100g     BETWEEN 0 AND 900),
    fat_100g         numeric(6,2) CHECK (fat_100g      BETWEEN 0 AND 100),
    sat_fat_100g     numeric(6,2) CHECK (sat_fat_100g  BETWEEN 0 AND 100),
    carbs_100g       numeric(6,2) CHECK (carbs_100g    BETWEEN 0 AND 100),
    sugars_100g      numeric(6,2) CHECK (sugars_100g   BETWEEN 0 AND 100),
    fibre_100g       numeric(6,2) CHECK (fibre_100g    BETWEEN 0 AND 100),
    protein_100g     numeric(6,2) CHECK (protein_100g  BETWEEN 0 AND 100),
    salt_100g        numeric(6,3) CHECK (salt_100g     BETWEEN 0 AND 100),
    fruit_veg_pct    numeric(6,2) CHECK (fruit_veg_pct BETWEEN 0 AND 100),
    CONSTRAINT sat_fat_within_fat CHECK (sat_fat_100g <= fat_100g),
    CONSTRAINT sugars_within_carbs CHECK (sugars_100g <= carbs_100g),
    CONSTRAINT parts_within_105g CHECK (
        coalesce(fat_100g, 0) + coalesce(carbs_100g, 0) + coalesce(protein_100g, 0)
        + coalesce(fibre_100g, 0) + coalesce(salt_100g, 0) <= 105)
);

CREATE TABLE users (
    user_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       text NOT NULL,
    email      text NOT NULL UNIQUE,
    height_cm  integer CHECK (height_cm > 0),
    weight_kg  numeric(5,2) CHECK (weight_kg > 0),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE food_log (
    log_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id   integer NOT NULL REFERENCES users(user_id),
    food_id   integer NOT NULL REFERENCES foods(food_id),
    eaten_at  timestamptz NOT NULL DEFAULT now(),
    grams     numeric(6,1) NOT NULL CHECK (grams > 0),
    meal_slot text NOT NULL CHECK (meal_slot IN ('breakfast', 'snacks', 'dinner'))
);

-- Modelling set: products with a grade plus the five nutrients the model must have.
-- Same rule as DuckDB's foods_labelled. Fibre and fruit/veg may be missing.
CREATE VIEW foods_labelled AS
SELECT *
FROM foods
WHERE nutriscore_grade IS NOT NULL
  AND kcal_100g    IS NOT NULL
  AND sat_fat_100g IS NOT NULL
  AND sugars_100g  IS NOT NULL
  AND salt_100g    IS NOT NULL
  AND protein_100g IS NOT NULL;