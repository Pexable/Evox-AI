# Hands-free mode ("Evox" wake word)

Say **"Evox"** and EVOX opens, records one command (stops by itself when you stop talking), sends it to
the agent, does the actions, speaks the answer, then listens for "Evox" again.

## How it works
- Wake word: Picovoice Porcupine, runs on the phone, audio never leaves the phone.
- Background: `flutter_foreground_task` keeps a microphone foreground service (notification "EVOX শুনছে").
- On wake: engine stops (frees the mic) -> app comes to front -> ChatPage -> `VoiceController.start(autoStop: true)`
  -> existing server transcription -> chat -> agent actions -> engine resumes.

## Setup (one time)
1. Make a free account at console.picovoice.ai, copy the AccessKey.
2. Porcupine -> English -> word `Evox` -> Train -> Android -> download `.ppn`.
3. Rename it `evox_android.ppn`, upload to `evox_app/assets/wake/` on GitHub, run Build APK, install.
   (Without it the built-in test word "Porcupine" is used.)
4. App: Home -> Hands-free -> paste AccessKey -> Save -> switch on -> allow notification, microphone,
   "show over other apps", battery "unrestricted".

## Limits (be honest)
- Swiping EVOX out of recent apps stops listening.
- After a phone restart open the app once and switch it on again (Android does not allow a mic service to start at boot).
- Android 14+: the service can only be started while the app is on screen (the switch does this).
- Uses extra battery. The phone's own speaker can trigger the word; replies are read aloud, listening resumes after.
- Picovoice free-plan terms for custom words: check on their site.
- "Understanding like modern AI": the command goes to the LLM, so wording is free-form; accuracy depends on
  server transcription quality.

## Files
`lib/core/wake/*`, `lib/features/handsfree/presentation/*`, `tool/patch_android.sh`, `test/handsfree_test.dart`.
