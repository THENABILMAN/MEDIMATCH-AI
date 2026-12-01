# MediMatch AI

MediMatch AI is a doctor search and appointment booking project for Bangladesh. Patients can describe symptoms to an AI assistant, which asks follow-up questions and suggests doctors when appropriate. The assistant presents any assessment as a possibility for a doctor to confirm; it does not prescribe. Rule-based emergency and crisis messages take priority.

This is a university project, not a production medical service. Do not use it as a substitute for professional medical care.

## Project status

The FastAPI backend, React web portals, and Flutter app are implemented. The mobile app supports patient and doctor workflows; credential uploads, billing, and admin tools remain web-only. Production deployment is not complete.

## Stack

| Area | Technology |
|---|---|
| API | FastAPI, Python 3.12 |
| Database and authentication | Supabase (Postgres, Auth, Row-Level Security, Storage) |
| Search index | MongoDB vector search with `bge-m3` embeddings |
| Assistant | LangGraph with Gemma 4 E4B served locally by Ollama |
| Web | React, TypeScript, Vite, Tailwind CSS, Radix |
| Mobile | Flutter |

Supabase Postgres is the source of truth. MongoDB is only a search index; the API checks current doctor data in Postgres before returning results. Directory listings are labelled “Not yet verified” and cannot be booked. Only approved doctors and explicitly designated partner listings are eligible for online booking.

## Repository

```text
backend/             FastAPI application, scripts, and pytest suite
web/                 Patient, doctor, and admin React portals
mobile/              Patient and doctor Flutter app
supabase/migrations/ Postgres schema and Row-Level Security migrations
docs/                Design, privacy, security, evaluation, and deployment notes
.env.example         Backend and local-service settings
```

## Run locally on Windows

The commands below use PowerShell from the repository root. You need Python 3.12, Node.js with npm, Docker Desktop, and Ollama. Flutter 3.50 or later is additionally required to run the mobile app.

### 1. Install dependencies and start local Supabase

```powershell
python -m pip install -r backend/requirements-dev.txt
Set-Location web
npm ci
Set-Location ..

npx supabase@latest start
npx supabase@latest status
```

Copy the example environment files:

```powershell
Copy-Item .env.example .env
Copy-Item web/.env.example web/.env
```

Use the local URL, anon key, service-role key, and database URL printed by `supabase status` to fill in `.env`. Put the local Supabase URL and anon key in `web/.env` as `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`; set `VITE_API_BASE_URL=http://localhost:8000`. Keep the service-role key, database URL, and MongoDB URI in the backend `.env` only. Never put them in web or mobile configuration.

### 2. Create the local schema and demo accounts

```powershell
npx supabase@latest db reset
python backend/scripts/seed.py --with-logins
```

`db reset` rebuilds the **local** database and applies the migrations. Do not use it against a hosted project. The seed command creates labelled demo data and enables these sign-ins only when connected to a local database:

| Role | Email | Password |
|---|---|---|
| Admin | `admin@medimatch.test` | `Admin123!Safe` |
| Doctor | `doctor@medimatch.test` | `Doctor123!Safe` |
| Patient | `patient@medimatch.test` | `Patient123!Safe` |

### 3. Start search and AI services

```powershell
docker compose up -d mongo
ollama pull hf.co/gpustack/bge-m3-GGUF:Q8_0
ollama create medimatch -f backend/models/Modelfile
python backend/scripts/reindex_all.py
```

Ollama downloads the embedding model and the Gemma model referenced by `backend/models/Modelfile`. Reindex after seeding the database, and again if you rebuild the local database or change the embedding model. The first model download and index build can take several minutes.

### 4. Run the API and web app

Open two PowerShell terminals at the repository root:

```powershell
# Terminal 1: API
Set-Location backend
python -m uvicorn app.main:app --reload --port 8000
```

```powershell
# Terminal 2: web app
Set-Location web
npm run dev
```

Open `http://localhost:5173`. The API health check is at `http://localhost:8000/health`; interactive API documentation is at `http://localhost:8000/docs` in development.

### Optional: run the mobile app

Install Flutter 3.50 or later, then:

```powershell
Set-Location mobile
Copy-Item env.example.json env.json
flutter pub get
```

Set `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `mobile/env.json` to the same public local Supabase values used by the web app. `API_BASE_URL` defaults to `http://10.0.2.2:8000` for an Android emulator; use `http://localhost:8000` for Chrome, or the computer's LAN address for a physical phone. For a physical phone, start the API with `--host 0.0.0.0`. When running the app in Chrome, allow its web origin in `BACKEND_CORS_ORIGINS`.

```powershell
flutter run --dart-define-from-file=env.json
```

To build an Android release APK:

```powershell
flutter build apk --release --dart-define-from-file=env.json
```

`env.json` contains public client configuration only and is ignored by Git. Never add backend secrets to it.

## Tests and checks

Run the backend tests against local Supabase only; the test setup refuses non-local database hosts.

```powershell
Set-Location backend
python -m pytest tests -q
python -m pytest tests -q -m "not integration"  # Tests that do not need the database
mypy app
Set-Location ..

Set-Location web
npm test
npx playwright test
npm run build
Set-Location ..

Set-Location mobile
flutter analyze
flutter test
```

The web Playwright suite uses a mocked API. Flutter tests use a fake server.

## Useful scripts

Run these from the repository root after configuring `.env`:

| Command | Purpose |
|---|---|
| `python backend/app/run_migrations.py` | Apply pending migrations to `DATABASE_URL`; use only after confirming the target database |
| `python backend/scripts/reindex_all.py --unsynced` | Retry doctors whose vector index sync failed |
| `python backend/scripts/purge_expired.py` | Remove conversations past the configured retention period |
| `python backend/scripts/bill_subscriptions.py` | Record eligible monthly doctor subscription charges |
| `python backend/scripts/chat_cli.py` | Try the assistant from a terminal |
| `python backend/scripts/e2e_check.py --api http://127.0.0.1:8000` | Check an end-to-end journey against a running API and local services |

On Windows, `start.bat` launches `start.ps1` to start MongoDB, Ollama, the API, and website together. Start Supabase separately with `npx supabase@latest start`. The script expects Python at `~\anaconda3\envs\medi\python.exe`; use the manual steps above if your environment is installed elsewhere.

## Project rules

1. Supabase Postgres is authoritative; MongoDB is only a search index.
2. Service-role credentials and database or MongoDB connection strings stay on the backend.
3. Emergency and crisis messages are checked before normal assistant replies.
4. Directory listings are never presented as verified or offered online booking.
5. User data is protected by both API authorization and Postgres Row-Level Security.
6. Patient names, phone numbers, and email addresses must not be sent to AI or embedding providers.

## Documentation

- [Mobile setup and app layout](mobile/README.md)
- [Web setup and test notes](web/README.md)
- [Privacy notes](docs/PRIVACY.md)
- [Security findings](docs/SECURITY_REPORT.md)
- [Recommendation evaluation](docs/EVAL_REPORT.md)
- [Design rules](docs/DESIGN.md) and [UI principles](docs/UI_PRINCIPLES.md)

**Deployment documentation needs review before use:** [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) still describes the former Groq/Pinecone setup and an earlier migration baseline. Follow the current configuration in `.env.example` and verify migration history before applying anything to a hosted database.
