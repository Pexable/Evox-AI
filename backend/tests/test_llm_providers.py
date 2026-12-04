"""Claude and OpenAI adapter tests plus router fallback (fake network, no real keys)."""
import json

import httpx
import pytest

from app.services.llm.base import ChatTurn, LLMError, LLMResult
from app.services.llm.claude import ClaudeProvider
from app.services.llm.openai import OpenAIProvider
from app.services.llm.router import LLMRouter

KEY = "test-secret-key-123"
TURNS = [ChatTurn("user", "hi"), ChatTurn("assistant", "yo"), ChatTurn("user", "again")]


def claude(handler):
    return ClaudeProvider(KEY, "claude-test", client=httpx.Client(transport=httpx.MockTransport(handler)))


def openai(handler):
    return OpenAIProvider(KEY, "gpt-test", client=httpx.Client(transport=httpx.MockTransport(handler)))


def test_claude_request_and_parse():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        seen["key"] = request.headers.get("x-api-key")
        seen["version"] = request.headers.get("anthropic-version")
        seen["body"] = request.read().decode()
        return httpx.Response(
            200,
            json={
                "content": [{"type": "text", "text": "Hello"}],
                "usage": {"input_tokens": 10, "output_tokens": 5},
            },
        )

    r = claude(handler).generate("be nice", TURNS)
    assert (r.text, r.total_tokens, r.provider) == ("Hello", 15, "claude")
    assert KEY not in seen["url"] and seen["key"] == KEY and seen["version"]
    body = json.loads(seen["body"])
    assert body["system"] == "be nice"
    assert body["model"] == "claude-test"
    assert [m["role"] for m in body["messages"]] == ["user", "assistant", "user"]


def test_claude_merges_same_role_and_starts_with_user():
    from app.services.llm.claude import _build_messages

    msgs = _build_messages(
        [ChatTurn("assistant", "x"), ChatTurn("user", "a"), ChatTurn("user", "b"), ChatTurn("assistant", "c")]
    )
    assert [m["role"] for m in msgs] == ["user", "assistant"]
    assert msgs[0]["content"] == "a\n\nb"


def test_openai_request_and_parse():
    seen = {}

    def handler(request):
        seen["auth"] = request.headers.get("authorization")
        seen["url"] = str(request.url)
        seen["body"] = request.read().decode()
        return httpx.Response(
            200,
            json={
                "choices": [{"message": {"content": "Hi there"}}],
                "usage": {"prompt_tokens": 7, "completion_tokens": 3, "total_tokens": 10},
            },
        )

    r = openai(handler).generate("sys", TURNS)
    assert (r.text, r.total_tokens, r.provider) == ("Hi there", 10, "openai")
    assert seen["auth"] == f"Bearer {KEY}" and KEY not in seen["url"]
    body = json.loads(seen["body"])
    assert body["messages"][0] == {"role": "system", "content": "sys"}
    assert body["model"] == "gpt-test"


@pytest.mark.parametrize("make", [claude, openai])
@pytest.mark.parametrize(
    "status,code",
    [(401, "llm_auth"), (404, "llm_model"), (429, "llm_rate_limited"), (500, "llm_error"), (529, "llm_error")],
)
def test_errors_are_mapped_and_never_leak_key(make, status, code):
    with pytest.raises(LLMError) as exc:
        make(lambda r: httpx.Response(status, text="boom")).generate("s", TURNS)
    assert exc.value.code == code
    assert KEY not in exc.value.message


@pytest.mark.parametrize("make", [claude, openai])
def test_timeout_and_unreachable(make):
    def slow(request):
        raise httpx.ReadTimeout("slow")

    def down(request):
        raise httpx.ConnectError("down")

    with pytest.raises(LLMError) as t:
        make(slow).generate("s", TURNS)
    assert t.value.code == "llm_timeout"
    with pytest.raises(LLMError) as n:
        make(down).generate("s", TURNS)
    assert n.value.code == "llm_unreachable"


def test_empty_answers():
    with pytest.raises(LLMError) as a:
        claude(lambda r: httpx.Response(200, json={"content": []})).generate("s", TURNS)
    assert a.value.code == "llm_empty"
    with pytest.raises(LLMError) as b:
        openai(lambda r: httpx.Response(200, json={"choices": [{"message": {"content": ""}}]})).generate("s", TURNS)
    assert b.value.code == "llm_empty"


def test_is_configured():
    assert ClaudeProvider("", "m").is_configured() is False
    assert OpenAIProvider(" ", "m").is_configured() is False
    assert ClaudeProvider("k", "m").is_configured() and OpenAIProvider("k", "m").is_configured()


class _Fake:
    def __init__(self, name, outcome, configured=True):
        self.name, self._o, self._c, self.calls = name, outcome, configured, 0

    def is_configured(self):
        return self._c

    def generate(self, system, turns):
        self.calls += 1
        if isinstance(self._o, LLMError):
            raise self._o
        return LLMResult(self._o, 1, 1, 2, self.name, "m")


def test_router_falls_back_on_temporary_error_but_not_on_auth():
    down = _Fake("gemini", LLMError("llm_rate_limited", "busy", 503))
    good = _Fake("claude", "ok")
    assert LLMRouter([down, good]).generate("s", TURNS).provider == "claude"

    bad_key = _Fake("gemini", LLMError("llm_auth", "bad key", 502))
    spare = _Fake("claude", "ok")
    with pytest.raises(LLMError) as exc:
        LLMRouter([bad_key, spare]).generate("s", TURNS)
    assert exc.value.code == "llm_auth" and spare.calls == 0


def test_router_skips_unconfigured():
    skipped = _Fake("gemini", "x", configured=False)
    used = _Fake("openai", "ok")
    assert LLMRouter([skipped, used]).generate("s", TURNS).provider == "openai"
    assert skipped.calls == 0
