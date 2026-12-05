# EVOX AI — Evolving Virtual Intelligence
*Learn. Adapt. Evolve.*

This repository contains the EVOX AI Android-first Flutter client and Python/FastAPI backend.

## Repository layout

- `evox_app/` — Flutter client, Riverpod state management, login/registration, chat, voice, memory, and owner-only admin screens.
- `backend/` — FastAPI API, SQLAlchemy persistence, invitation gating, refresh-token authentication, per-user quotas, memory learning, and multi-provider LLM routing.
- `docs/PLUGINS.md` — how to add new tools/plugins (JSON files, no new APK).
- `android_native/` — Kotlin device bridge source for Android permission and camera integration.
- `admin_web/` — browser admin console assets.
- `.github/workflows/build-apk.yml` — backend tests, Flutter analysis/tests, release APK build and GitHub Release upload.

## Run the backend

```bash
cd backend
python -m venv .venv
# Activate the virtual environment, then:
pip install -r requirements-dev.txt
cp .env.example .env
# Set ADMIN_EMAIL, ADMIN_PASSWORD and a strong random JWT_SECRET in .env.
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

The first startup creates the configured database tables and seeds the owner account. The owner email is not self-registerable. Invite a user email from the admin screen before that user registers.

## Run and test Flutter

```bash
cd evox_app
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://YOUR_BACKEND_HOST:8000
```

For a phone on the same Wi-Fi, use the computer's LAN IP instead of `127.0.0.1`. Set the GitHub repository variable `API_BASE_URL` to the deployed HTTPS API URL for CI builds.

## GitHub Actions APK

Push to `main` or run **Actions → Build APK → Run workflow**. The workflow runs backend tests, resolves Flutter packages, analyzes and tests the app, then builds `app-release.apk`. The unsigned release APK is uploaded as an artifact and attached to a GitHub Release. For a Play Store release, configure Android signing secrets and add a signing step; do not commit keystores or passwords.

## Server-side secrets

LLM keys (`GEMINI_API_KEY`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`) belong only in the backend environment. Never put provider keys, owner passwords, or JWT signing secrets in Flutter source, `--dart-define`, GitHub artifacts, or the APK. Use a long random `JWT_SECRET`, HTTPS in production, a restricted `CORS_ORIGINS` list, and a persistent database volume.

## Verification notes

The backend test suite is run with `python -m pytest -q` from `backend/`. Flutter tests and APK compilation run in GitHub Actions; the local repair environment used for this archive did not have the Flutter SDK installed, so a local Android APK build could not be executed here.
