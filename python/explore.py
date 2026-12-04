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

grades = pd.read_sql(
    "SELECT nutriscore_grade, count(*) AS products "
    "FROM foods_labelled GROUP BY nutriscore_grade ORDER BY nutriscore_grade",
    engine,
)
print(grades)
print("Total:", grades["products"].sum())