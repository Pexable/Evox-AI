# EVOX Tools (plugins)

The owner can add new abilities to EVOX **without a new APK**. A tool is one small JSON file.
The app never downloads or runs code; the file is only *data* that the server checks and that
EVOX carries out through three fixed, safe "kinds".

## Why a JSON file (and not a zip, a script or code)

| Option | Verdict |
|---|---|
| Upload code / scripts / a Dart or Kotlin module | **No.** Google Play forbids an app from downloading executable code (dex, JAR, .so) from outside Play ([policy](https://support.google.com/googleplay/android-developer/answer/9888379)). A script uploaded by mistake or by a hacked account would run with the user's permissions. |
| `.zip` package | Not needed now. Useful later if a tool needs icons or many files. The manifest stays the same. |
| **JSON manifest** (`evox-tool/1`) | **Chosen.** Same idea as MCP / OpenAI / Gemini function declarations: name + description + input. Easy to validate, version, switch off and audit. |
| MCP server | Possible later as one more *kind*, for big integrations. |

## The file

```json
{
  "schema": "evox-tool/1",
  "name": "wikipedia_bn",
  "version": "1.0.0",
  "title": "বাংলা উইকিপিডিয়া",
  "description": "What the tool does and when the AI should use it.",
  "audience": "all",
  "kind": "open_url",
  "input": { "name": "topic", "description": "the topic to search for", "max_length": 100 },
  "open_url": { "template": "https://bn.wikipedia.org/w/index.php?search={input}" }
}
```

* `name`: 3-40 characters, `a-z 0-9 _`, starts with a letter. Built-in names (`play_song`, `call`, ...) are refused.
* `version`: `1.2.3`. A new upload of the same name must have a **higher** version.
* `audience`: `all` (every user) or `admin` (owner only).

### Kinds

1. **`open_url`**: the phone opens `template` with `{input}` replaced by the AI's text (URL-encoded).
   The template must be `https`, contain `{input}` once, and `{input}` cannot be in the host name.
2. **`http`**: the **server** calls one fixed address, then the AI answers from the real result.
   ```json
   "http": {
     "method": "GET",
     "url": "https://geocoding-api.open-meteo.com/v1/search",
     "query_param": "name",
     "static_query": { "count": "1" },
     "read_only": true,
     "timeout_seconds": 10,
     "max_response_chars": 1500
   }
   ```
   * `read_only` **must be true**. Tools that change something outside (orders, payments, switching
     a robot on) need the confirmation step first. That is not built yet, so they are refused.
   * Keys: never put a key in the file. Write `"secret_env": "EVOX_TOOL_SECRET_NAME"`,
     `"secret_header": "Authorization"`, `"secret_prefix": "Bearer "` and put
     `EVOX_TOOL_SECRET_NAME=...` in `backend/.env`. Only names starting with `EVOX_TOOL_SECRET_` can be used,
     so a tool can never read `JWT_SECRET` or the AI keys.
3. **`instruction`**: extra written guidance added to the AI's system prompt (a "skill"), no action.
   ```json
   "kind": "instruction", "instruction": { "text": "Explain step by step in simple Bangla." }
   ```

## Two ways to install

1. **In the app:** Admin panel -> **Tools** -> *Install a tool* -> paste the JSON -> *Check* -> *Install*.
2. **From GitHub:** upload `something.evoxtool.json` into `backend/tool_packs/`, then in Termux
   `cd ~/Evox-AI && git pull` and restart the server. New and upgraded files are installed at start-up;
   a bad file is skipped with a warning and never stops the server.

## Managing

Tools tab: the switch turns a tool on/off (an upgrade keeps your choice); tap a tool to see versions,
**Use this** (roll back to an older version) or **Remove tool**. Every change is written to the audit log
(Activity tab), also every time a server-side tool runs (`tool.run`, ok/failed, never the content).

## Security rules (what is enforced, and where)

* Only the owner can install/change tools (server checks the admin role on every call).
* Manifests are validated strictly; unknown fields are refused (`app/services/tool_manifest.py`).
* Server-side calls (`app/services/net_guard.py`): https only, all resolved addresses must be public
  (blocks localhost, private networks, the cloud metadata address), the checked address is the one used,
  no redirects, timeout, size cap. For the robot on your own Wi-Fi you can set
  `TOOLS_ALLOW_PRIVATE_NETWORK=true` in `.env` (default off).
* The tool's answer is passed to the AI marked as *data*; the AI is told not to follow instructions inside it.
* One server-side tool call per chat message, never a loop. Tokens of both AI calls count in the quota.
* The phone only opens `https` links whose host comes from the template, never from the AI.

## Limits / not built yet

* Tools that change something (POST with side effects) need a confirmation card first.
* One text input per tool. Several inputs and file upload (zip) come later.
* The installed list is not signed. Install only files you wrote or read.
* Built-in tools (`play_song`, calls, ...) cannot be switched off from the panel yet.

## Files

`backend/app/services/tool_manifest.py` (format), `net_guard.py` (safe calls), `tool_registry.py` (install,
versions, run), `backend/app/api/v1/admin_tools.py` (owner API), `GET /api/v1/tools/registry` (phone),
`backend/tool_packs/` (auto-install folder), `evox_app/lib/features/admin/presentation/tools_tab.dart`.

## Personal tools (any user)

Every signed-in user can add tools for **their own account** (app: Home -> "আমার টুল" -> add).
Same JSON format (`evox-tool/1`), stored in the `user_tools` table, API under `/api/v1/my-tools`
(list, `validate`, install/replace, PATCH on/off, DELETE). Nobody else sees or uses them.

Stricter than owner tools:
- `http` tools: no `secret_env` (users can never reach server keys), GET only, the address is checked
  at install and again at every call, and the private network is always blocked (even if
  `TOOLS_ALLOW_PRIVATE_NETWORK=true`).
- A personal tool cannot reuse the name of an owner tool or a built-in name.
- Limit per user: `TOOLS_PER_USER_MAX` (default 10, `0` switches the feature off).
- Installing the same name with a new content replaces it (no version history).
- Every add/replace/switch/delete is written to the audit log (`mytool.*`).
