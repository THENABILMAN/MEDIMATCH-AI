<p align="center">
  <img src="docs/logo/chikitsync-logo.svg" alt="Chikitsync logo" width="96">
</p>

<h1 align="center">Chikitsync</h1>

<p align="center">
  <a href="https://github.com/THENABILMAN/MEDIMATCH-AI/actions/workflows/ci.yml"><img src="https://github.com/THENABILMAN/MEDIMATCH-AI/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT licence"></a>
  <img src="https://img.shields.io/badge/python-3.12-3776AB.svg" alt="Python 3.12">
  <img src="https://img.shields.io/badge/react-19-61DAFB.svg" alt="React 19">
  <img src="https://img.shields.io/badge/flutter-3-02569B.svg" alt="Flutter">
</p>

Chikitsync helps patients in Bangladesh find the right doctor and take a serial at their chamber. A patient tells Medi, the AI assistant, what is wrong in English, Bangla or Banglish. Medi asks one question at a time, says what is most likely wrong for a doctor to confirm, and shows doctors of the right specialty in the patient's city. The patient takes a serial number, pays a small deposit by bKash or Nagad, and can follow the chamber's queue live.

Medi never prescribes and never states a diagnosis as certain. Danger signs get a fixed alert to call 999 before any AI runs.

This is a university project. It is not a launched medical service.

## What it does

**Patients**
- Chat with Medi, which works out the most likely cause and the right specialty
- Get a fixed 999 alert for emergencies, and a calm crisis message for self-harm
- Search 7,537 doctors by specialty, city, fee and experience
- Take a serial for a coming chamber day and see the estimated turn
- Pay a 10% deposit by bKash or Nagad, checked by an admin
- Follow "now serving", delays and breaks live, and message the chamber
- Read prescriptions and advice from their doctor, and upload test reports
- Photograph a prescription, check the medicines it reads, and order them to their door

**Doctors**
- Set chamber days, opening time, most serials and minutes a patient
- See each day's patients in serial order, mark them seen or not coming
- Write records: diagnosis, medicines, tests, advice and a private note
- Add chamber assistants by Gmail
- Choose a fee per completed visit or a monthly subscription

**Chamber assistants**
- Set the doctor's status: in the chamber, on a break, away or done, with a delay and a note
- Change the call order, move a patient to another day, close a day
- Answer patients' messages. They never see records or payments

**Pharmacies**
- Check each order against the prescription, then pack and deliver it
- Keep prices, stock and the delivery fee up to date

**Admins**
- Approve, reject or suspend doctors after checking their credentials
- Check every deposit and doctor payment by its transaction ID
- Choose who runs each pharmacy
- Manage specialties, prices and the audit log

## How the assistant works

Each message goes through three steps:

1. **Rules first.** Emergency and self-harm patterns in English, Bangla and Banglish are checked by fixed rules in [emergency_patterns.json](backend/app/ai/data/emergency_patterns.json). A match returns a fixed message straight away, with no model call.
2. **A hidden analysis.** The local model reads the conversation and estimates the likely condition, specialty, urgency and how sure it is.
3. **Python decides, the model writes.** [graph.py](backend/app/ai/graph.py) decides whether to ask another question or search, and the model writes the reply in the patient's language.

Names, phone numbers and emails are removed before any text reaches a model.

## How ordering medicines works

1. **The model only reads.** A local vision model copies the medicine lines from the photo. It never suggests or changes a medicine.
2. **Rules match each line.** [medicine_rules.py](backend/app/services/medicine_rules.py) looks for the pharmacy's product with the same name, strength and form, and works out the quantity from the dose and duration.
3. **People decide.** Only an exact match is chosen for the patient. Anything else they must choose, and the pharmacy checks the photo before it accepts the order.

Lazz Pharma is the demo pharmacy. Its product names and prices are used for this university project, which is not connected to the real shop.

## Stack

| Part | Technology |
|---|---|
| API | FastAPI, Python 3.12, Pydantic v2 |
| Database and sign in | Supabase: Postgres, Auth with Google, Row-Level Security, Storage |
| Doctor search | MongoDB vector search, `bge-m3` embeddings |
| AI | LangGraph with Gemma 4 E4B, and Qwen3-VL 4B to read prescriptions, run locally by Ollama |
| Web | React 19, TypeScript, Vite, Tailwind CSS v4, TanStack Query |
| Mobile | Flutter, for patients, doctors, assistants and the pharmacy |

Supabase Postgres holds every record. MongoDB is only a search index, so every doctor it finds is read again from Postgres before anyone sees it.

## Repository

```text
backend/
  app/            API routes, settings, security, AI assistant, search, services
  scripts/        Seed, import, reindex, billing, purge, evaluations, end-to-end check
  tests/          Pytest suite, run against local Supabase only
web/              React app, with Vitest and Playwright tests
mobile/           Flutter app, with tests on a fake server
supabase/         26 SQL migrations and the local stack config
docs/             Design, deployment, privacy, security, audit and evaluation reports
start.ps1         Starts everything on Windows
.env.example      Every backend setting
LICENSE           MIT licence
docs/PROJECT_GUIDE.md  Project rules, every command, status and decisions
```

## Run it locally

You need Python 3.12, Node 22, Docker and Ollama. The Flutter SDK is needed only for the mobile app.

**1. Settings.** Copy the example files and fill them in. Local Supabase values come from `npx supabase@latest status`.

```bash
cp .env.example .env
cp web/.env.example web/.env
```

**2. Install.**

```bash
python -m pip install -r backend/requirements-dev.txt
cd web && npm install
```

**3. Database and demo data.**

```bash
npx supabase@latest start
npx supabase@latest db reset
python backend/scripts/seed.py --with-logins
```

`--with-logins` works only on a local database. It gives these accounts passwords, and the development sign-in page has a button for each.

| Role | Email | Password |
|---|---|---|
| Admin | `admin@medimatch.test` | `Admin123!Safe` |
| Doctor | `doctor@medimatch.test` | `Doctor123!Safe` |
| Patient | `patient@medimatch.test` | `Patient123!Safe` |

**4. Models and search index.**

```bash
docker compose up -d mongo
ollama pull hf.co/gpustack/bge-m3-GGUF:Q8_0
ollama create medimatch -f backend/models/Modelfile
ollama pull qwen3-vl:4b-instruct-q4_K_M
python backend/scripts/reindex_all.py
```

**5. API and website**, in two terminals.

```bash
cd backend && python -m uvicorn app.main:app --reload --port 8000
cd web && npm run dev
```

The website runs at `http://localhost:5173` and the API docs at `http://localhost:8000/docs`.

On Windows, `start.bat` does steps 4 and 5 in one go, and also gives any partner doctor without one a weekly chamber plan. With `NGROK_DOMAIN` set in `.env`, it also serves the built site and the API on that public address.

**Mobile app.**

```bash
cd mobile
cp env.example.json env.json    # API_BASE_URL, SUPABASE_URL, SUPABASE_ANON_KEY
flutter pub get
flutter run --dart-define-from-file=env.json
```

To apply migrations to a hosted database, set `DATABASE_URL` and run `python backend/app/run_migrations.py`.

## Tests

```bash
cd backend && python -m pytest tests -q    # Needs local Supabase, and refuses any other host
cd web && npm test                         # Vitest
cd web && npx playwright test              # Browser tests on a mocked API
cd mobile && flutter test                  # Fake server, no backend needed
```

`make check` runs the backend lint, types, tests and dependency audit. GitHub Actions runs the backend and web checks on every push.

## Project rules

1. Supabase Postgres is the only source of truth. MongoDB is a search index.
2. Service-role keys and the MongoDB link stay on the backend, never in the web or mobile app.
3. Medi says what is most likely wrong for a doctor to confirm, never as certain, and never prescribes.
4. Emergency detection is rule-based and runs before the model.
5. Only approved doctors are shown as verified or can be booked. Directory listings Chikitsync has not checked are labelled "Not yet verified" and cannot be booked online.
6. Every table with user data has Row-Level Security. Clients only read; the API is the only writer.
7. No names, phone numbers or emails are sent to a model.

## Docs

- [docs/PROJECT_GUIDE.md](docs/PROJECT_GUIDE.md): every command, the status of each phase, and why each decision was made
- [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md): settings, migrations, Docker and scheduled jobs
- [docs/PRIVACY.md](docs/PRIVACY.md): what is stored and what leaves the server
- [docs/SECURITY_REPORT.md](docs/SECURITY_REPORT.md): security tests and known gaps
- [docs/EVAL_REPORT.md](docs/EVAL_REPORT.md) and [docs/CONVERSATION_EVAL.md](docs/CONVERSATION_EVAL.md): how well emergency detection, recommendations and conversations were measured to work
- [docs/AUDIT.md](docs/AUDIT.md): the backend audit before the fixes
- [docs/DESIGN.md](docs/DESIGN.md) and [docs/UI_PRINCIPLES.md](docs/UI_PRINCIPLES.md): web design rules
- [mobile/README.md](mobile/README.md): the mobile app

## Licence

Chikitsync is released under the [MIT licence](LICENSE). Copyright (c) 2026 Mohammad Ali Nabil.

The Anek fonts in `mobile/fonts/` and `web/public/fonts/` are by the Anek Project Authors and stay under the SIL Open Font License 1.1, included beside them as `OFL.txt`. The doctor directory and pharmacy catalogue are private data and are not part of this repository.
