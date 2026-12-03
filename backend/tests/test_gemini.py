"""Gemini adapter tests with a fake network (no real API call, no key needed)."""
import httpx
import pytest

from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.gemini import GeminiProvider

KEY = "test-secret-key-123"


def make_provider(handler, model="gemini-test"):
    client = httpx.Client(transport=httpx.MockTransport(handler))
    return GeminiProvider(KEY, model, client=client)


def ok_body(text="Hello!", total=42):
    return {
        "candidates": [{"content": {"parts": [{"text": text}]}}],
        "usageMetadata": {
            "promptTokenCount": 30,
            "candidatesTokenCount": 12,
            "totalTokenCount": total,
        },
    }


def test_success_request_shape_and_parse():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["key_header"] = request.headers.get("x-goog-api-key")
        seen["body"] = request.read().decode()
        return httpx.Response(200, json=ok_body())

    provider = make_provider(handler)
    result = provider.generate("be nice", [ChatTurn("user", "hi"), ChatTurn("assistant", "yo")])

    assert result.text == "Hello!"
    assert (result.prompt_tokens, result.completion_tokens, result.total_tokens) == (30, 12, 42)
    assert seen["url"].endswith("/models/gemini-test:generateContent")
    assert KEY not in seen["url"]  # never in the URL
    assert seen["key_header"] == KEY
    assert '"role":"model"' in seen["body"].replace(" ", "")  # assistant -> model
    assert "systemInstruction" in seen["body"]


def test_thought_parts_are_hidden():
    body = {
        "candidates": [
            {"content": {"parts": [{"text": "thinking...", "thought": True}, {"text": "Answer"}]}}
        ],
        "usageMetadata": {"totalTokenCount": 9},
    }
    provider = make_provider(lambda r: httpx.Response(200, json=body))
    assert provider.generate("s", [ChatTurn("user", "q")]).text == "Answer"


def test_missing_usage_is_estimated():
    body = {"candidates": [{"content": {"parts": [{"text": "x" * 40}]}}]}
    provider = make_provider(lambda r: httpx.Response(200, json=body))
    result = provider.generate("s", [ChatTurn("user", "y" * 40)])
    assert result.total_tokens == 20  # (40 + 40) // 4


@pytest.mark.parametrize(
    "status,text,code",
    [
        (403, "forbidden", "llm_auth"),
        (400, "API key not valid. Please pass a valid API key.", "llm_auth"),
        (404, "model not found", "llm_model"),
        (429, "quota", "llm_rate_limited"),
        (500, "boom", "llm_error"),
    ],
)
def test_http_errors_are_mapped(status, text, code):
    provider = make_provider(lambda r: httpx.Response(status, text=text))
    with pytest.raises(LLMError) as exc:
        provider.generate("s", [ChatTurn("user", "q")])
    assert exc.value.code == code
    assert KEY not in exc.value.message


def test_blocked_prompt():
    provider = make_provider(
        lambda r: httpx.Response(200, json={"promptFeedback": {"blockReason": "SAFETY"}})
    )
    with pytest.raises(LLMError) as exc:
        provider.generate("s", [ChatTurn("user", "q")])
    assert exc.value.code == "llm_blocked"


def test_timeout_and_network_errors():
    def timeout(request):
        raise httpx.ReadTimeout("slow")

    def broken(request):
        raise httpx.ConnectError("down")

    with pytest.raises(LLMError) as t:
        make_provider(timeout).generate("s", [ChatTurn("user", "q")])
    assert t.value.code == "llm_timeout"
    with pytest.raises(LLMError) as n:
        make_provider(broken).generate("s", [ChatTurn("user", "q")])
    assert n.value.code == "llm_unreachable"


def test_is_configured():
    assert GeminiProvider("", "m").is_configured() is False
    assert GeminiProvider("  ", "m").is_configured() is False
    assert GeminiProvider("abc", "m").is_configured() is True
