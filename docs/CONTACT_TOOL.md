# Contact search: spelling variants and no fake calls

## What was wrong
1. One name has many spellings (Robin/Rabin, Mariya/Maria, Fahim/Faheem) and a contact can carry extra
   words ("Snk Rabin Hq 2sig").
2. The AI wrote "কল করার প্রস্তুতি নিচ্ছি" before anything was searched, even for people who do not exist.

## How it works now
1. **Prompt** (`backend/app/services/prompts.py`, Bangla): the AI writes ONLY the tag
   `[[action:call_contact|রবিন / Robin / Rabin]]` (3-7 spellings, honorifics removed). No other words.
2. **Server guard** (`contact_tool.sanitize_reply`): a reply with a call tag keeps only the tag. A reply that
   claims a call without a tag ("কল করছি") is replaced with an honest sentence.
3. **Phone** searches its own contacts: sound-based spelling match + partial match (a name inside a longer
   contact name) + number match (`+8801711111111` = `01711111111`).
4. **The chat message is fixed text from the real result**, never from the AI:
   - not found: `"Zoya" নামে কন্টাক্ট লিস্টে কাউকে পাওয়া যায়নি। কোনো কল শুরু করা হয়নি।`
   - found: `Rabin-কে পেয়েছি। নিচে নিশ্চিত করলে কল হবে।` (the user still taps to dial)
5. **Server memory of the truth**: the phone sends names only to `POST /tools/contact-result`; the structured
   answer (`status`, `call_started: false`, `user_message_bn`, `instruction_to_assistant`) is saved in the chat
   history, so the next AI turn cannot pretend.

## Tool schema
`contact_tool.CONTACT_TOOL_SCHEMA` is the `search_contact` function (`name_variants`, `phone_number`, `purpose`).
Today it is carried by the tag: `name_variants` -> `A / B / C`, `phone_number` -> digits
(`contact_tool.to_tag_argument` / `parse_tag_argument`). When Gemini function calling is added, use the same
schema and call `contact_tool.build_tool_response` + `guard_final_reply`.

## `POST /api/v1/tools/contact-result`
Body: `{"conversation_id": 12, "query": "Zoya", "names": [], "status": "not_found", "by_number": false}`
`status`: `found_one | found_multiple | not_found | permission_denied | error`. The server does not trust it
blindly: `found_*` with no names becomes `not_found`. No AI call, no quota.
