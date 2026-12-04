import base64

import httpx

from app.main import app
from app.services.llm.base import LLMError, LLMResult
from app.services.llm.gemini import GeminiProvider
from app.services.llm.router import LLMRouter, get_llm_router

WAV = base64.b64encode(b"RIFF" + b"\x01" * 4000).decode()


class ListeningProvider:
    name = "listener"

    def __init__(self, text="আমি চা পছন্দ করি, please remember it", error=None) -> None:
        self.text = text
        self.error = error
        self.calls: list[tuple[int, str]] = []

    def is_configured(self) -> bool:
        return True

    def generate(self, system, turns):
        raise AssertionError("chat must not be called")

    def transcribe(self, audio, mime_type):
        self.calls.append((len(audio), mime_type))
        if self.error:
            raise self.error
        return LLMResult(self.text, 10, 5, 40, "listener", "l-1")


class DeafProvider:
    name = "deaf"

    def is_configured(self) -> bool:
        return True

    def generate(self, system, turns):
        raise AssertionError


def _use(provider):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])


def _post(client, headers, **body):
    payload = {"audio_base64": WAV, "mime_type": "audio/wav", **body}
    return client.post("/api/v1/voice/transcribe", json=payload, headers=headers)


def test_requires_login(client) -> None:
    assert client.post("/api/v1/voice/transcribe", json={"audio_base64": WAV}).status_code == 401


def test_transcribes_and_counts_tokens_but_not_a_request(client, make_user) -> None:
    provider = ListeningProvider()
    _use(provider)
    _, h = make_user()
    r = _post(client, h)
    assert r.status_code == 200, r.text
    assert r.json()["text"] == "আমি চা পছন্দ করি, please remember it"
    assert provider.calls == [(4004, "audio/wav")]
    usage = client.get("/api/v1/me", headers=h).json()["usage"]
    assert usage["requests_today"] == 0
    assert usage["tokens_today"] == 40


def test_x_wav_is_normalised(client, make_user) -> None:
    provider = ListeningProvider()
    _use(provider)
    _, h = make_user()
    assert _post(client, h, mime_type="audio/x-wav").status_code == 200
    assert provider.calls[0][1] == "audio/wav"


def test_rejects_wrong_format_garbage_and_tiny_audio(client, make_user) -> None:
    _use(ListeningProvider())
    _, h = make_user()
    assert _post(client, h, mime_type="video/mp4").status_code == 415
    r = _post(client, h, audio_base64="!!!not base64!!!!!!")
    assert (r.status_code, r.json()["detail"]["code"]) == (422, "bad_audio")
    tiny = base64.b64encode(b"x" * 100).decode()
    r = _post(client, h, audio_base64=tiny)
    assert (r.status_code, r.json()["detail"]["code"]) == (422, "audio_too_short")


def test_rejects_too_large(client, make_user) -> None:
    _use(ListeningProvider())
    _, h = make_user()
    big = base64.b64encode(b"x" * 3_100_000).decode()
    r = _post(client, h, audio_base64=big)
    assert (r.status_code, r.json()["detail"]["code"]) == (413, "audio_too_large")


def test_silence_gives_no_speech(client, make_user) -> None:
    _use(ListeningProvider(text=""))
    _, h = make_user()
    r = _post(client, h)
    assert (r.status_code, r.json()["detail"]["code"]) == (422, "no_speech")


def test_brain_without_hearing_says_so(client, make_user) -> None:
    _use(DeafProvider())
    _, h = make_user()
    r = _post(client, h)
    assert (r.status_code, r.json()["detail"]["code"]) == (501, "voice_unsupported")


def test_ai_failure_is_reported_and_costs_nothing(client, make_user) -> None:
    _use(ListeningProvider(error=LLMError("llm_auth", "bad key", 502)))
    _, h = make_user()
    r = _post(client, h)
    assert (r.status_code, r.json()["detail"]["code"]) == (502, "llm_auth")
    assert client.get("/api/v1/me", headers=h).json()["usage"]["tokens_today"] == 0


def test_gemini_audio_request_shape() -> None:
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["key"] = request.headers.get("x-goog-api-key")
        seen["body"] = request.read().decode()
        return httpx.Response(
            200,
            json={
                "candidates": [{"content": {"parts": [{"text": " হ্যালো EVOX "}]}}],
                "usageMetadata": {"totalTokenCount": 77},
            },
        )

    provider = GeminiProvider(
        "k-123", "chat-model", client=httpx.Client(transport=httpx.MockTransport(handler)),
        stt_model="stt-model",
    )
    result = provider.transcribe(b"abcd", "audio/wav")
    assert result.text == "হ্যালো EVOX"
    assert result.total_tokens == 77
    assert seen["url"].endswith("/models/stt-model:generateContent")
    assert "k-123" not in seen["url"] and seen["key"] == "k-123"
    assert "inline_data" in seen["body"] and base64.b64encode(b"abcd").decode() in seen["body"]


def test_gemini_empty_transcript_is_allowed() -> None:
    body = {"candidates": [{"content": {"parts": []}}], "usageMetadata": {"totalTokenCount": 5}}
    provider = GeminiProvider(
        "k", "m", client=httpx.Client(transport=httpx.MockTransport(lambda r: httpx.Response(200, json=body)))
    )
    assert provider.transcribe(b"abcd", "audio/wav").text == ""
