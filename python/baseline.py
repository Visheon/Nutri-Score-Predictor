"""Nutri-Score grade classifier: dummy baseline vs gradient-boosted trees.

Usage: python python/baseline.py
"""
import pandas as pd
from sqlalchemy import create_engine
from sklearn.dummy import DummyClassifier
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix
from sklearn.model_selection import train_test_split

FEATURES = ["kcal_100g", "fat_100g", "sat_fat_100g", "carbs_100g",
            "sugars_100g", "fibre_100g", "protein_100g", "salt_100g",
            "fruit_veg_pct"]
TARGET = "nutriscore_grade"
SEED = 42


def load_foods():
    engine = create_engine("postgresql+psycopg://postgres@localhost:5432/food_ai")
    return pd.read_sql("SELECT * FROM foods_labelled ORDER BY food_id", engine)


def evaluate(name, y_true, y_pred):
    print(f"\n=== {name} ===")
    print("Accuracy:", round(accuracy_score(y_true, y_pred), 3))
    print(classification_report(y_true, y_pred, digits=3, zero_division=0))

    grades = sorted(y_true.unique())
    matrix = pd.DataFrame(confusion_matrix(y_true, y_pred, labels=grades),
                          index=pd.Index(grades, name="true"),
                          columns=pd.Index(grades, name="predicted"))
    print(matrix)

    # Grades are ordinal, so measure how many grades each prediction is off by.
    steps_off = (pd.Series(y_pred, index=y_true.index).map(ord)
                 - y_true.map(ord)).abs()
    print("\nGrades off:")
    print(steps_off.value_counts().sort_index().to_string())


def main():
    foods = load_foods()
    X = foods[FEATURES]
    y = foods[TARGET]

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.2, stratify=y, random_state=SEED)
    print("Train rows:", len(X_train), " Test rows:", len(X_test))

    dummy = DummyClassifier(strategy="most_frequent")
    dummy.fit(X_train, y_train)
    evaluate("Dummy (most frequent)", y_test, dummy.predict(X_test))

    # Defaults on purpose: this is the untuned baseline. NaNs are handled natively.
    model = HistGradientBoostingClassifier(random_state=SEED)
    model.fit(X_train, y_train)
    print("\nBoosting rounds used:", model.n_iter_)
    evaluate("HistGradientBoosting", y_test, model.predict(X_test))


if __name__ == "__main__":
    main()