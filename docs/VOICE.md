# EVOX Voice

## How it works

1. Tap the **mic** in the chat. EVOX records your voice (16 kHz mono WAV, up to 60 seconds).
2. Tap **Stop and send**. The recording goes to YOUR server (`POST /api/v1/voice/transcribe`).
3. The server asks Gemini to write down exactly what was said. Gemini understands Bangla, English
   and mixed sentences much better than the phone's built-in dictation.
4. The words are sent to the chat automatically, like a typed message.
5. Optional: the speaker icon in the chat bar reads the answers aloud with the phone's own voice.

Nothing is stored: the recording is deleted from the phone right after it is read, and the server
does not save audio.

## Cost and limits

- The audio costs about 32 tokens per second (1 minute = about 2000 tokens). It is counted as
  tokens only. The chat message that follows is the one "request".
- Recording limit: 60 seconds (server limit `VOICE_MAX_BYTES`, default 3 MB).
- The owner has no limits, as everywhere else.

## Settings (`backend/.env`, optional)

```
VOICE_MODEL=gemini-3.5-flash     # a stronger model for listening only (default = GEMINI_MODEL)
VOICE_MAX_BYTES=3000000
```

If the transcript is often wrong, set `VOICE_MODEL` to a bigger Gemini model. It costs more tokens.

## API

`POST /voice/transcribe` body `{"audio_base64": "...", "mime_type": "audio/wav"}` -> `{"text": "...", "usage": {...}}`

Errors: `unsupported_audio` 415, `audio_too_large` 413, `bad_audio` 422, `audio_too_short` 422,
`no_speech` 422, `voice_unsupported` 501 (no configured brain can listen).

## Reading answers aloud

Uses the phone's text-to-speech engine. For Bangla the phone needs a Bangla voice:
Settings -> Additional settings -> Accessibility (or Languages) -> Text-to-speech -> Google ->
install the Bangla voice data. Quality depends on that voice. English words inside a Bangla
sentence may sound odd.

## Known limits

- Not hands-free yet: you tap to start and tap to stop. No "Hey EVOX" wake word (it needs a
  background service and permanent microphone access, which is a bigger privacy decision).
- Voice identity ("only answer to my voice") is not built.
- The server sends audio only to Gemini today. Claude/OpenAI listening adapters can be added later.
