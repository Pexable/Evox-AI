# EVOX Phone Tools

The AI writes a tag like `[[action:play_song|name]]` at the end of its answer. The app removes the
tag from the text and carries out the action. Only the fixed tools below exist; anything else is ignored.

| Tool | What happens | Needs |
|---|---|---|
| `play_song` | Server finds the best video, the YouTube app opens and plays it. Without a key it opens the search page | `YOUTUBE_API_KEY` on the server |
| `youtube_search` | Opens the YouTube search page | nothing |
| `call_contact` | Looks the name up in your contacts (Bangla and English spelling), shows the number(s), **you confirm**, then dials | Contacts + Phone permission |
| `call` | Shows the number, **you confirm**, then dials | Phone permission |
| `web_search`, `maps`, `open_url` | Opens the page or Maps | nothing |

## Safety

- A call never starts by itself. A card shows the name and number; only your tap dials.
- The AI never invents numbers: contact numbers come from your phone book.
- If the Phone permission is refused, the dialer opens with the number filled in.
- Contacts are read on the phone only when you ask for a call. They are not sent to the server.

## Permissions (added by `evox_app/tool/patch_android.sh`)

`READ_CONTACTS`, `CALL_PHONE`, `RECORD_AUDIO`, `INTERNET`. To add a permission later, add its name to the
`PERMISSIONS` line in that script (no workflow change needed).

## YouTube key (optional, for exact song playback)

1. Google Cloud Console -> create/select a project -> APIs & Services -> Library -> **YouTube Data API v3** -> Enable.
2. Credentials -> Create credentials -> API key -> restrict it to "YouTube Data API v3".
3. On the server: add `YOUTUBE_API_KEY=...` to `backend/.env`, restart the server.

Free quota: 10,000 units per day, one search costs 100, so about 100 songs per day. Each successful
search counts as one request for the user (the owner has no limit).

## Not built yet

Gallery search, sending messages, alarms/calendar, controlling other apps. Gallery search needs the
photo permission plus a vision model call per photo, so it is its own step.
