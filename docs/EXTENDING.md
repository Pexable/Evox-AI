# Extending EVOX AI

## 1. Add another AI brain (Claude, OpenAI, ...)

The chat code never talks to a vendor directly. It asks `LLMRouter`, which tries the
configured brains in priority order. A new brain is one new file plus three small edits.

1. **Settings** (`backend/app/core/config.py`): add the key and model, for example
   `claude_api_key: str = ""` and `claude_model: str = "<model id from the vendor docs>"`.
2. **Adapter** (`backend/app/services/llm/claude.py`): copy `gemini.py` and change the request
   and response format. It must provide:
   - `name` (for example `"claude"`)
   - `is_configured()` (true only when the key is set)
   - `generate(system, turns) -> LLMResult` (text and real token counts)
   - failures raised as `LLMError(code, message, status)` with the same codes as Gemini
     (`llm_auth`, `llm_model`, `llm_rate_limited`, `llm_timeout`, `llm_unreachable`, `llm_error`).
   Send the key in a header, never in the URL, and never put it in an error message.
3. **Register** it in `get_llm_router()` in `router.py`. List order is priority. Temporary
   errors (`llm_timeout`, `llm_unreachable`, `llm_rate_limited`, `llm_error`) fall through to the
   next brain. Key/model errors do not, so a wrong key is never hidden.
4. **Key on the server only**, in `.env`: `CLAUDE_API_KEY=...`. Restart the server.
5. **Test** it like `tests/test_gemini.py` (a fake network with `httpx.MockTransport`, no real key).

Admin panel -> System shows every registered brain and whether its key is set.
Model names change over time, so always take the current id from the vendor's documentation.

## 2. Extra tools (planned, not built yet)

A "tool" is an action the agent may request (set a reminder, call the UNIT-X robot API, ...).
Planned design, following the project's security rules:

- Tools are **Python modules in this repository** (reviewed code that goes through GitHub),
  not code pasted into the app or sent over the network.
- A registry holds each tool's name, description, input schema, and a flag
  `requires_confirmation`. Payments, bookings, deletions and anything that sends data outside
  need the user's explicit confirmation in the app first.
- The owner enables or disables each tool in the Admin panel; the setting lives in the database.
- Every call is validated against the schema, rate limited, counted against the quota, and
  written to the audit log. The agent never reports a tool as successful unless it returned success.

This arrives in a later phase, after the memory engine.
