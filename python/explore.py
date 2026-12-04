"""Explore the cleaned food data with pandas.

Run from the project folder, with the virtual environment active:
    python python/explore.py

The password comes from your pgpass.conf file, never from this code.
"""
import pandas as pd
from sqlalchemy import create_engine

# Where the database is. No password here: libpq (the library under psycopg)
# finds it in %APPDATA%\postgresql\pgpass.conf, the same file psql uses.
engine = create_engine("postgresql+psycopg://postgres@localhost:5432/food_ai")

# Load the whole modelling set: one row per product, one column per field.
foods = pd.read_sql("SELECT * FROM foods_labelled ORDER BY food_id", engine)

# The nutrient columns, used for the summary below.
nutrients = ["kcal_100g", "fat_100g", "sat_fat_100g", "carbs_100g",
             "sugars_100g", "fibre_100g", "protein_100g", "salt_100g",
             "fruit_veg_pct"]

print("Rows and columns:", foods.shape)
print()
print("Column types:")
print(foods.dtypes)
print()
print("Missing values per column:")
print(foods.isna().sum())
print()
print("Summary of each nutrient:")
print(foods[nutrients].describe().round(1).T)


# Look at the products behind the biggest values, to judge whether they are real.
print()
print("Top 5 products for fibre, saturated fat and salt:")
for col in ["fibre_100g", "sat_fat_100g", "salt_100g"]:
    print()
    top = foods.nlargest(5, col)[["name", "brands", "nutriscore_grade", col]]
    print(top.to_string(index=False))


# Mass check: fat, carbohydrate, protein, fibre and salt are separate parts of
# the same 100 g, so together they cannot weigh much more than 100 g.
# (Saturated fat and sugars are left out: they are already inside fat and carbs.)
# Missing values count as 0 here, so this can only under-count problems.
parts = ["fat_100g", "carbs_100g", "protein_100g", "fibre_100g", "salt_100g"]
foods["mass_g"] = foods[parts].sum(axis=1).round(3)
too_heavy = foods[foods["mass_g"] > 105]

print()
print("Products whose parts add up to more than 105 g per 100 g:", len(too_heavy))
print(too_heavy["nutriscore_grade"].value_counts().sort_index())
print()
print(too_heavy.nlargest(10, "mass_g")[["name", "mass_g"] + parts].to_string(index=False))