"""Nutri-Score grade classifier: a small PyTorch neural network.

Usage: python python/nn_model.py
"""
import copy
from pathlib import Path

import joblib
import numpy as np
import torch
from torch import nn
from torch.utils.data import DataLoader, TensorDataset
from sklearn.impute import SimpleImputer
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import FunctionTransformer, StandardScaler

from baseline import FEATURES, SEED, TARGET, evaluate, load_foods

GRADES = ["a", "b", "c", "d", "e"]
MAX_EPOCHS = 300
PATIENCE = 20
BATCH_SIZE = 256
LEARNING_RATE = 1e-3
HIDDEN_SIZES = (128, 128)
MODEL_DIR = Path(__file__).resolve().parent.parent / "models"


def make_preprocessor():
    # Nutrients are heavily right-skewed, so log first, then fill gaps with the
    # median and flag them, then standardise. Fitted on training rows only.
    return Pipeline([
        ("log", FunctionTransformer(np.log1p, feature_names_out="one-to-one")),
        ("impute", SimpleImputer(strategy="median", add_indicator=True)),
        ("scale", StandardScaler()),
    ])


def to_tensors(X, y):
    features = torch.tensor(X, dtype=torch.float32)
    labels = torch.tensor(y.map(GRADES.index).to_numpy(), dtype=torch.long)
    return features, labels


def make_model(n_inputs):
    layers, width = [], n_inputs
    for size in HIDDEN_SIZES:
        layers += [nn.Linear(width, size), nn.ReLU()]
        width = size
    layers.append(nn.Linear(width, len(GRADES)))
    return nn.Sequential(*layers)


def train_one_epoch(model, loader, loss_fn, optimiser):
    model.train()
    total_loss, correct = 0.0, 0
    for features, labels in loader:
        optimiser.zero_grad()
        logits = model(features)
        loss = loss_fn(logits, labels)
        loss.backward()
        optimiser.step()

        total_loss += loss.item() * len(labels)
        correct += (logits.argmax(dim=1) == labels).sum().item()
    n = len(loader.dataset)
    return total_loss / n, correct / n


@torch.no_grad()
def evaluate_loss(model, features, labels, loss_fn):
    model.eval()
    logits = model(features)
    loss = loss_fn(logits, labels).item()
    accuracy = (logits.argmax(dim=1) == labels).float().mean().item()
    return loss, accuracy

@torch.no_grad()
def predict_grades(model, features):
    model.eval()
    return np.array(GRADES)[model(features).argmax(dim=1).numpy()]


def main():
    torch.manual_seed(SEED)

    foods = load_foods()
    X = foods[FEATURES]
    y = foods[TARGET]

    # Same split as baseline.py, so both models are scored on the same test rows.
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.2, stratify=y, random_state=SEED)

    # Carve a validation set out of the training rows for early stopping, so
    # the test set is only touched once at the end.
    X_fit, X_val, y_fit, y_val = train_test_split(
        X_train, y_train, test_size=0.15, stratify=y_train, random_state=SEED)

    prep = make_preprocessor()
    X_fit_t, y_fit_t = to_tensors(prep.fit_transform(X_fit), y_fit)
    X_val_t, y_val_t = to_tensors(prep.transform(X_val), y_val)
    X_test_t, y_test_t = to_tensors(prep.transform(X_test), y_test)
    print("Fit rows:", len(X_fit_t), " Validation rows:", len(X_val_t),
          " Test rows:", len(X_test_t))

    loader = DataLoader(TensorDataset(X_fit_t, y_fit_t),
                        batch_size=BATCH_SIZE, shuffle=True)
    model = make_model(X_fit_t.shape[1])
    loss_fn = nn.CrossEntropyLoss()
    optimiser = torch.optim.Adam(model.parameters(), lr=LEARNING_RATE)
    # Halve the learning rate when validation loss stalls, for finer steps late on.
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimiser, factor=0.5, patience=5)
    print("Hidden layers:", HIDDEN_SIZES,
          " Parameters:", sum(p.numel() for p in model.parameters()))

    best_loss, best_epoch, best_state = float("inf"), 0, None
    for epoch in range(1, MAX_EPOCHS + 1):
        train_loss, train_acc = train_one_epoch(model, loader, loss_fn, optimiser)
        val_loss, val_acc = evaluate_loss(model, X_val_t, y_val_t, loss_fn)
        scheduler.step(val_loss)

        if val_loss < best_loss:
            best_loss, best_epoch = val_loss, epoch
            best_state = copy.deepcopy(model.state_dict())

        if epoch == 1 or epoch % 10 == 0:
            print(f"Epoch {epoch:3d}  train loss {train_loss:.4f} acc {train_acc:.3f}"
                  f"  |  val loss {val_loss:.4f} acc {val_acc:.3f}"
                  f"  |  lr {optimiser.param_groups[0]['lr']:.6f}")

        if epoch - best_epoch >= PATIENCE:
            print(f"Stopped at epoch {epoch}: no validation improvement "
                  f"for {PATIENCE} epochs.")
            break

    model.load_state_dict(best_state)
    val_loss, val_acc = evaluate_loss(model, X_val_t, y_val_t, loss_fn)
    print(f"Best epoch {best_epoch}: val loss {val_loss:.4f}, val accuracy {val_acc:.3f}")
    evaluate("PyTorch MLP (test set)", y_test, predict_grades(model, X_test_t))
    
    MODEL_DIR.mkdir(exist_ok=True)
    torch.save({"state_dict": model.state_dict(),
                "n_inputs": X_fit_t.shape[1],
                "hidden_sizes": HIDDEN_SIZES,
                "grades": GRADES},
               MODEL_DIR / "nn_model.pt")
    joblib.dump(prep, MODEL_DIR / "preprocessor.joblib")
    print("\nSaved model and preprocessor to", MODEL_DIR)


if __name__ == "__main__":
    main()