"""HTTP API that serves Nutri-Score grade predictions.

Usage: uvicorn api:app --app-dir python --reload
"""
from contextlib import asynccontextmanager
from pathlib import Path

import joblib
import pandas as pd
import torch
from fastapi import FastAPI
from pydantic import BaseModel, Field
from torch import nn

MODEL_DIR = Path(__file__).resolve().parent.parent / "models"

# Filled once at startup and shared by every request.
artefacts = {}


class Nutrients(BaseModel):
    # Values per 100 g, with the same ranges the cleaning step and table CHECKs
    # enforce. The four optional ones are those often missing in the data; the
    # preprocessor fills them with the training median and flags them.
    kcal_100g: float = Field(ge=0, le=900)
    fat_100g: float | None = Field(default=None, ge=0, le=100)
    sat_fat_100g: float = Field(ge=0, le=100)
    carbs_100g: float | None = Field(default=None, ge=0, le=100)
    sugars_100g: float = Field(ge=0, le=100)
    fibre_100g: float | None = Field(default=None, ge=0, le=100)
    protein_100g: float = Field(ge=0, le=100)
    salt_100g: float = Field(ge=0, le=100)
    fruit_veg_pct: float | None = Field(default=None, ge=0, le=100)

    model_config = {"json_schema_extra": {"examples": [{
        "kcal_100g": 362, "fat_100g": 2.0, "sat_fat_100g": 0.6,
        "carbs_100g": 69, "sugars_100g": 4.4, "fibre_100g": 10,
        "protein_100g": 12, "salt_100g": 0.28,
    }]}}


class Prediction(BaseModel):
    grade: str
    probabilities: dict[str, float]


def build_model(n_inputs, hidden_sizes, n_classes):
    # Must match make_model() in nn_model.py layer for layer, or the saved
    # state_dict keys won't line up. Kept separate so the API doesn't pull in
    # the training code and its database imports.
    layers, width = [], n_inputs
    for size in hidden_sizes:
        layers += [nn.Linear(width, size), nn.ReLU()]
        width = size
    layers.append(nn.Linear(width, n_classes))
    return nn.Sequential(*layers)


def load_artefacts():
    checkpoint = torch.load(MODEL_DIR / "nn_model.pt")
    model = build_model(checkpoint["n_inputs"], checkpoint["hidden_sizes"],
                        len(checkpoint["grades"]))
    model.load_state_dict(checkpoint["state_dict"])
    model.eval()
    return {
        "model": model,
        "grades": checkpoint["grades"],
        "hidden_sizes": checkpoint["hidden_sizes"],
        "preprocessor": joblib.load(MODEL_DIR / "preprocessor.joblib"),
    }


@asynccontextmanager
async def lifespan(app):
    artefacts.update(load_artefacts())
    yield
    artefacts.clear()


app = FastAPI(title="Nutri-Score grade predictor", lifespan=lifespan)


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/model")
def model_info():
    prep = artefacts["preprocessor"]
    model = artefacts["model"]
    return {
        "features": list(prep.feature_names_in_),
        "model_inputs": list(prep.get_feature_names_out()),
        "hidden_sizes": artefacts["hidden_sizes"],
        "parameters": sum(p.numel() for p in model.parameters()),
        "grades": artefacts["grades"],
    }


@app.post("/predict")
def predict(nutrients: Nutrients) -> Prediction:
    prep = artefacts["preprocessor"]
    # One-row frame in the column order the preprocessor was fitted on;
    # dtype=float turns missing values (None) into NaN for the imputer.
    row = pd.DataFrame([nutrients.model_dump()], columns=prep.feature_names_in_,
                       dtype=float)
    features = torch.tensor(prep.transform(row), dtype=torch.float32)

    with torch.no_grad():
        probs = torch.softmax(artefacts["model"](features), dim=1)[0]

    grades = artefacts["grades"]
    return Prediction(
        grade=grades[int(probs.argmax())],
        probabilities={g: round(float(p), 4) for g, p in zip(grades, probs)},
    )