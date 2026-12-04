# EVOX Memory

EVOX remembers things about you (likes, dislikes, projects, notes) so answers fit you better.
You always see, correct and delete what it remembers.

## Three ways something gets remembered

| How | Saved as | Used in chats? |
|---|---|---|
| You add it in **AI মেমোরি → +** | confirmed | yes |
| You write "মনে রাখো ..." / "remember ..." in chat | confirmed (you said it) | yes |
| EVOX guesses it from your message (extra small AI call) | **to review** | **no, until you press "ঠিক আছে"** |

Editing a suggestion also confirms it.

## Safety rules (in the server code)

- Passwords, PINs, OTPs, API keys, card/account numbers are never saved (manual add gives an error, learning silently skips them).
- Near-duplicates are skipped (manual add says "already saved").
- Limits: 200 items, 50 waiting for review (`MEMORY_MAX_ITEMS`, `MEMORY_MAX_PENDING`).
- Saved memory is sent to the AI as background information, not as instructions.
- The switch **"চ্যাট থেকে শিখুন"** turns off all learning for your account (also "remember ..." sentences).
- Only your own words are sent for guessing, never the AI's reply. The extra call counts as tokens, not as a request, and is skipped if your quota is finished.
- If the guessing fails for any reason, chat is not affected.

## Settings (`backend/.env`, all optional)

```
MEMORY_AI_EXTRACTION=true   # false = no guessing, only "remember ..." and manual
MEMORY_MAX_ITEMS=200
MEMORY_MAX_PENDING=50
```

## API (prefix /api/v1)

`GET/POST /memories`, `PATCH/DELETE /memories/{id}`, `DELETE /memories` (all),
`GET/PATCH /memories/settings/learning` (`{"enabled": true}`).

Errors: `memory_sensitive` (422), `already_saved` (409), `memory_full` (409).

## Not done yet

- Old suggestions never expire by themselves (needs a new database column).
- Memory is not yet shared with Claude/OpenAI brains separately; it is added to the same prompt for every brain.
