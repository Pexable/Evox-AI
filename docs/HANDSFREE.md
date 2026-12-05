# Hands-free mode ("Evox" wake word)

Say **"Evox"** (or "ইভক্স") and EVOX opens, records one command (stops by itself when you stop talking),
sends it to the agent, does the actions, speaks the answer, then listens again.

## How it works
- Wake word: the phone's own speech recognizer (`speech_to_text`), restarted in rounds. Free, no account.
  `heardWakeWord()` accepts many English/Bangla spellings of "Evox".
- Background: `flutter_foreground_task` keeps a microphone foreground service (notification "EVOX শুনছে").
- On wake: recognizer cancelled (frees the mic) -> app to front -> ChatPage -> `VoiceController.start(autoStop: true)`
  -> existing server transcription -> chat -> agent actions -> listening resumes.

## Why not Picovoice Porcupine
Picovoice ended its free tier on 2026-06-30 and requires a company email; not usable for this hobby app.
A better offline engine (openWakeWord, custom "Evox" model) can replace `SpeechWakeEngine` later:
only `lib/core/wake/wake_engine.dart` changes.

## Limits (be honest)
- The recognizer may need internet and some phones beep at each restart; there can be a 0.5 s gap per round.
- Battery use is higher. Swiping EVOX out of recent apps stops listening.
- After a restart open the app once and switch it on again. Android 14+: start it while the app is on screen.
- Not tested on a real phone yet.

## Files
`lib/core/wake/*`, `lib/features/handsfree/presentation/*`, `tool/patch_android.sh`, `test/handsfree_test.dart`.
