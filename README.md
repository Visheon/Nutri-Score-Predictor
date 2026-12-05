# SQL Database for Open Food Facts

[![Docker image](https://github.com/Visheon/SQL-Database-for-Open-Food-Facts-API/actions/workflows/docker-image.yml/badge.svg)](https://github.com/Visheon/SQL-Database-for-Open-Food-Facts-API/actions/workflows/docker-image.yml)

A data project built in stages. It starts with the raw Open Food Facts export, cleans the UK products with DuckDB, and loads them into PostgreSQL. Later stages use the data to predict a product's Nutri-Score grade (a to e) from its nutrients, first with scikit-learn and then with PyTorch, served through a FastAPI endpoint packaged in a Docker image. GitHub Actions tests every push and publishes the image to the GitHub Container Registry.

## Status

- [x] DuckDB cleaning pipeline with a report of what every step changed
- [x] PostgreSQL schema with constraints, bulk load and checks
- [x] SQL analysis: grouping, HAVING and a window function (`sql/postgres/analysis.sql`)
- [x] Python and pandas exploration
- [x] scikit-learn baseline model
- [x] PyTorch model compared against the baseline
- [x] FastAPI endpoint
- [x] Docker
- [x] GitHub Actions CI and a published Docker image

## Tools

All free and open source: DuckDB 2.0, PostgreSQL 19, pgAdmin 4, Python 3.14 (pandas, SQLAlchemy, psycopg, scikit-learn, PyTorch, FastAPI, Uvicorn, pytest), Docker Desktop, VS Code, Git. CI runs on GitHub Actions and the image is hosted on the GitHub Container Registry, both free for public repositories.

## Pipeline

```
Open Food Facts export (4.9 million products, tab-separated, gzipped)
  -> DuckDB: extract UK products, fix types, remove impossible values, drop bad rows and duplicates
  -> data/foods_clean.csv
  -> PostgreSQL: foods table (constraints repeat the cleaning rules), foods_labelled view
```

DuckDB reads the 0.9 GB compressed file directly, so there is no need to load all 4.9 million rows into PostgreSQL just to throw most of them away. PostgreSQL holds the clean data that the rest of the project uses.

## The data, step by step

| Stage | Rows |
|---|---|
| Whole export | 4,942,441 |
| Sold in the UK | 201,930 |
| After removing bad rows | 183,563 |
| After removing duplicate barcodes (`foods`) | 183,561 |
| With a grade and the required nutrients (`foods_labelled`) | 54,785 |

Grades in the modelling set: a 9,635, b 7,555, c 13,694, d 11,909, e 11,992.

## Cleaning rules

Each step builds a new table from the one before, so the raw data is never changed.

1. **Extract.** Keep products whose `countries_tags` include the United Kingdom. Read every column as text first so nothing is lost on import.
2. **Types.** Convert nutrients to decimals with `TRY_CAST`. Values that are not numbers become NULL (21 energy values and 5 salt values).
3. **Ranges.** Energy must be 0 to 900 kcal per 100 g, every other nutrient 0 to 100 g. Anything outside becomes NULL. Fruit/veg percentages above 100 are capped at 100, because concentrated products such as tomato purée can legitimately exceed it on the label.
4. **Rows.** Trim text, treat blank text as missing, keep only grades a to e. Drop rows with no barcode or name (16,946) and rows that contradict themselves: saturated fat above total fat (185), sugars above carbohydrates (202), or fat, carbohydrate, protein, fibre and salt adding up to more than 105 g per 100 g (1,100, with 5 g allowed for rounding on labels). The first two rules only remove a row when both values are present. The mass rule counts a missing value as 0.
5. **Duplicates.** One row per barcode, keeping the most complete copy (2 barcodes were duplicated).
6. **Modelling set.** `foods_labelled` keeps products with a grade plus energy, saturated fat, sugars, salt and protein. Fibre and fruit/veg are allowed to be missing, because they are only present on about half and a third of UK products, so the model has to cope without them.

`nutriscore_score` is deliberately left out. The grade is calculated from it, so using it as an input would leak the answer to the model.

Known limits: the mass rule also drops a few real products whose labels count fibre inside carbohydrate, as US labels do (one fibre supplement, for example). It cannot catch an error that stays under 105 g, such as a ginger ale listed with 92 g of salt.

## Database

```mermaid
erDiagram
    users ||--o{ food_log : logs
    foods ||--o{ food_log : "is eaten in"
    users {
        int user_id PK
        text name
        text email UK
        int height_cm
        numeric weight_kg
        timestamptz created_at
    }
    foods {
        int food_id PK
        text barcode UK
        text name
        text brands
        text nutriscore_grade
        numeric kcal_100g
        numeric fat_100g
        numeric sat_fat_100g
        numeric carbs_100g
        numeric sugars_100g
        numeric fibre_100g
        numeric protein_100g
        numeric salt_100g
        numeric fruit_veg_pct
    }
    food_log {
        int log_id PK
        int user_id FK
        int food_id FK
        timestamptz eaten_at
        numeric grams
        text meal_slot
    }
```

The `foods` table repeats the cleaning rules as CHECK constraints (value ranges, saturated fat within fat, sugars within carbohydrates, grade a to e), so bad data is rejected even if it arrives some other way than the pipeline. Sample log entries refer to products by barcode rather than `food_id`, because the IDs are regenerated on every reload.

## Checks

Both databases have a report script that prints the evidence for each step. After loading, PostgreSQL matches DuckDB exactly: 183,561 rows and 183,561 distinct barcodes, the same 54,785 labelled products with the same grade split, 23,845 barcodes with their leading zero intact, and accented product names stored correctly as UTF-8.

## Baseline model (scikit-learn)

`python/baseline.py` predicts the Nutri-Score grade from the nine nutrient columns. 80/20 stratified train/test split (43,828 / 10,957 products, `random_state=42`).

| Model | Test accuracy | Macro F1 |
|---|---|---|
| Dummy (always predicts the most common grade, c) | 0.250 | n/a |
| HistGradientBoostingClassifier (default settings) | 0.873 | 0.864 |

97.9% of predictions are within one grade. Grade b is the hardest (F1 0.749), mostly confused with a and c; grade e is the easiest (F1 0.942). The model does not see product category, which Nutri-Score uses for drinks, cheese and fats.

## PyTorch model

`python/nn_model.py` trains a small neural network (two hidden layers of 128 with ReLU, 18,949 parameters) on the same train/test split as the baseline. Inputs are log-transformed, median-imputed with missing-value flags, and standardised, fitted on training rows only. 15% of the training rows are held out for early stopping and a learning-rate schedule; the test set is scored once.

| Model | Test accuracy | Macro F1 | Within one grade |
|---|---|---|---|
| HistGradientBoostingClassifier | 0.873 | 0.864 | 97.9% |
| PyTorch MLP | 0.845 | 0.835 | 97.6% |

The trees are better on every grade. That is common on tabular data, and Nutri-Score is built from points thresholds, which trees model directly. Both models struggle most with grade b and miss by three or more grades on the same few dozen products, which points to data errors and the missing product category rather than the models. The trained network and preprocessor are saved to `models/` and committed (about 80 KB), so the API and Docker image work without retraining.

## Prediction API

`python/api.py` serves the PyTorch model over HTTP with FastAPI. The model and preprocessor are loaded once at startup.

| Endpoint | What it does |
|---|---|
| `GET /health` | Returns `{"status": "ok"}` when the service is up |
| `GET /model` | Describes the loaded model: inputs, layer sizes, parameter count, grades |
| `POST /predict` | Takes nutrients per 100 g and returns the predicted grade with a probability for each grade |

Input is checked against the same ranges as the cleaning rules (kcal 0 to 900, everything else 0 to 100), and invalid requests get a 422 error naming the field. Fat, carbs, fibre and fruit/veg are optional, since they are often missing in the data. Example:

```
POST /predict
{"kcal_100g": 362, "fat_100g": 2.0, "sat_fat_100g": 0.6, "carbs_100g": 69,
 "sugars_100g": 4.4, "fibre_100g": 10, "protein_100g": 12, "salt_100g": 0.28}

{"grade": "a", "probabilities": {"a": 0.9966, "b": 0.0034, "c": 0, "d": 0, "e": 0}}
```

`python/test_api.py` has 9 pytest tests covering the endpoints and invalid input.

## Docker

The `Dockerfile` packages the API, the trained model and the pinned libraries into one image based on `python:3.14-slim`, so it runs the same on any machine with Docker. Points worth knowing:

- PyTorch is installed from the CPU-only index. The default Linux wheel pulls in several GB of CUDA libraries, and the image has no GPU to use them. The image is 434 MB compressed (2 GB unpacked).
- The trained files in `models/` are copied into the image at build time. Retraining (step 4 below) overwrites them, so rebuild the image afterwards.
- The server runs as a non-root user and listens on `0.0.0.0` so it can be reached through the published port.
- `.dockerignore` keeps `data/`, `.venv/`, `.env` and `.git` out of the build context.

The same 9 tests pass inside the image (Linux, Python 3.14) as on Windows.

## CI and published image

`.github/workflows/docker-image.yml` runs on every push to `main` and on pull requests:

1. Builds the image on a fresh Ubuntu runner, with layers cached between runs so PyTorch is only downloaded when something changes.
2. Runs the 9 pytest tests inside the built image. A failing test stops the run.
3. On `main` only, pushes the tested image to the GitHub Container Registry as `latest` and as `sha-<commit>`, logging in with the workflow's built-in `GITHUB_TOKEN`.

The image is public, so anyone with Docker can run the API without cloning the repository:

```
docker run -d --rm --name nutriscore -p 8000:8000 ghcr.io/visheon/nutriscore-api:latest
```

Then open http://localhost:8000/docs. The server needs a few seconds to load PyTorch and the model before it accepts requests; `docker logs nutriscore` shows "Uvicorn running" once it is ready.

## How to run it

1. Download `en.openfoodfacts.org.products.csv.gz` from the [Open Food Facts data page](https://world.openfoodfacts.org/data) into a `data/` folder (git-ignored).
2. From the project folder, open DuckDB on `data/off.duckdb` and run:
   ```
   .read sql/duckdb/cleaning/clean.sql
   .read sql/duckdb/cleaning/report.sql
   ```
   This writes `data/foods_clean.csv`.
3. Create a PostgreSQL database called `food_ai`, then run each script with psql, in order:
   ```
   psql -U postgres -d food_ai -f sql/postgres/01_create_tables.sql
   psql -U postgres -d food_ai -f sql/postgres/02_load_foods.sql
   psql -U postgres -d food_ai -f sql/postgres/03_seed.sql
   psql -U postgres -d food_ai -f sql/postgres/report.sql
   ```
   The scripts use psql commands (`\copy`, `\encoding`), so they run in psql rather than the pgAdmin Query Tool.
4. Create a virtual environment, install the Python packages and run the model:
   ```
   python -m venv .venv
   .venv\Scripts\Activate.ps1
   python -m pip install -r requirements.txt
   python python/explore.py
   python python/baseline.py
   python python/nn_model.py
   ```
   psql and Python read the password from `pgpass.conf` (`%APPDATA%\postgresql\pgpass.conf` on Windows).
5. Start the API (needs the virtual environment from step 4; the trained model is already in `models/`), then open http://127.0.0.1:8000/docs to try it:
   ```
   uvicorn api:app --app-dir python --reload
   ```
   Run the tests with `pytest python -v`.
6. Or build and run it with Docker (needs Docker Desktop):
   ```
   docker build -t nutriscore-api .
   docker run -d --rm --name nutriscore -p 8000:8000 nutriscore-api
   ```
   The API is then at http://localhost:8000/docs. Stop it with `docker stop nutriscore`. To run the tests inside the image:
   ```
   docker run --rm nutriscore-api pytest python -v -p no:cacheprovider
   ```

## Data licence and attribution

Product data: (c) Open Food Facts contributors, from [openfoodfacts.org](https://world.openfoodfacts.org). The database is available under the [Open Database License (ODbL 1.0)](https://opendatacommons.org/licenses/odbl/1-0/) and its contents under the [Database Contents License (DbCL 1.0)](https://opendatacommons.org/licenses/dbcl/1-0/).

No Open Food Facts data is stored in this repository; the scripts rebuild the database locally from the export. The files in `models/` are a Produced Work under the ODbL: trained network weights and the preprocessor's scaling and imputation statistics, with no product records in them. They were derived from the Open Food Facts database (c) Open Food Facts contributors, used under the ODbL.
