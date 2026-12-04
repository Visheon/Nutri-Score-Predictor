-- SQL analysis of the cleaned UK products.
--
-- Run from the project folder in PowerShell, after 01 to 03:
--   & "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -d food_ai -f sql/postgres/analysis.sql
--
-- Each section answers one question. It only reads data, so it is safe to run any time.

\echo ===== Q1. How do nutrients differ between Nutri-Score grades? (averages per 100 g, modelling set) =====
SELECT nutriscore_grade                    AS grade,
       count(*)                            AS products,
       round(avg(kcal_100g), 0)            AS kcal,
       round(avg(sugars_100g), 1)          AS sugars,
       round(avg(sat_fat_100g), 1)         AS sat_fat,
       round(avg(salt_100g), 2)            AS salt,
       round(avg(protein_100g), 1)         AS protein,
       round(avg(fibre_100g), 1)           AS fibre,
       count(fibre_100g)                   AS fibre_known
FROM foods_labelled
GROUP BY nutriscore_grade
ORDER BY nutriscore_grade;

\echo ===== Q2. Which brands have the highest share of e-grade products? (brands with at least 50 graded products) =====
SELECT lower(trim(split_part(brands, ',', 1)))                AS brand,
       count(*)                                               AS products,
       count(*) FILTER (WHERE nutriscore_grade = 'e')         AS e_grade,
       round(100.0 * count(*) FILTER (WHERE nutriscore_grade = 'e')
             / count(*), 1)                                   AS pct_e
FROM foods_labelled
WHERE brands IS NOT NULL
GROUP BY lower(trim(split_part(brands, ',', 1)))
HAVING count(*) >= 50
ORDER BY pct_e DESC, products DESC
LIMIT 15;


\echo ===== Q3. Calories through the day for each sample user (running total and day total) =====
SELECT u.name                                                   AS person,
       l.eaten_at::date                                         AS day,
       to_char(l.eaten_at, 'HH24:MI')                           AS time,
       l.meal_slot,
       round(l.grams * f.kcal_100g / 100)                       AS kcal,
       sum(round(l.grams * f.kcal_100g / 100))
           OVER (PARTITION BY u.name, l.eaten_at::date
                 ORDER BY l.eaten_at)                           AS running_kcal,
       sum(round(l.grams * f.kcal_100g / 100))
           OVER (PARTITION BY u.name, l.eaten_at::date)         AS day_kcal
FROM food_log l
JOIN users u ON u.user_id = l.user_id
JOIN foods f ON f.food_id = l.food_id
ORDER BY person, l.eaten_at;