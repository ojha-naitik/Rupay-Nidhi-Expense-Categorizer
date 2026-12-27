# Rupay-Nidhi-Expense-Categorizer

An expense categorisation app. Import a bank statement as CSV, see spending by category, and correct any category you disagree with.

## Features

- Sign up and log in with name, Gmail and password (stored as a bcrypt hash)
- Dashboard with greeting, totals and recent transactions
- Categories, recent history and profile
- CSV import with automatic category prediction
- Bar chart with percentages, plus debit and credit for each category
- "Needs Review" flag and category changes remembered in your browser

## Tech stack

| Part | Technology |
|---|---|
| Frontend | Flutter (web) |
| Backend | Dart (`shelf`) |
| Database | PostgreSQL |
| Model | Python, scikit-learn 1.7.2 (run by the backend) |

## Project structure

```
Rupaynidhi/
├── backend/bin/server.dart       login, signup, CSV reading
├── frontend/rupaynidhi_app/lib/  main.dart, auth.dart, results.dart
├── ml-engine/                    model, categorizer.py, predict.py
└── sample.csv
```

## Requirements

Flutter, PostgreSQL, Google Chrome and Python (Anaconda works).

## Setup (once)

In a PowerShell terminal where your Python environment is active, from the project folder:

```powershell
pip install -r ml-engine\requirements.txt
```

To avoid changing package versions in Anaconda `base`, use a separate environment:

```powershell
conda create -n rupaynidhi python=3.12
conda activate rupaynidhi
```

## Run

**Terminal 1: backend**

```powershell
cd backend
$env:PGPASSWORD="your_postgres_password"
$env:PYTHON="python"
$env:ML_ENGINE="D:\Development\Rupaynidhi\ml-engine"
dart pub get
dart run bin/server.dart
```

Wait for `Backend ready on http://127.0.0.1:8000`. The database and table are created automatically.

**Terminal 2: app**

```powershell
cd frontend\rupaynidhi_app
flutter pub get
flutter run -d chrome --web-port 5000
```

Always use port 5000, because history and category changes are saved for that address.

## Server/Cloud deployment

Set these environment variables on the backend server:

```text
HOST=0.0.0.0
PORT=8000
ALLOWED_ORIGINS=https://your-app-domain.example
PGHOST=your-postgres-host
PGPORT=5432
PGUSER=postgres
PGPASSWORD=your-postgres-password
PGSSL=require
PYTHON=/absolute/path/to/python
ML_ENGINE=/absolute/path/to/Rupaynidhi/ml-engine
```

Deploy `frontend/rupaynidhi_app/build/web` as the static web app. When Flutter and
the backend use the same domain, no API override is needed. If they use separate
domains, build Flutter with:

```powershell
flutter build web --dart-define=API=https://your-api-domain.example
```

The backend exposes `GET /health` for deployment health checks and accepts
predictions through `POST /categorize` using the authenticated session token.

## CSV format

A description column is required (`Description` or `Narration`). Amounts can be in `Debit` and `Credit` columns, or in one `Amount` column.

```csv
Date,Narration,Debit,Credit
01-12-2026,SWIGGY ORDER,450,
03-12-2026,SALARY CREDIT,,50000
```

## Categories

Charity & Donations, Entertainment & Recreation, Financial Services, Food & Dining, Government & Legal, Healthcare & Medical, Income, Shopping & Retail, Transportation, Utilities & Services

## Troubleshooting

| Problem | Fix |
|---|---|
| Password authentication failed | Check `PGPASSWORD`. |
| Connection to database fails | Start the PostgreSQL service (port 5432). |
| "Cannot reach the server" | Keep the backend terminal running. |
| Error while importing | Check the backend terminal and `$env:PYTHON`. |

## Limitations

For local use only: the connection is not encrypted. Import history is stored in the browser, not in PostgreSQL. Logins use 7-day sessions stored in PostgreSQL.
