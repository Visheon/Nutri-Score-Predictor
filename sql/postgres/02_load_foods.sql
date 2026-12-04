-- Load the cleaned DuckDB export (data/foods_clean.csv) into the foods table.
--
-- Run from the project folder in PowerShell (psql, not pgAdmin, because \copy is a psql command):
--   & "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -d food_ai -f sql/postgres/02_load_foods.sql
--
-- Safe to run again: it empties foods first. Run 01_create_tables.sql first on a fresh database.

-- Stop at the first error instead of carrying on with the next command.
\set ON_ERROR_STOP on

-- The CSV is UTF-8. Without this, psql on Windows assumes WIN1252 and
-- either garbles accents (Crème becomes CrÃ¨me) or fails on letters like Ł.
\encoding UTF8

BEGIN;

-- Empty both tables and restart food_id at 1.
-- food_log has to go too: after a reload its food_ids would point at the wrong products.
TRUNCATE food_log, foods RESTART IDENTITY;

-- \copy must stay on one line (psql commands end at the line break).
-- food_id is left out of the list so PostgreSQL numbers the rows itself.
-- HEADER match checks the CSV's first line has exactly these column names, in this order.
\copy foods (barcode, name, brands, nutriscore_grade, kcal_100g, fat_100g, sat_fat_100g, carbs_100g, sugars_100g, fibre_100g, protein_100g, salt_100g, fruit_veg_pct) FROM 'data/foods_clean.csv' WITH (FORMAT csv, HEADER match)

COMMIT;