# EVOX AI — Evolving Virtual Intelligence

*Learn. Adapt. Evolve.*

Self-learning, context-aware AI agent platform: Flutter Android app + FastAPI backend.

## Status: Phase 1 (Foundation) + Phase 2a (Gemini chat)

| Area | Included |
|---|---|
| Auth | Email + password, JWT access token (30 min), rotating refresh tokens with reuse detection, change password |
| Access control | Owner account seeded from `.env`; email invitation list; only invited emails can register |
| Admin (server-side checked) | Invite / remove emails, list users, suspend / activate (instant), per-user daily request + token limits, reset usage, audit log |
| Quota | Daily request/token counters (UTC day), HTTP 429 when exceeded, admin never blocked |
| Security | PBKDF2 password hashing, login/register rate limiting, no secrets in the app |
| Flutter | Clean Architecture + Riverpod: login/register, session restore, secure token storage, server address setting, usage view, quota-gated connection test |
| Chat (2a) | Gemini adapter behind an LLM router (Claude/OpenAI adapters plug into the same interface), conversations + messages, quota check before the call and real token usage recorded after it, AI failures cost nothing; Flutter chat screen |
| CI | `backend-tests` + `build-apk` jobs; APK published on the Releases page |

Roadmap (next phases): Flutter Admin Panel → Claude/OpenAI adapters → memory & reflection engine → dynamic tool registry → voice/permissions/camera → planner → UNIT-X bridge.

## Layout

```
backend/            FastAPI service
  app/core/         settings, security, rate limiter, errors
  app/db/           SQLAlchemy models + session
  app/services/     auth, quota, audit logic
  app/api/v1/       auth, me/agent, admin routes
  alembic/          migrations (SQLite default, PostgreSQL optional)
  tests/            pytest suite
evox_app/           Flutter app (android/ is generated in CI)
docs/SETUP_BN.md    step-by-step setup from an Android phone (Bengali)
.github/workflows/  build-apk.yml, unpack.yml
```

## Run the backend (any machine)

```
cd backend
pip install -r requirements.txt
cp .env.example .env     # then edit it
uvicorn app.main:app --host 0.0.0.0 --port 8000
```
API docs: `http://localhost:8000/docs`. Tests: `pip install -r requirements-dev.txt && python -m pytest`.

Tables are created automatically on start. For production databases use `alembic upgrade head` with `AUTO_CREATE_TABLES=false`.

## API summary (prefix `/api/v1`)

| Method | Path | Who |
|---|---|---|
| POST | `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout` | public |
| GET | `/me` | user |
| POST | `/me/password`, `/agent/ping`, `/chat` | user |
| GET/DELETE | `/conversations`, `/conversations/{id}/messages`, `/conversations/{id}` | user |
| GET/POST/DELETE | `/admin/allowed-emails[/{email}]` | admin |
| GET | `/admin/users`, `/admin/audit` | admin |
| PATCH | `/admin/users/{id}` | admin |
| POST | `/admin/users/{id}/reset-usage` | admin |

Errors always look like `{"detail": {"code": "...", "message": "..."}}`.

## Known limits

- Usage counters use read-modify-write (fine for one server process; use a DB-level atomic update when scaling out).
- Rate limiter is in-memory (single process).
- `/agent/ping` is a quota-gated connectivity check.
- The Gemini model name changes over time: set `GEMINI_MODEL` in `.env` if the server logs a 404 for the model.
