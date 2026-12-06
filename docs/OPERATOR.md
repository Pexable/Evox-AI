# EVOX Operator (Chrome and other apps)

EVOX looks at the phone screen, asks the server for ONE next action, does it, and repeats.

Parts
- Android: `evox_app/tool/android/EvoxAccessibilityService.kt` (copied in by `tool/patch_android.sh`).
- App: `lib/core/operator/screen_operator.dart`, `lib/features/operator/**`.
- Server: `POST /api/v1/operator/step` (`app/services/operator_service.py`).

Safety rules (kept on the server even if the AI is tricked by text on a web page)
- Only: click, type, scroll, back, home, open_url (public https), wait, ask_user, done, fail.
- Passwords, OTP, PIN, captcha: never typed by EVOX; password text is never sent to the AI.
- Submit / pay / send / delete / buy / জমা / পেমেন্ট ... : the app stops and asks the user first.
- Emergency stop: VOLUME DOWN while a task runs. At most 25 steps per task.
- Screen text is sent to the AI (Gemini) to decide the next step: do not use it on screens with private data you do not want shared.
