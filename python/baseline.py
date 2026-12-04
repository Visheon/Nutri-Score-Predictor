"""Predict a product's Nutri-Score grade (a to e) from its nutrients.

Splits the data and scores a "dummy" model that always guesses the
most common grade. Every real model has to beat this number.
Trains a model (gradient-boosted trees) and compare.

Run from the project folder, with the virtual environment active:
    python python/baseline.py
"""
import pandas as pd
from sqlalchemy import create_engine
from sklearn.dummy import DummyClassifier
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix
from sklearn.model_selection import train_test_split

engine = create_engine("postgresql+psycopg://postgres@localhost:5432/food_ai")
foods = pd.read_sql("SELECT * FROM foods_labelled ORDER BY food_id", engine)

# X = the inputs (features), y = the answer we want to predict (the label).
features = ["kcal_100g", "fat_100g", "sat_fat_100g", "carbs_100g",
            "sugars_100g", "fibre_100g", "protein_100g", "salt_100g",
            "fruit_veg_pct"]
X = foods[features]
y = foods["nutriscore_grade"]

# Hold back 20% of products as a test set the model never sees while learning.
# stratify=y keeps the same grade mix in both parts; random_state fixes the
# shuffle so you get the same split every time you run this.
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size=0.2, stratify=y, random_state=42)

print("Training rows:", len(X_train), " Test rows:", len(X_test))

# Dummy model: learns one thing from the training set, the most common grade.
dummy = DummyClassifier(strategy="most_frequent")
dummy.fit(X_train, y_train)
dummy_predictions = dummy.predict(X_test)

print()
print("Dummy always predicts:", dummy_predictions[0])
print("Dummy accuracy on the test set:",
      round(accuracy_score(y_test, dummy_predictions), 3))

# Real model: gradient-boosted decision trees. It builds many small trees,
# each one correcting the mistakes of the trees before it. Missing values
# (NaN, like an unknown fibre value) are handled without any filling in.
model = HistGradientBoostingClassifier(random_state=42)
model.fit(X_train, y_train)
model_predictions = model.predict(X_test)

print()
print("Boosting rounds used:", model.n_iter_)
print("Model accuracy on the test set:",
      round(accuracy_score(y_test, model_predictions), 3))


# Look past the single accuracy number.
# Precision: when the model says "grade a", how often is it right?
# Recall: of the products that really are grade a, how many did it find?
print()
print(classification_report(y_test, model_predictions, digits=3))

# Confusion matrix: rows are the true grade, columns the predicted grade.
# The diagonal is correct answers; everything else is a mistake.
grades = model.classes_
matrix = pd.DataFrame(confusion_matrix(y_test, model_predictions, labels=grades),
                      index=pd.Index(grades, name="true"),
                      columns=pd.Index(grades, name="predicted"))
print("Confusion matrix (counts of test products):")
print(matrix)

# Find how far off the mistakes are. Grades are in order, so a to b is 1 step
# and a to e is 4 steps. ord() turns a letter into a number (a=97, b=98...).
steps_off = (pd.Series(model_predictions, index=y_test.index).map(ord)
             - y_test.map(ord)).abs()
print()
print("How many grades off each prediction was:")
print(steps_off.value_counts().sort_index())