# EVOX AI — Evolving Virtual Intelligence

*Learn. Adapt. Evolve.*

Self-learning, context-aware AI agent platform: Flutter Android app + FastAPI backend.

## Status: Phase 1 (Foundation) + 2a (Gemini chat) + 2b (Admin panel) + 2c (chat history)

| Area | Included |
|---|---|
| Auth | Email + password, JWT access token (30 min), rotating refresh tokens with reuse detection, change password |
| Access control | Owner account seeded from `.env`; email invitation list; only invited emails can register |
| Admin (server-side checked) | Invite / remove emails, list users, suspend / activate (instant), per-user daily request + token limits, reset usage, audit log |
| Quota | Daily request/token counters (UTC day), HTTP 429 when exceeded, admin never blocked |
| Security | PBKDF2 password hashing, login/register rate limiting, no secrets in the app |
| Flutter | Clean Architecture + Riverpod: login/register, session restore, secure token storage, server address setting, usage view, quota-gated connection test |
| Chat (2a) | Gemini adapter behind an LLM router (Claude/OpenAI adapters plug into the same interface), conversations + messages, quota check before the call and real token usage recorded after it, AI failures cost nothing; Flutter chat screen with saved history (open, continue, delete old chats) |
| Admin panel (2b) | In the app (owner only): users with limits/suspend/reset usage, invitations, activity log, AI-brain status. The owner has no usage limits (usage is still counted). |
| Memory | Saved likes/dislikes/projects/notes. Manual add, or EVOX suggests them from chats. Suggestions wait in a review tab and are not used until approved. Edit, delete, delete-all, and a switch to stop learning. Secrets (passwords, keys, card numbers) are never stored. See docs/MEMORY.md |
| Voice | Mic in chat: records, the server turns Bangla/English speech into text with Gemini, sends it as a message. Optional read-aloud of answers. See docs/VOICE.md |
| Phone tools | Play a song on YouTube, call a contact by name (confirm first), Google/Maps/links. See docs/TOOLS.md |
| CI | `backend-tests` + `build-apk` jobs; APK published on the Releases page |

Roadmap (next phases): Claude/OpenAI adapters (see docs/EXTENDING.md) → memory & reflection engine → dynamic tool registry → permissions/camera → planner → UNIT-X bridge.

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
docs/EXTENDING.md   how to add another AI brain; plan for extra tools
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
| GET/POST/DELETE | `/memories`, `/memories/{id}` (PATCH too) | user |
| GET/PATCH | `/memories/settings/learning` | user |
| POST | `/voice/transcribe`, `/tools/youtube-search` | user |
| GET/DELETE | `/conversations`, `/conversations/{id}/messages`, `/conversations/{id}` | user |
| GET/POST/DELETE | `/admin/allowed-emails[/{email}]` | admin |
| GET | `/admin/users`, `/admin/audit` | admin |
| PATCH | `/admin/users/{id}` | admin |
| GET | `/admin/system` | admin (AI brains and whether each has a key; never the key) |
| POST | `/admin/users/{id}/reset-usage` | admin |

Errors always look like `{"detail": {"code": "...", "message": "..."}}`.

## Known limits

- Usage counters use read-modify-write (fine for one server process; use a DB-level atomic update when scaling out).
- Rate limiter is in-memory (single process).
- `/agent/ping` is a quota-gated connectivity check.
- The Gemini model name changes over time: set `GEMINI_MODEL` in `.env` if the server logs a 404 for the model.
