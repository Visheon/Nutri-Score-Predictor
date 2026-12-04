-- Sample users and food log entries, so there is something to query and join.
-- Run after 02_load_foods.sql (the load empties food_log, so this must come after it):
--   & "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -d food_ai -f sql/postgres/03_seed.sql

\set ON_ERROR_STOP on

BEGIN;

-- Start clean so the script can be run again.
TRUNCATE food_log, users RESTART IDENTITY;

INSERT INTO users (name, email, height_cm, weight_kg) VALUES
    ('Dominic', 'dominic@example.com', 180, 75.0),
    ('Sam',     'sam@example.com',     165, 60.5);

-- Each entry names its user by email and its food by barcode, never by id.
-- The ids are generated and can change on every reload; barcodes and emails do not.
-- LEFT JOIN: if a barcode is not in foods, food_id comes out NULL and the
-- NOT NULL rule on food_log.food_id stops the script, instead of the row quietly vanishing.
INSERT INTO food_log (user_id, food_id, eaten_at, grams, meal_slot)
SELECT u.user_id, f.food_id, e.eaten_at, e.grams, e.meal_slot
FROM (VALUES
    ('dominic@example.com', '5010029000016', timestamptz '2026-12-01 08:00', 37.5, 'breakfast'),  -- Weetabix, 2 biscuits
    ('dominic@example.com', '5000157024671', '2026-12-01 18:30', 207.5, 'dinner'),               -- Heinz Beanz, half a can
    ('dominic@example.com', '7622201102197', '2026-12-01 15:00', 30.0,  'snacks'),               -- Cadbury Dairy Milk, one bar
    ('sam@example.com',     '5010029000016', '2026-12-01 07:45', 37.5,  'breakfast'),
    ('sam@example.com',     '5000157024671', '2026-12-01 19:00', 415.0, 'dinner')
) AS e (email, barcode, eaten_at, grams, meal_slot)
LEFT JOIN users u ON u.email   = e.email
LEFT JOIN foods f ON f.barcode = e.barcode;

COMMIT;