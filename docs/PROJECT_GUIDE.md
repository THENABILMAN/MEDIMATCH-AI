# MediMatch AI Project Guide

## Project Summary
MediMatch AI is an AI-powered doctor recommendation and appointment booking platform designed to connect patients with verified medical specialists. Patients can describe symptoms naturally to an intelligent conversational assistant, which clarifies details safely and guides them to appropriate doctors. The system leverages hybrid semantic search with MongoDB and Supabase PostgreSQL to offer verified doctor comparisons, live scheduling, and seamless booking across web and mobile platforms.

---

## Technology Stack
- **Backend API**: FastAPI (Python 3.12+)
- **Database & Auth**: Supabase (PostgreSQL, Supabase Auth, Row-Level Security)
- **Vector Search**: MongoDB (doctors, and medical books)
- **AI Orchestration & LLM**: LangGraph, and a local Hugging Face model run by Ollama
- **Web Frontend**: React + TypeScript (Vite)
- **Mobile Frontend**: Flutter (Dart)

---

## Repository Layout
```text
MEDIMATCH-AI/
├── backend/
│   ├── app/
│   │   ├── core/           # Config, security, logging
│   │   ├── api/            # API routes and endpoints
│   │   ├── ai/             # Safety rules, LangGraph assistant, prompts, LLM client, privacy
│   │   ├── models/         # Enums
│   │   ├── schemas/        # Pydantic request and response models
│   │   ├── search/         # Embeddings, MongoDB vector search, sync, recommendations
│   │   ├── services/       # Business logic for each route group
│   │   ├── run_migrations.py # Applies and tracks SQL migrations
│   │   └── main.py         # Application entry point
│   ├── scripts/            # Seed, reindex, evals, purge, end-to-end check
│   ├── tests/              # Pytest test suite
│   ├── pyproject.toml      # Python dependencies and build config
│   ├── requirements.txt    # Pinned runtime dependencies
│   └── requirements-dev.txt # Pinned development dependencies
├── web/                    # React + TypeScript frontend (Vite)
├── mobile/                 # Flutter app for patients, doctors, assistants and the pharmacy
├── supabase/
│   └── migrations/         # Supabase SQL schema migrations and RLS policies
├── docs/                   # Design, deployment, privacy, audit, security and eval reports
├── .env.example            # Canonical environment variable reference
├── docs/PROJECT_GUIDE.md   # Project rules, commands, status and decisions
├── LICENSE                 # MIT licence
└── README.md               # Developer onboarding and runbook
```

---

## Non-Negotiable Rules
1. **Source of Truth**: Supabase Postgres is the single source of truth. MongoDB is exclusively a search index; always re-fetch current doctor records directly from Supabase before returning results to clients.
2. **Secret Isolation**: Never expose service-role keys or MongoDB links to any frontend (Web or Mobile). All credentials must be kept strictly on the backend and loaded via environment variables.
3. **Medical Safety**: The assistant works out what is most likely wrong by talking, says it as "most likely" for a doctor to confirm, and never as certain. It never prescribes.
4. **Deterministic Emergency Triage**: Emergency detection must be rule-based (deterministic keyword and regex checks backed by comprehensive tests), never delegated solely to an LLM.
5. **Doctor Verification Enforcement**: Only doctors with `verification_status = 'approved'` may ever be recommended or searchable by patients. A doctor listed from the public directory (`listing_source = 'directory'`) has not been checked by MediMatch, so patients always see it labelled "Not yet verified", with no online booking. Never present one as verified, and never fill an unknown fee, experience or city with a guess.
6. **Row-Level Security (RLS)**: Every table containing user data must have RLS enabled with strict least-privilege policies.
7. **Privacy Preservation**: Minimize personal data sent to LLM/embedding providers; never send patient names, phone numbers, email addresses, or identifying credentials.
8. **Defense in Depth**: Every route enforces auth and role checks, and RLS guards the same data. Rely on neither alone. Clients never write directly: the API is the only writer.
9. **Model Writes the Conversation**: The model assesses and writes every normal reply in the patient's language. The rule-checked emergency and crisis messages always run first. When to stop asking and search is decided in Python.
10. **Honest About Being an AI**: The assistant never claims feelings, a body or a human life. Warmth comes from attention and language. It may be witty and chatty, and it is never a therapist.

---

## Conventions
- **Code Quality**: Strict Python type hints everywhere, Pydantic v2 models for data validation and configuration (`pydantic-settings`).
- **Formatting & Linting**: Ruff for linting and code formatting; follow PEP 8 standards.
- **Testing**: Write unit and integration tests with `pytest`. Ensure high test coverage for safety rules and authorization checks before committing.
- **Git Commits**: Small, atomic commits with clear imperative messages (e.g., `feat: add rule-based emergency triage`, `fix: enforce approved status in search query`).
- **Folder Names**: Lowercase with underscores (`snake_case`) for Python packages/modules; `kebab-case` for docs and non-code folders.

---

## Commands

### Backend
Every Python command runs in the `medi` conda environment (Python 3.12). Activate it first with `conda activate medi`.

```bash
# Install dependencies into medi
python -m pip install -r backend/requirements-dev.txt   # requirements.txt is runtime only

# Start local Supabase (needs Docker), or rebuild it from zero
npx supabase@latest start
npx supabase@latest db reset

# Apply pending migrations to DATABASE_URL. A database with no history needs --baseline once
python backend/app/run_migrations.py

# Seed demo data. --with-logins sets demo passwords and only works on a local database
python backend/scripts/seed.py --with-logins

# Run development server
cd backend && python -m uvicorn app.main:app --reload --port 8000

# Run interactive AI symptom assistant terminal CLI
python backend/scripts/chat_cli.py

# Vector database and local models, once
docker compose up -d mongo
ollama pull hf.co/gpustack/bge-m3-GGUF:Q8_0
ollama create medimatch -f backend/models/Modelfile
ollama pull qwen3-vl:4b-instruct-q4_K_M   # Reads prescription photos

# Rebuild the vector index, or only retry failed doctors
python backend/scripts/reindex_all.py
python backend/scripts/reindex_all.py --unsynced

# Erase chats past the retention period. Run daily
python backend/scripts/purge_expired.py

# Charge this month's doctor subscriptions. Run daily, each month is charged once
python backend/scripts/bill_subscriptions.py

# Make 1,000 directory doctors bookable partners with fees and weekly chamber plans, or undo it
python backend/scripts/make_partner_doctors.py --dry-run
python backend/scripts/make_partner_doctors.py
python backend/scripts/make_partner_doctors.py --top-up   # A weekly plan for any partner without one. start.ps1 runs it
python backend/scripts/make_partner_doctors.py --undo

# Collect the pharmacy's product names and prices into "pharmacy db/", which is never committed, then import them
python backend/scripts/fetch_pharmacy_catalog.py
python backend/scripts/import_pharmacy.py --dry-run
python backend/scripts/import_pharmacy.py --file lazzpharma_data/products.csv   # The owner's full list, also never committed
python backend/scripts/import_pharmacy.py --staff someone@gmail.com   # Also invites who runs the pharmacy

# Import the owner's doctor directory from "doctor db/", which is private and never committed
python backend/scripts/import_directory.py --dry-run
python backend/scripts/import_directory.py

# Run all tests. They use local Supabase only and refuse any other host
cd backend && python -m pytest tests -q

# Run tests that need no database
cd backend && python -m pytest tests -q -m "not integration"

# Evaluations. These call real services, so they are opt-in
python backend/scripts/eval_recommendations.py

# Whole journey against a running local API, with real MongoDB and LLM
python backend/scripts/e2e_check.py --api http://127.0.0.1:8010

# Lint, format and types
ruff check backend/
ruff format backend/
cd backend && mypy app
```

### Mobile
```bash
cd mobile
cp env.example.json env.json   # API_BASE_URL, SUPABASE_URL, SUPABASE_ANON_KEY
flutter pub get
flutter run --dart-define-from-file=env.json
flutter build apk --release --dart-define-from-file=env.json
flutter analyze
flutter test                   # Fake server, no backend needed
```

### Web
```bash
cd web
npm install
npm run dev
npm run build
npm test                 # Vitest
npx playwright test      # Mocked API. Writes web/screenshots/after/
```

---

## Current Status

- [x] **Phase 1: Foundation, Database Architecture & Security**
  - Supabase schema migrations: `profiles`, `specialties`, `doctor_profiles`, `doctor_specialties`, `availability_slots`, `appointments`, `conversations`, `messages`, `patient_symptom_sessions`, `audit_logs`
  - Trigger on `auth.users` creating `profiles` row with role default `patient` and admin escalation prevention
  - Row-Level Security (RLS) policies on every table with least-privilege access
  - FastAPI JWT verification, `get_current_user`, and `require_role(...)` dependencies
  - Endpoints: `GET /health`, `POST /auth/register-patient`, `POST /auth/register-doctor`, `POST /auth/login`, `GET /me`, `PATCH /me`
  - 14/14 automated tests passing (RBAC, unauthenticated 401, role-escalation prevention, PostgreSQL RLS isolation)
- [x] **Phase 2: Doctor Profiles, Admin Verification & Public Search**
  - Migration `00003_doctor_credentials_and_storage.sql`: `doctor_credentials` table, RLS, and private Supabase storage bucket `doctor-credentials`
  - Doctor endpoints (`/doctors/me/profile`, `/doctors/me/credentials`) with automatic status reset to `pending` upon material profile edits
  - Admin endpoints (`/admin/doctors?status=pending`, `/admin/doctors/{id}/approve`, `/reject`, `/suspend` with reason tracking)
  - Paginated admin audit logs (`/admin/audit-logs`) and full CRUD for medical specialties (`/admin/specialties`)
  - Anonymous-safe public search (`GET /doctors/search`, `GET /doctors/{id}`) enforcing `verification_status = 'approved'` and sanitizing private fields
  - Lifecycle event hooks in `app/services/doctor_events.py` (`on_doctor_approved`, `on_doctor_updated`, `on_doctor_suspended`)
  - Deterministic seed script (`backend/scripts/seed.py`) with 3 specialties, 10 Bangladesh demo doctors, and 3 test accounts
  - 31/31 automated tests passing across RBAC, public search filters, admin approvals, and RLS
- [x] **Phase 3: Safety Guardrails & AI Symptom Assistant**
  - Externalized rule-based emergency detection in `backend/app/ai/data/emergency_patterns.json` covering 6 clinical categories in English, Bengali script, and transliterated Banglish
  - Deterministic safety triage node short-circuiting the graph immediately on emergency detection, returning a 999 escalation alert with zero doctor recommendations
  - Output guard sanitizing any unauthorized diagnosis claims or drug prescription phrasing from LLM responses
  - PII redaction layer (`privacy.py`) masking patient names, phone numbers (BD + international), and emails before submitting prompts to external LLMs
  - LangGraph conversational workflow (`graph.py`) with typed state, single-question follow-ups bounded at max 3 rounds, and verified DB specialty mapping with General Medicine fallback
  - Assistant progress is saved in `conversations.graph_state`, so it survives restarts, works across workers and is erased with the conversation
  - Patient chat API (`POST /chat/conversations`, `POST /chat/conversations/{id}/messages`, `GET /chat/conversations/{id}`) enforcing strict patient ownership and mandatory medical disclaimer
  - Interactive terminal CLI (`backend/scripts/chat_cli.py`) for live triage testing
  - 101/101 automated tests passing across the repository (including 32 emergency test cases, 21 non-emergency test cases, output guard tests, workflow scripted tests, and patient isolation tests)
- [x] **Phase 4: Hybrid Search & Appointment Booking Engine**
  - Migration `00004_doctor_sync_status.sql` adding `sync_status` and `last_synced_at` columns
  - Embedding provider abstraction (`BaseEmbeddingProvider`) implementing Pinecone Inference API (`llama-text-embed-v2`, 1024-dim, cosine metric) and deterministic `FakeEmbeddingProvider` for unit tests
  - Script `backend/scripts/setup_pinecone_index.py` verifying and setting up serverless Pinecone index
  - Doctor document builder (`builder.py`) indexing specialties, bio, qualifications, and city while strictly omitting PII, names, and fees
  - Vector sync pipeline (`sync.py`) wired into lifecycle hooks (`on_doctor_approved`, `on_doctor_updated`, `on_doctor_suspended`, `on_doctor_rejected`)
  - Full idempotent reindex script (`reindex_all.py`) synchronizing all approved doctors
  - Hybrid recommendation engine (`recommend.py`) combining Pinecone semantic vector similarity with Supabase verification, budget limits, and future availability slots, with transparent multi-factor scoring and graceful SQL fallback
  - Direct recommendation endpoint `POST /recommendations` (and `/api/v1/recommendations`) and automatic recommendation cards formatted into chat consultation responses
  - Evaluation benchmark (`eval_recommendations.py`): that first version scored 100% only because it passed the answer in. See `docs/EVAL_REPORT.md`
  - 112/112 automated tests passing across the repository
- [x] **Phase 5: Appointments Engine & Web Application**
  - **Part A (Backend Appointments & Concurrency)**:
    - Migration `00005_appointments_concurrency.sql`: `btree_gist` slot overlap exclusion constraint `no_overlapping_slots`, partial unique constraint `idx_appointments_slot_booked`, and atomic stored procedure `book_appointment_atomic` with pessimistic row locking
    - Doctor slot endpoints (`POST /doctors/me/slots`, `GET /doctors/me/slots`, `DELETE /doctors/me/slots/{id}`, `GET /doctors/{id}/slots`) with overlap check and minimum 15-minute duration validation
    - Appointment endpoints (`POST /appointments`, `GET /appointments/me`, `POST /appointments/{id}/cancel`, `POST /appointments/{id}/complete`)
    - Audit log recording for appointment cancellations with reason tracking
    - 121/121 automated backend tests passing across the repository, including 20-thread simultaneous booking race condition test
  - **Part B (React + TypeScript Web Application)**:
    - Initialized React 19 + TypeScript + Vite 8 in `web/` with Tailwind CSS v4, Lucide icons, TanStack React Query, and Supabase JS Client using strictly public `anon` credentials
    - Authentication system with role selection (Patient / Doctor), role-based route protection (`ProtectedRoute`), fast demo-account login helpers, and session management
    - Patient Portal: AI Symptom Chat with persistent medical disclaimer, prominent red emergency escalation with 999 hotline CTA, live doctor recommendation cards with clinical match scores, specialist directory search with multi-filters, doctor detail page with live slot picker, and "My Appointments" with slot-freeing cancellations
    - Doctor Portal: Clinical profile management with specialty selector, BMDC/diploma credential document uploads, verification status badge, availability slot manager (with 15-min and overlap safeguards), and appointment management (complete / cancel)
    - Admin Dashboard: Doctor verification queue with credential preview and approve/reject/suspend actions, medical specialties CRUD, and real-time paginated audit logs table
    - Comprehensive test coverage: 8/8 Vitest + React Testing Library component tests passing (auth guards, booking flow, chat component) and Playwright E2E spec (`patient-flow.spec.ts`)
- [x] **Phase 5b: Web UI Rebuild**
  - Design system in `docs/DESIGN.md`, tokens in `web/src/styles/tokens.css`, rules in `docs/UI_PRINCIPLES.md`
  - Primitives on Radix with cva in `web/src/components/ui/`, domain components in `web/src/components/domain/`; all copy in `web/src/locales/en.json`
  - Patient, doctor and admin portals rebuilt, with URL-synced state and designed loading, empty and error states
  - Backend additions: credential links, verification history, admin patients, consent, chat history erasure, patient anonymization; migrations `00006` and `00007`
  - Tests: 44 Vitest, 95 Playwright on a mocked API covering every screen at 3 sizes with axe, keyboard paths, offline and slow network, and critical journeys
- [x] **Phase 5c: Backend Audit and Hardening**
  - `docs/AUDIT.md` records the state before, `docs/SECURITY_REPORT.md` after, and `docs/EVAL_REPORT.md` what was measured
  - Tests run on local Supabase only
  - Emergency detection is rules plus the model, which can only add alerts. The model writes normal replies
  - All 14 migrations are applied to the live project, and vector search is on with 7 approved doctors indexed
- [x] **Phase 5d: Web Redesign**
  - `docs/UI_AUDIT.md` records the state before, `docs/UI_REVIEW.md` the review, and `docs/DESIGN.md` the system
  - Teal and violet tokens on a light palette, Instrument Sans and Source Serif. All photographs are gone, and the Imagery section of `docs/DESIGN.md` keeps them out
  - The home page is a split stage: `ProductStage` plays the chat on scroll with live doctors and holds no inputs or buttons. The one real message box sends a first message to the chat
  - Language switch added. Most of the interface is still English, because Bangla copy needs a reviewer
  - Tests: 44 Vitest and 97 Playwright passing on a mocked API
  - The assistant runs on Groq and was tried in real English, Bangla and Banglish conversations. The full emergency evaluation was measured on the earlier model. A spot check on Groq flagged 12 of 14 emergencies and 0 of 8 ordinary messages
- [x] **Phase 5h: Doctor Directory**
  - 7,537 doctors from the owner's directory (`doctor db/`, kept out of git) are on the live project, and every dummy doctor and its account is gone
  - Migration `00015` lets a listing exist without an account: `listing_source`, `listed_name`, `source_url`, `bmdc_number`, `designation`, `specialty_text`, and fee, experience and city that can be unknown
  - `backend/scripts/directory_rules.py` maps 2,846 free-text specialties onto 28 specialties and finds a city in the workplace text for 80% of doctors. A clinician should review the rules. 51 listings with no fitting specialty, such as homeopaths, are never suggested
  - Directory doctors are labelled "Not yet verified" and show "Contact the hospital to book". Phone numbers are stripped from workplace text
  - Search filters specialty and city inside the database and Pinecone, so it stays correct at this size. "Chittagong" and "Chattogram" find the same doctors
  - New writer and analysis prompts: the model may only state what the conversation or the turn notes say, and is told exactly how each listed doctor can be reached
  - 1120 backend tests pass on local Supabase, 54 Vitest and 130 Playwright on a mocked API
- [x] **Phase 5g: Business Model**
  - Free for patients, paid by doctors. Each doctor chooses a fee per completed appointment or a monthly subscription
  - Migration `00014` adds `billing_settings`, `doctor_billing_plans` and `billing_charges`. It is applied to the live project
  - Prices are unset, so nothing is charged. An admin sets them at `/admin/billing`. This records what is owed: no money moves through the app
  - Routes: `GET /billing/pricing`, `GET /billing/me`, `PUT /billing/me/plan`, and `/admin/billing/pricing` and `/admin/billing/charges`. Web: `/for-doctors`, `/doctor/billing`, `/admin/billing`
  - The hospitals plan and go-to-market steps stay off the site, on the owner's decision
  - All 1066 backend tests pass on local Supabase, the first full run since Phase 5e. 53 Vitest and 128 Playwright pass on a mocked API
- [x] **Phase 5f: Landing Page Design System**
  - The whole web app follows the landing page design skill: Manrope only, named text styles, the fixed spacing table, Tailwind radii, Phosphor icons, one motion curve, sentence case and no hyphens in copy. `web/tests/design-rules.test.ts` enforces this
  - The home page was rebuilt: hero, problem, benefits, tagline reveal, how it works, live doctor register, FAQ with schema, risk reversal, final CTA, footer
  - Floating translucent navigation, full height mobile menu, `/privacy` and `/terms`. The legal wording needs a lawyer's review
  - Black and white palette, pill buttons and a white hero card. See `design-system/source/report.md`
- [x] **Phase 5e: Assistant Personality and Routing**
  - Each turn is a hidden analysis, Python decisions in `backend/app/ai/routing.py`, then a reply written from `backend/app/ai/prompts/persona.md`
  - One question at a time with no fixed cap, a soft limit of 12, and stopping once the top specialty is clearly ahead, urgency is known and the city is known
  - Ambiguous phrases such as "broken heart" get a clarifying question before routing. A physical answer about the chest gets the fixed alert
  - Psychiatry, Clinical Psychology and Counselling added in migration `00013`, applied to the live project on 2026-11-06. No approved provider exists for them there yet, so those patients are told none were found
  - Self-harm has its own fixed message in `prompts/safety_messages.yaml`. It needs review by a mental-health professional and a native Bangla speaker. `CRISIS_HELPLINES` is empty until the owner verifies numbers
  - API changes are additive: `chips` and `safety_kind`. The web shows the assistant's chips, a calm `CrisisNotice` for self-harm, and "Show me doctors now"
  - `docs/CONVERSATION_EVAL.md` is incomplete: 2 of 45 scenarios ran before the Groq daily limit stopped it. Rules plus model recall on unseen phrases has not been measured
- [x] **Phase 5i: bKash and Nagad Payments**
  - Migrations `00016` and `00017`: appointments wait in `pending_payment` while the patient pays a 10% deposit, a `payments` table holds every transaction ID, and locked functions handle booking, paying, checking, cancelling and refunds
  - Money is sent by hand to `PAYMENT_NUMBER` and an admin checks each transaction ID. A time is held 30 minutes for the deposit. A patient who cancels a confirmed visit gets 50% of the deposit back within 24 hours; a doctor's or admin's cancellation returns all of it
  - Doctors pay what they owe the same way. Prices were set to ৳50 per completed appointment or ৳1,500 a month
  - `listing_source = 'partner'`: doctors without an account who show as verified and can be booked. `backend/scripts/make_partner_doctors.py` makes 1,000 of them with fees and experience from their job title and weekly chamber times, and can undo it
  - Routes: `GET /billing/payment-info`, `POST /appointments/{id}/payment`, `GET|POST /billing/me/payments`, `GET /admin/payments`, `POST /admin/payments/{id}/verify|reject|refund`. Web: `/appointments/{id}/pay`, `/admin/payments`, a pay form on `/doctor/billing`. Mobile: the deposit screen and payment state on appointments
  - 939 backend tests on local Supabase, 66 Vitest, 131 Playwright and 19 Flutter tests pass
- [x] **Phase 5j: Patient Records**
  - Migration `00018`: `medical_records` (diagnosis, medicines, tests, advice, follow up), `medical_record_notes` (the doctor's private note, in its own table so no patient policy can reach it), `test_reports` and the private `test-reports` bucket
  - A doctor writes only for a patient with a booked or completed visit with them, and the database trigger refuses anything else. An unpaid hold is not a visit
  - Drafts are invisible to the patient. A sent record never changes or disappears; a mistake is fixed by a correction that replaces it, once
  - Patients open records (which marks them read), print or save them as PDF on the web, and upload photos or PDFs of test results. The doctor sees new reports flagged
  - Routes: `POST /records`, `PUT|DELETE /records/{id}`, `POST /records/{id}/send|correct|reports`, `GET /records/me`, `GET /records/me/unread`, `GET /records/{id}`, `GET /records/reports/{id}/url`, `GET /doctors/me/patients`, `GET /doctors/me/patients/{id}`. Web: `/records`, `/records/:id`, `/doctor/patients`, `/doctor/patients/:id`, `/doctor/records/new`, `/doctor/records/:id`. Mobile: a Records tab for patients with an unread badge and camera upload, a Patients tab and record editor for doctors
  - Partner and directory doctors have no account, so only registered doctors can write records
  - 967 backend tests on local Supabase, 72 Vitest, 152 Playwright and 23 Flutter tests pass
- [x] **Phase 5k: Serial Numbers Instead of Time Slots**
  - Migrations `00019` (`no_show` status) and `00020`: `chamber_schedules` (one sitting a weekday: opening time, most serials, minutes a patient), `chamber_closures`, and appointments gain `visit_date`, `serial_no` and `session_start`. `availability_slots` and `slot_id` are gone; old appointments became serials in time order
  - `book_serial_atomic` locks the day's sitting, so 20 patients booking at once get serials 1 to 20. A serial is never given twice, even after a cancellation. One serial a patient a doctor a day, up to 14 days ahead, until the chamber opens or the day is full
  - `scheduled_start` is now the estimated turn (opening plus the patients ahead), so cancelling and the rest keep working. Cancelling is allowed until the chamber opens; seeing a patient or marking that they did not come, once it has. A patient who did not come keeps no refund. Closing a date cancels its serials with full refunds
  - "Now serving" is the lowest confirmed serial not yet seen on today's chamber, worked out on each read
  - Routes: `GET|PUT /doctors/me/schedule`, `GET|POST /doctors/me/closures`, `DELETE /doctors/me/closures/{date}`, `GET /doctors/{id}/days`, `POST /appointments` with `doctor_id` and `visit_date`, `POST /appointments/{id}/no-show`. Web: day picker with serial and estimated turn, Chamber days page, the doctor's day list in serial order. Mobile the same
  - Partner doctors sit three days a week from 4:00 PM with 20 to 40 serials by seniority; `make_partner_doctors.py --top-up` gives any partner without one its plan
  - 981 backend tests on local Supabase, 75 Vitest, 153 Playwright and 27 Flutter tests pass
- [x] **Phase 5l: Chamber Assistants and Chat**
  - Migrations `00021` (`assistant` role) and `00022`: `doctor_assistants` (invites by Gmail), `chamber_days` (the doctor's status, back time, delay and note for a day, and the last serial given), `appointments.queue_position`, `desk_threads` and `desk_messages`, with RLS. `move_in_queue` and `move_to_day` are locked functions for the service role only
  - A doctor adds assistants by Gmail. The invite is claimed at the next sign in: a new account, or one with no patient history, becomes an assistant. One assistant can serve several doctors, and a doctor can have several
  - Assistants run the day: set the doctor in the chamber, on a break, away or finished, with a return time, a delay and a note; move a serial up, down or to the end; move it to another day with its deposit; mark seen or not coming; cancel with a full refund; close a day. They never see records or payments
  - Serial numbers never change. The call order and turns are worked out on each read, and waiting patients get a notice in their chat on every change
  - Patients message the chamber of a doctor they have a serial with; the assistant answers and the doctor reads. Chats refresh every few seconds. Partner and directory doctors have no account, so they have no chat
  - Routes: `GET|POST /doctors/me/assistants`, `DELETE /doctors/me/assistants/{id}`, `POST /assistant/claim`, `GET /assistant/doctors`, `/chamber/{doctor_id}/days/{day}` and `/status`, `/chamber/{doctor_id}/serial-days|closures`, `POST /chamber/appointments/{id}/move|reschedule|complete|no-show|cancel`, `/desk/threads`, `/desk/unread`, `/desk/inbox/{doctor_id}`, `/desk/threads/{id}/messages`. Web: `/doctor/assistants`, `/doctor/messages`, `/assistant`, `/assistant/days`, `/assistant/messages`, `/messages`. Mobile: an assistant app with Today, Days and Messages, and the chamber status and chat on a patient's visits
  - 1006 backend tests on local Supabase, 84 Vitest, 171 Playwright and 32 Flutter tests pass
- [x] **Phase 5m: Medicines From a Prescription**
  - Migrations `00024` (`pharmacy` role) and `00025`: `pharmacies`, `pharmacy_staff` (invites by Gmail), `pharmacy_medicines`, `prescriptions`, `cart_items`, `medicine_orders`, `medicine_order_items` and the private `prescriptions` bucket, with RLS. `find_medicines`, `place_medicine_order` and `step_medicine_order` are for the service role only
  - A patient uploads a prescription photo or opens a record a MediMatch doctor sent. `qwen3-vl:4b` reads the lines on our own computer, then Python rules in `medicine_rules.py` match them to the pharmacy's products and work out quantities. Only an exact name, strength and form is preselected; anything else the patient must choose, and an unclear dose gives no quantity
  - The patient changes quantities and brands (same generic, strength and form only), removes or adds medicines, gives an address, and pays cash on delivery or by bKash or Nagad. An order needs a prescription, and its total must match what the patient saw
  - The pharmacy compares the photo with the order, then accepts, packs, sends and delivers, or turns it down with a reason. A paid order that stops is listed until its refund is recorded
  - Lazz Pharma is the first pharmacy: 10,538 medicines with names, makers and prices only, no pictures, logo or descriptions. Cosmetics and food are left out, and a shop label such as "food supplement" never makes two products the same medicine. Patients are told the project is not connected to the real shop. The owner runs it
  - Routes: `/prescriptions`, `/medicines`, `/cart`, `/orders`, `/pharmacy/...`, `/admin/pharmacies`. Web: `/medicines`, `/medicines/prescriptions/:id`, `/medicines/records/:id`, `/medicines/cart`, `/medicines/checkout`, `/medicines/orders/:id`, `/pharmacy`, `/pharmacy/orders/:id`, `/pharmacy/medicines`, `/pharmacy/settings`, `/admin/pharmacies`. Both migrations and the medicines are on the live project
  - Mobile: patients get a Medicines tab, with Account moved to a button at the top of each tab, and can order from a doctor's record. Whoever runs the pharmacy gets their own app: orders with a waiting count, medicines and prices, and the shop's details. Tried with the real reader and a local database in a phone-sized browser, from photo to delivered. Not yet tried on a real phone's camera
  - One option a line is recommended, by rules: the written brand, or the cheapest brand in stock with the written generic, strength and form, or a clearly closest name marked "Closest match". When it would be a guess, nothing is recommended
  - The reader was tried on three pages in handwriting fonts: 5 of 6 medicines matched exactly and the sixth was left for the patient to choose. On one real doctor's page, a small photo, all 6 lines were found: 4 offered the right product first, one only in another strength and one not at all. Nothing was chosen for the patient, and no timing could be read. Small photos are enlarged for the reader, and its prompt has no example timings because the model copied them
  - 1106 backend tests on local Supabase, 93 Vitest, 213 Playwright and 55 Flutter tests pass
- [x] **Phase 5o: One Page Checkout**
  - Built to work like the checkout on the pharmacy's own website, with our colours and logo. Migration `00026` adds a second delivery fee, `pharmacy_coupons`, and on each order its region, district, area, monthly flag and discount. It is applied to the live project, with delivery at ৳80 in Dhaka City and ৳120 elsewhere
  - Web: `/medicines/cart` is the whole order on one page: medicines with quantities, coupon, monthly box, live summary, delivery details, prescription and payment. `/medicines/checkout` leads there. Mobile keeps two screens, cart then checkout
  - The region sets the delivery fee: one for Dhaka City, one for everywhere else. The pharmacy sets both, and makes coupons on the website only. A patient can use a coupon once
  - A monthly order is a reminder after 30 days that refills the cart. Nothing is ordered without the patient
  - Places are in `backend/app/data/delivery_areas.json`: 9 regions, 64 districts and the areas of Dhaka, written by us. Elsewhere the patient types the area
  - Routes: `GET /medicines/delivery-areas`, `POST /cart/coupon`, `POST /orders/{id}/repeat|stop-monthly`, `GET|POST /pharmacy/coupons`, `DELETE /pharmacy/coupons/{id}`
  - 1129 backend tests on local Supabase, 101 Vitest, 230 Playwright and 65 Flutter tests pass. Both apps were walked through against a local backend, on the web as far as a placed order
- [x] **Phase 5n: Chikitsync Rebrand**
  - New name, logo and nakshi kantha look on the whole website and the mobile app. Rules in `docs/DESIGN.md`
  - The stitching shows real state: petals for what Medi knows, a thread through the chamber's queue, the patient's serial, and an order's steps. Web code in `web/src/stitch`, mobile in `mobile/lib/stitch`
  - The chat API returns `notes`, what the assistant has understood so far, and patients can check it on both
  - 96 Vitest, 227 Playwright and 61 Flutter tests pass on mocked APIs, and the Android app builds. Not yet tried on a real phone or with the real assistant
- [ ] **Phase 6: Mobile App & Production Deployment**
  - [x] Flutter app in `mobile/` (Flutter 3.50, `material_ui`): patients chat with Medi, see emergency and crisis alerts, find doctors, book, and manage appointments; doctors manage appointments, open times and their practice profile. Admins use the web
  - [x] Same API and Supabase sign-in as the web app, same design as the web, Chikitsync launcher icon. Directory doctors show "Not yet verified" and cannot be booked
  - [x] 15 Flutter tests on a fake server. Walked through in a phone-sized browser against local Supabase, the backend, the local model and MongoDB: sign in, a 5-turn chat ending in a migraine assessment and Neurology doctors, the 999 alert, search, booking, and the doctor's appointments, availability and practice tabs
  - [ ] Credential upload and billing are on the web only
  - [ ] Production deployment

---

## Decisions Log
- **2026-12-16**: On the owner's instruction, ordering works like the pharmacy's own checkout page. An order still needs a prescription, although theirs does not. The database works out the fee, discount and total again and refuses an order that differs from what the patient saw.
- **2026-12-16**: "Every month" reminds and never orders by itself, because the patient confirms every medicine. A small order during the month does not cancel the reminder. Any order after the month is up does.
- **2026-12-16**: The owner renamed the product Chikitsync (চিকিৎসিঙ্ক, chikitsa + sync) and replaced the black and white look with nakshi kantha: indigo, gold thread and the Anek fonts. Internal names such as the database, the local model and the Android app ID stay `medimatch`.
- **2026-12-16**: On the owner's instruction, patients order medicines from a prescription photo, with Lazz Pharma as the first pharmacy. The AI only reads the page. It never suggests or changes a medicine, the patient confirms every line, and the pharmacy checks the photo before accepting, so rule 3 still holds.
- **2026-12-16**: On the owner's instruction, the app recommends one option for each prescribed medicine. Plain rules choose it, not the model, because the model invents medicines. It is never selected for the patient unless it is an exact match.
- **2026-12-16**: Which product a line means is decided by rules, not the model, because the model's own "is this clear" answer was always the same. `qwen3-vl:4b` was chosen over the chat model by test, because the chat model lost names and durations.
- **2026-12-16**: One pharmacy an order, and the order keeps its own names and prices, so a later price change never rewrites what was bought. A transaction ID cannot pay for both an order and a visit.
- **2026-12-16**: The pharmacy sees the prescription, name, phone and address of its own orders only. A Gmail with patient history cannot run a pharmacy, as with chamber assistants.
- **2026-12-11**: The database is about 300 ms away, so the API remembers a checked sign-in for up to a minute and a profile for 15 seconds, forgetting the profile on any role or profile change. Requests share one connection pool, independent reads run together, and read paths free expired deposit holds at most every 30 seconds. Tests turn all of this off.
- **2026-12-11**: Closing a patient account now also removes its Google link (migration `00023`). Before, the Gmail stayed linked to the banned account, so signing in with it again failed with "User is banned" and the address stayed stored. The Gmail can now make a new, empty account.
- **2026-12-11**: On the owner's instruction, doctors add chamber assistants by Gmail. Assistants never see medical records or payments, because running the queue does not need them. A Gmail that already has patient history cannot become an assistant, so one account never mixes the two.
- **2026-12-11**: Moving a patient changes the call order, never the serial number. A serial moved to another day takes a new number there, and its old number is not given again. Waiting patients are told by a notice in their chamber chat.
- **2026-12-11**: The doctor can read every chamber chat but does not write in it; the assistant answers. Chats refresh by polling every few seconds, so the project needs nothing extra running.
- **2026-12-09**: On the owner's instruction, every doctor gives serial numbers from a chamber opening time, as chambers in Bangladesh do, instead of time slots. Partner doctors open at 4:00 PM. Each doctor sets their own days, opening time, most serials and minutes a patient.
- **2026-12-09**: A cancelled or expired serial is not given again, so the number a patient was told never moves to someone else. The turn time shown is an estimate and is labelled so.
- **2026-12-09**: Windows can reserve the local Supabase ports after WSL restarts. `net stop winnat` then `net start winnat` in an administrator terminal frees them.
- **2026-12-02**: Doctors write prescriptions, tests and advice for their own patients, and rule 3 still binds only the assistant. A doctor's private note lives in its own table rather than a column, because RLS cannot hide one column from a row the patient may read.
- **2026-12-02**: Sent records are locked by a trigger, which lets through only changes cascading from a deleted account or visit. Corrections are new records that point at the one they replace, so what a patient was told is never rewritten.
- **2026-11-30**: On the owner's instruction, 1,000 directory doctors become `partner` listings that show as verified and can be booked, with fees and missing experience made up from their job title. This overrides rule 5 for those doctors only, for the university project. The other 6,537 stay "Not yet verified".
- **2026-11-30**: Payments are checked by hand because bKash and Nagad give no API here. A transaction ID can be used once across every payment, and nobody can check their own. Patients cannot cancel while a payment is being checked, so money is never in flight for a cancelled visit.
- **2026-11-30**: An unpaid hold is released whenever someone books or looks at open times, rather than by a scheduled job, so the project needs nothing extra running.
- **2026-11-30**: Built the mobile app in Flutter with no state library: a `ChangeNotifier` for sign-in and `FutureBuilder` screens, so it stays easy to explain. Settings come from `env.json` through `--dart-define-from-file`, never from code.
- **2026-11-24**: On the owner's instruction, replaced Pinecone with MongoDB vector search and Groq with a small local Hugging Face model. The entries below about Groq, Pinecone, routing, `STRICT_SAFETY` and the output guard describe earlier versions.
- **2026-11-24**: The assistant now talks and asks until it is sure what is wrong (confidence 80 after at least 3 questions, at most 8), then asks the city and shows doctors. It names the likely condition for a doctor to confirm. Rule-based 999 and self-harm messages stay.
- **2026-11-24**: Models were chosen by test on an RTX 4050 6 GB. MedGemma 1.5 4B printed its reasoning and took over 50 seconds. Qwen 3.5 4B reasoned well but its Bangla was poor and it invented doctors. Gemma 4 E4B got all 3 scripted patients right in English, Banglish and Bangla in 5 to 8 seconds.
- **2026-11-24**: Medical books go in the `medical_books` MongoDB collection as `{text, source, embedding}`, embedded with the same `bge-m3` model. With no books the assistant uses its own knowledge.
- **2026-11-23**: This is a university project that will not launch, so on the owner's instruction the assistant favours speed and personality. `STRICT_SAFETY` is off by default: no output guard, no rewrite, no model-added physical alert. Kept because they cost no time: the instant rule-based 999 alert and the self-harm message. Tests run with it on.
- **2026-11-23**: Groq limits each model separately (8,000 tokens a minute each). `qwen/qwen3.8-27b` without reasoning does the analysis, `openai/gpt-oss-120b` writes, `openai/gpt-oss-20b` is the spare, and a rate-limited call moves to the next model at once. Before this, 10 of 11 benchmark messages failed with 429.
- **2026-11-23**: Doctors already on screen are not searched again unless the specialty, city or budget changes or the patient asks, so the assistant chats instead.
- **2026-11-13**: Imported the owner's doctor directory and removed every dummy doctor, on the owner's instruction. Directory doctors are labelled "Not yet verified" with no online booking, on the owner's choice, because MediMatch has not checked them. A city that cannot be found in the listing stays unknown, so the doctor appears only when the patient says any city is fine.
- **2026-11-13**: The shortlist may include doctors without booking times when they are directory listings. A doctor who joined MediMatch still needs an open time to be suggested.
- **2026-11-13**: Specialty search prefers an exact name, because "ENT" is also inside "Gastroenterology" and "Dentistry". A duplicate specialty name is refused with 409 rather than crashing.
- **2026-11-06**: "Show me doctors now" is never offered after an alert or in a conversation that touched self-harm, so the app does not push a search at someone in crisis. The patient can still ask in words.
- **2026-11-06**: Form errors clear as they are corrected (`mode: 'onTouched'`). Clearing on blur moved the submit button under the click, and the click was lost.
- **2026-11-06**: Booking fees are charged when an appointment is completed, because booking has no confirmed step. A database trigger does it, so no path can skip it, and an appointment is charged once. Cancelled appointments cost nothing.
- **2026-11-06**: Choosing the subscription charges the current month at once, in full, so a doctor cannot leave the booking fee mid-month and pay nothing until the next run. Only approved doctors are charged a subscription. Not paying does not delist a doctor.
- **2026-11-06**: A charge keeps its amount, so a price change never rewrites what is owed. Marking a charge paid or waived cannot be undone in the app.
- **2026-11-06**: Replaced teal and violet with black and white on a grey page, pill buttons and a white hero card, on the owner's instruction. Colours were sampled from an image of the MyDNA concept by Levi Wilson, because it is not a live site. Its art is not used. Violet stays on AI content, sampled from that art, and red stays for emergencies.
- **2026-11-06**: Adopted the landing page design skill for all web UI on the owner's instruction. It replaces Instrument Sans and Source Serif with Manrope, Lucide with Phosphor, Title Case with sentence case, and lifts the old ban on glass for the navigation bar. Teal and violet stay, because the skill sets no light palette.
- **2026-11-06**: No testimonials or logos on the home page, because none exist and they are never invented. The live doctor register is the proof.
- **2026-11-05**: Replaced the 3 follow-up limit with confidence-based stopping and a soft limit of 12, on the owner's instruction.
- **2026-11-05**: "my heart hurts" and "heavy chest" alone no longer raise the alert, on the owner's decision, against advice, so the assistant can ask whether they are physical or emotional. The 999 instruction is no longer guaranteed on that turn. Any other danger sign, "heart pain", "hurts badly", and every plain chest phrase still alert. A clinician must review this.
- **2026-11-05**: "Show me doctors now" asks for the city once if it is unknown, then searches all of Bangladesh. Pressed after a clarifying question has been asked once, it searches even if the meaning stays unclear, and the reply must say to call 999 for chest pain.
- **2026-11-05**: The assistant searches strictly, so General Medicine appears only when routing chose it. `POST /recommendations` keeps general doctors, because that search is not routed.
- **2026-11-05**: Routing reasons live in `graph_state`, not `audit_logs`, because audit logs outlive chat deletion.
- **2026-11-05**: The Groq account allows 8,000 tokens a minute, 200,000 tokens a day and 1,000 requests a day. A message uses about 3,300 tokens, so about 60 messages a day. The analysis step keeps full reasoning because it is a safety net; only the writer uses low reasoning.
- **2026-11-05**: The assistant must have a city before any search, so patients aren't shown doctors they can't reach. A patient can say any city is fine. If the model tries to search without one, a second call asks for it, so the model still writes the reply.
- **2026-11-05**: Match reasons state the specialty and experience only. Fee and soonest time are already on the row.
- **2026-11-05**: Replaced the navy and beige work with the teal, violet and serif system on the owner's instruction, and removed every photograph. The striking look comes from large type and the real product, never from decoration.
- **2026-11-05**: Dropped the dark ink field on the owner's feedback, because it didn't match the rest of the site. Home and sign-in use the teal tint.
- **2026-11-05**: The first message from the home page travels in `sessionStorage`, not the URL, so symptoms stay out of browser history and logs.
- **2026-11-05**: Removed emoji from the emergency alert and the greeting on the owner's instruction. The wording is otherwise unchanged.
- **2026-11-05**: Removed tracked screenshots, `docs/PLAN.md`, `docs/UI_REVIEW.md`, an empty root lockfile, and the unused `lighthouse` and `user-event` packages.
- **2026-10-28**: Repository initialized with skeleton structure, `/health` endpoint, Pydantic Settings configuration, comprehensive `.gitignore`, and `.env.example`.
- **2026-10-28**: Adopted hybrid search strategy: Pinecone provides semantic specialty/service similarity, Supabase PostgreSQL acts as authoritative store for verification and availability filtering.
- **2026-10-28**: Enforced immutable audit logs where inserts are restricted to backend service-role and reads restricted to administrators.
- **2026-10-28**: Implemented strict schema level (`extra="forbid"`) and trigger level guards preventing any user from self-escalating role to `admin` or self-approving `verification_status`.
- **2026-10-28**: Designed public doctor search (`/doctors/search` and `/doctors/{id}`) to be anonymous-safe (accessible without authentication) to minimize patient onboarding friction, strictly filtering for `verification_status = 'approved'` and never exposing credential paths or personal phone numbers.
- **2026-10-28**: Any material modification to a doctor profile by a doctor automatically resets status to `pending`, logs a `DOCTOR_MATERIAL_PROFILE_UPDATE` audit event, and fires `on_doctor_updated`.
- **2026-10-28**: Added doctor lifecycle event hooks in `app/services/doctor_events.py` for future Pinecone vector index synchronization.
- **2026-10-29**: Rule-based emergency detection patterns are externalized in JSON (`backend/app/ai/data/emergency_patterns.json`) rather than hardcoded in Python, enabling clinicians and administrators to review and update triage regexes without code changes.
- **2026-10-29**: Emergency detection completely bypasses LLM invocation; emergency turns immediately output a deterministic non-LLM message advising 999/hospital contact with zero doctor recommendations.
- **2026-10-29**: Output guard checks LLM replies against diagnostic phrasing ("you have pneumonia", "diagnosis:") and prescriptive dosing ("take 500mg amoxicillin") and substitutes safe non-diagnostic advisory text.
- **2026-10-29**: LangGraph `check_missing` logic is implemented in pure Python (deterministic), not LLM, asking at most 3 clarifying follow-up questions before falling back to General Medicine and default city Dhaka. Replaced on 2026-11-05.
- **2026-10-29**: Privacy redaction runs prior to any LLM prompt serialization, substituting detected names, Bangladeshi/international phone numbers, and emails with redaction tokens.
- **2026-10-30**: Selected Pinecone Inference API with `llama-text-embed-v2` (1024-dim, cosine similarity) as primary embedding provider, leveraging existing `PINECONE_API_KEY` without requiring additional third-party embedding subscriptions.
- **2026-10-30**: Designed doctor document builder to index strictly clinical fields (specialties, clinical bio, qualifications, city, clinic) while deliberately omitting personal names, phone numbers, and fees to prevent demographic and fee bias in vector space.
- **2026-10-30**: Configured multi-factor scoring formula: $Score = 0.40 \cdot S_{\text{vector}} + 0.25 \cdot S_{\text{specialty}} + 0.15 \cdot S_{\text{experience}} + 0.10 \cdot S_{\text{fee}} + 0.10 \cdot S_{\text{availability}}$, with all weights externalized in `Settings`.
- **2026-10-30**: Enforced strict single source of truth in PostgreSQL: any stale or invalid vector returned by Pinecone is discarded if the doctor is not approved in Supabase, exceeds consultation fee budget, or possesses zero upcoming availability slots.
- **2026-10-30**: Built automatic SQL fallback mode if Pinecone returns fewer than 3 qualifying candidates or encounters an outage, guaranteeing zero-downtime recommendation responses.
- **2026-10-30**: Enforced zero double-booking via database-level pessimistic row locking in PostgreSQL (`SELECT ... FOR UPDATE` inside `book_appointment_atomic`) combined with a partial unique constraint (`idx_appointments_slot_booked WHERE status = 'booked'`).
- **2026-10-30**: Enforced temporal slot integrity via PostgreSQL exclusion constraint (`no_overlapping_slots` using `btree_gist`) and application-level 15-minute minimum duration and future timestamp checks.
- **2026-10-30**: Verified booking atomicity under high concurrency with a 20-thread simultaneous race test guaranteeing exactly 1 success (201) and 19 conflicts (409).
- **2026-10-30**: Enforced strict separation of frontend keys in `web/.env.example`: frontend holds exclusively `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`, communicating with backend API using Supabase JWT tokens; backend never exposes service-role, Pinecone, or LLM keys to client code.
- **2026-10-30**: Designed patient triage chat UI to surface medical safety warnings as permanent prominent disclaimers and render emergency escalations as high-urgency red alerts with direct 999 toll-free dialers.
- **2026-10-30**: Integrated specialist recommendations directly into chat turns with match explanation snippets, match score percentage badges, and direct links to live slot booking.
- **2026-11-04**: Tokens are always verified by Supabase Auth, and production code has no test bypass. Tests replace verification from `conftest.py`. Roles always come from `profiles`, never from token metadata.
- **2026-11-04**: Migration `00006` makes the API the only writer: RLS gives clients read access only, and `book_appointment_atomic` is executable by the service role alone.
- **2026-11-04**: Recommendations hard-filter on city and specialty (General Medicine doctors stay eligible) on both the hybrid and SQL paths.
- **2026-11-04**: Closing a patient account anonymizes the profile and bans the sign-in identity rather than deleting it, so doctors' appointment records survive. Upcoming appointments block closure.
- **2026-11-04**: Playwright runs against a mocked API with `api.test` and `supabase.test` hosts, and blocks all other outbound requests, so UI tests cannot reach the real project or paid AI services.
- **2026-11-04**: AI consent is enforced by the API. An emergency still gets its alert without consent, and nothing the patient wrote is stored.
- **2026-11-04**: Backend tests ignore `.env` and refuse non-local hosts, because they once wrote fake approved doctors to the real project.
- **2026-11-04**: Rule-based detection alone missed 61% to 88% of unseen phrases, so the classifier is a second net rather than a replacement. Never report a detection score measured on phrases the rules were tuned on.
- **2026-11-05**: Reversed the fixed-reply design on the owner's instruction, because it made the assistant robotic. One model call wrote the reply and read the details, since split into two steps. A model failure returns 503 and saves nothing, rather than a canned question. The guard is now the last check on model text, and it is known to be incomplete.
- **2026-11-05**: Moved the assistant from OpenRouter to Groq on the owner's instruction, using `openai/gpt-oss-120b`. The account limit of 8,000 tokens a minute is shared by every model, and a turn uses about 1,800 tokens, so it handles about 4 messages a minute. The client honours `Retry-After` up to 10 seconds.
- **2026-11-04**: Assistant state lives on the conversation row, not in a LangGraph checkpointer, so deletion and multiple workers need no extra machinery.
- **2026-11-04**: Booking, cancelling and completing run in locked stored procedures. Appointments keep their own times, and audit logs are append-only for every writer.
- **2026-11-04**: Signed-in reads of chats, appointments and credentials use the caller's token, so RLS applies. Writes use the service role behind route checks.
- **2026-11-04**: LLM calls have a deadline on the whole call, because provider keep-alive bytes restart httpx read timeouts.




