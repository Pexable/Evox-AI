# EVOX AI — Evolving Virtual Intelligence (v5)
*Learn. Adapt. Evolve.*

Complete production-grade codebase structured for direct unpacking at your GitHub repository root (excluding `.github/` so workflow push permissions do not block automated commits):
- **`backend/` (FastAPI + SQLite):**
  - Persistent SQLite database (`evox.db`) for users, quotas, suspension kill-switches, dynamic tools, self-learning memories, and evolution logs.
  - Full Admin User CRUD & Quota Management (`/api/v1/admin/users`, `/api/v1/admin/users/{email}`, `/api/v1/admin/users/{email}/reset-quota`).
  - Full Dynamic Tool Registry & Live Webhook/Intent Execution (`/api/v1/admin/tools`, `/api/v1/tools/{name}/execute`).
  - Multi-LLM Router (`Gemini`, `Claude`, `OpenAI` + local deterministic fallback), Bengali/English voice command triggers (`ক্যামেরা অন` / `Camera On`), Cox's Bazar multi-step trip planner (with human-in-the-loop confirmation gate), and UNIT-X Robotics Bridge (`/api/v1/robotics/unitx/*`).
- **`evox_app/` (Flutter):** Complete mobile app with Whitelisted Email Login, Agent Chat, Autonomous Mode switch, Multi-Step Planner, and full Admin Management Panel (`Users & Quotas` + `Dynamic Tools`).
- **`android_native/` (Kotlin):** `EvoxDeviceBridge.kt` MethodChannel for runtime permissions and instant camera launch on `"ক্যামেরা অন"`.
- **`admin_web/index.html`:** Browser-based Admin Control Console.
