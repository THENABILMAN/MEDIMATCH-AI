# Chikitsync mobile

The Flutter app for patients, doctors, chamber assistants and the pharmacy. It talks to the same FastAPI backend and Supabase sign-in as the web app. Admin tools stay on the web.

| Patients | Doctors |
|---|---|
| Chat with Medi, the AI assistant, which asks questions, says what is most likely wrong and shows doctors | See appointments, mark them completed or cancel them |
| Emergency alert with a button that calls 999 | Add and remove open times |
| Find doctors by specialty and city | Edit the practice profile and see its review status |
| Book an open time, see and cancel appointments | |
| Edit details, delete chat history | |
| Sign in with email or Google | Sign in with email |

| Ordering medicines | Running the pharmacy |
|---|---|
| Photograph a prescription, or open one a Chikitsync doctor sent | See new orders arrive, with a count on the tab |
| Check each medicine that was read. Only an exact match is chosen for you | Compare the photo with the order, then accept it or turn it down with a reason |
| Change quantities and brands, or add a missing medicine | Pack, send and deliver, and record refunds |
| Pay cash on delivery, or by bKash or Nagad | Change prices and stock |
| Follow the order until it arrives, or cancel it before it is packed | Open or close, and set the delivery fee and payment number |

Orders are a university demo and are not connected to the real Lazz Pharma shop.

Directory doctors are labelled "Not yet verified" and cannot be booked in the app, the same as on the web.

## Set up

Install Flutter 3.50 or later, then:

```bash
cd mobile
flutter pub get
cp env.example.json env.json   # then fill in the values below
```

`env.json` is ignored by git. It holds public values only, never a service-role key:

| Key | Value |
|---|---|
| `API_BASE_URL` | The backend. An Android emulator reaches this computer at `http://10.0.2.2:8000`. A real phone on the same Wi-Fi uses this computer's address, such as `http://192.168.0.103:8000` |
| `SUPABASE_URL` | Same as `VITE_SUPABASE_URL` in `web/.env` |
| `SUPABASE_ANON_KEY` | Same as `VITE_SUPABASE_ANON_KEY` in `web/.env` |

For a real phone, start the backend with `--host 0.0.0.0` so the phone can reach it.

## The look

Indigo cloth, gold thread and the Anek fonts, the same as the web app. The rules are in `docs/DESIGN.md`. Colours and text styles are in `lib/theme.dart`. `lib/widgets/cloth.dart` has the pieces to use: `Cloth`, `Motif`, `Masthead`, `Patch`, `StitchEdge` and `Initials`. The stitches are worked out in `lib/stitch/`.

## Run

```bash
flutter run --dart-define-from-file=env.json            # a connected phone or emulator
flutter run -d chrome --dart-define-from-file=env.json  # in the browser
flutter build apk --release --dart-define-from-file=env.json
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. Copy it to an Android phone to install it.

In the browser the backend must allow the app's address in `BACKEND_CORS_ORIGINS`.

## Check

```bash
flutter analyze
flutter test
```

The tests use a fake server, so they need no backend.

## Layout

```text
lib/
├── main.dart          # Start-up, and which app a signed-in user sees
├── config.dart        # Values from env.json
├── theme.dart         # Colours and type, the same as the web app
├── api/               # API client and data shapes
├── auth/              # Sign-in state, welcome, sign in and register
├── patient/           # Chat, doctors, appointments, records, medicines, cart, orders, account
├── doctor/            # Availability, patients and records, practice profile
├── assistant/         # The chamber's day, coming days and messages
├── pharmacy/          # Orders, medicines and prices, the shop's details
└── widgets/           # Logo, loading and error states, labels, shared medicine pieces
```
