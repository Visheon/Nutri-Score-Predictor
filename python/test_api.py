"""Tests for the prediction API. Needs the trained files in models/.

Usage: pytest python
"""
import pytest
from fastapi.testclient import TestClient

from api import app

# Roughly a wholegrain wheat cereal, per 100 g.
CEREAL = {"kcal_100g": 362, "fat_100g": 2.0, "sat_fat_100g": 0.6,
          "carbs_100g": 69, "sugars_100g": 4.4, "fibre_100g": 10,
          "protein_100g": 12, "salt_100g": 0.28}


@pytest.fixture(scope="module")
def client():
    # The with block runs the lifespan, so the model is loaded once per module.
    with TestClient(app) as c:
        yield c


def test_health(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_model_matches_training(client):
    info = client.get("/model").json()
    assert len(info["features"]) == 9
    assert len(info["model_inputs"]) == 13
    assert info["grades"] == ["a", "b", "c", "d", "e"]


def test_predict_healthy_cereal(client):
    response = client.post("/predict", json=CEREAL)
    assert response.status_code == 200
    body = response.json()
    assert body["grade"] == "a"
    assert sum(body["probabilities"].values()) == pytest.approx(1, abs=1e-3)


def test_sugar_and_salt_make_it_worse(client):
    sweet_salty = CEREAL | {"sugars_100g": 40, "salt_100g": 2}
    grade = client.post("/predict", json=sweet_salty).json()["grade"]
    assert grade in "cde"


def test_optional_nutrients_can_be_left_out(client):
    required_only = {k: CEREAL[k] for k in
                     ["kcal_100g", "sat_fat_100g", "sugars_100g",
                      "protein_100g", "salt_100g"]}
    response = client.post("/predict", json=required_only)
    assert response.status_code == 200
    assert response.json()["grade"] in "abcde"


@pytest.mark.parametrize("bad", [
    CEREAL | {"kcal_100g": -5},
    CEREAL | {"salt_100g": 150},
    {k: v for k, v in CEREAL.items() if k != "salt_100g"},
    CEREAL | {"sugars_100g": "lots"},
])
def test_invalid_input_is_rejected(client, bad):
    assert client.post("/predict", json=bad).status_code == 422