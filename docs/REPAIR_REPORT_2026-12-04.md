# EVOX AI Repair Report — 2026-12-04

## Root causes found

1. `evox_app/pubspec.yaml` declared only `http`, while the app and widget tests import Riverpod, Dio, secure storage, recording, TTS, contacts, phone caller, and URL launcher packages. This caused unresolved package URIs and cascading `ProviderScope` / `Widget` type errors in the GitHub Actions Analyze step.
2. Flutter's `main.dart` launched an older email-only UI/API client instead of the Riverpod app and its password-based backend. The app entry point has been aligned with `EvoxApp` and the configured server URL.
3. The backend had two partially merged implementations: the test suite and feature modules used the SQLAlchemy/FastAPI API, while `app/main.py` still launched an older SQLite API. The entry point now registers the modular routers expected by the app and tests.
4. Backend settings lacked `get_settings()` and several settings fields referenced by the API. Required SQLAlchemy/PyJWT dependencies were also absent from the backend requirements.
5. The modular API schema file lacked the request/response models imported by its routers. Email normalization, message validation, provider model nullability, rate-limit defaults, and voice/memory limits were corrected to match the tests.
6. The Flutter widget test previously depended on the platform secure-storage plugin. It now uses an in-memory fake auth repository so it is deterministic in CI.

## Changes made

- Added all direct Flutter dependencies required by the Dart source.
- Aligned `main.dart` with Riverpod and the modular application; preserved the `EvoxAiApp` test entry point.
- Added the login gate label expected by the widget test.
- Rebuilt the backend FastAPI entry point around the SQLAlchemy routers and startup initialization.
- Added settings accessors and missing configuration fields; documented environment variables in `backend/.env.example`.
- Added the missing Pydantic schemas and normalized email addresses before persistence/authentication.
- Updated GitHub Actions action major versions and documented the build process.

## Tests

- `python -m pytest -q` (from `backend/`): **116 passed**.
- `python -m compileall -q app tests` (from `backend/`): **passed**.
- Flutter `pub get`, `analyze`, `test`, and Android APK build: **not run locally** because the repair environment did not contain the Flutter/Dart SDK. The workflow is configured to run these checks on GitHub Actions after push or manual dispatch.
