import json

import pytest

from app.core.config import get_settings
from app.main import app
from app.services.llm.base import LLMError, LLMResult
from app.services.llm.router import LLMRouter, get_llm_router


class ScriptedProvider:
    """Answers chat with 'ok' (15 tokens) and memory extraction with a scripted JSON."""

    name = "scripted"

    def __init__(self, extraction=None, extraction_error=False) -> None:
        self.extraction = extraction if extraction is not None else []
        self.extraction_error = extraction_error
        self.systems: list[str] = []

    def is_configured(self) -> bool:
        return True

    def generate(self, system, turns):
        self.systems.append(system)
        if "memory extraction" in system:
            if self.extraction_error:
                raise LLMError("llm_error", "boom")
            return LLMResult(json.dumps(self.extraction), 20, 5, 25, "scripted", "s-1")
        return LLMResult("ok", 10, 5, 15, "scripted", "s-1")


@pytest.fixture()
def learning_on():
    cfg = get_settings()
    cfg.memory_ai_extraction = True
    yield
    cfg.memory_ai_extraction = False


def _use(provider):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])


def _chat(client, headers, text):
    return client.post("/api/v1/chat", json={"message": text}, headers=headers)


def _list(client, headers):
    return client.get("/api/v1/memories", headers=headers).json()


MSG = "I always want short answers and I really dislike long introductions"
CAND = [{"category": "dislike", "title": "Long intros", "content": "Dislikes long introductions"}]


def test_manual_secret_is_rejected(client, make_user) -> None:
    _, h = make_user()
    r = client.post(
        "/api/v1/memories",
        json={"title": "wifi", "content": "my password is hunter2"},
        headers=h,
    )
    assert r.status_code == 422
    assert r.json()["detail"]["code"] == "memory_sensitive"
    r = client.post(
        "/api/v1/memories",
        json={"title": "card", "content": "number 4111 1111 1111 1111"},
        headers=h,
    )
    assert r.status_code == 422


def test_manual_duplicate_is_rejected(client, make_user) -> None:
    _, h = make_user()
    body = {"title": "Tea", "content": "I like tea without sugar"}
    assert client.post("/api/v1/memories", json=body, headers=h).status_code == 201
    r = client.post(
        "/api/v1/memories",
        json={"title": "Tea again", "content": "I like tea without sugar."},
        headers=h,
    )
    assert r.status_code == 409
    assert r.json()["detail"]["code"] == "already_saved"


def test_learning_switch_defaults_on_and_can_be_turned_off(client, make_user) -> None:
    _, h = make_user()
    assert client.get("/api/v1/memories/settings/learning", headers=h).json() == {"enabled": True}
    r = client.patch("/api/v1/memories/settings/learning", json={"enabled": False}, headers=h)
    assert r.json() == {"enabled": False}
    assert client.get("/api/v1/memories/settings/learning", headers=h).json() == {"enabled": False}


def test_explicit_remember_is_blocked_when_learning_is_off(client, make_user) -> None:
    _use(ScriptedProvider())
    _, h = make_user()
    client.patch("/api/v1/memories/settings/learning", json={"enabled": False}, headers=h)
    assert _chat(client, h, "মনে রাখো আমি চা পছন্দ করি").status_code == 200
    assert _list(client, h) == []


def test_explicit_remember_never_saves_secrets(client, make_user) -> None:
    _use(ScriptedProvider())
    _, h = make_user()
    assert _chat(client, h, "remember that my password is hunter2").status_code == 200
    assert _list(client, h) == []


def test_ai_suggestion_waits_for_approval(client, make_user, learning_on) -> None:
    provider = ScriptedProvider(CAND)
    _use(provider)
    _, h = make_user()
    assert _chat(client, h, MSG).status_code == 200

    items = _list(client, h)
    assert len(items) == 1
    assert items[0]["is_confirmed"] is False
    assert items[0]["source"] == "ai_suggested"

    # Not used in chats while it is only a suggestion.
    _chat(client, h, "another long question about something else")
    assert not any("Dislikes long introductions" in s for s in provider.systems)

    # After the user approves it, it is used.
    mid = items[0]["id"]
    r = client.patch(f"/api/v1/memories/{mid}", json={"is_confirmed": True}, headers=h)
    assert r.json()["is_confirmed"] is True
    _chat(client, h, "one more long question for the assistant")
    assert "Dislikes long introductions" in provider.systems[-1]


def test_ai_suggestion_skipped_when_learning_off(client, make_user, learning_on) -> None:
    provider = ScriptedProvider(CAND)
    _use(provider)
    _, h = make_user()
    client.patch("/api/v1/memories/settings/learning", json={"enabled": False}, headers=h)
    assert _chat(client, h, MSG).status_code == 200
    assert _list(client, h) == []
    assert not any("memory extraction" in s for s in provider.systems)


def test_ai_secret_suggestion_is_dropped(client, make_user, learning_on) -> None:
    secret = [{"category": "note", "title": "key", "content": "My api key is AIzaSyABCDEFGHIJKLMNOPQRSTUV"}]
    _use(ScriptedProvider(secret))
    _, h = make_user()
    assert _chat(client, h, MSG).status_code == 200
    assert _list(client, h) == []


def test_extraction_failure_does_not_break_chat(client, make_user, learning_on) -> None:
    _use(ScriptedProvider(extraction_error=True))
    _, h = make_user()
    r = _chat(client, h, MSG)
    assert r.status_code == 200
    assert r.json()["reply"]["content"] == "ok"
    assert _list(client, h) == []


def test_extraction_tokens_counted_but_not_as_a_request(client, make_user, learning_on) -> None:
    _use(ScriptedProvider(CAND))
    _, h = make_user()
    assert _chat(client, h, MSG).status_code == 200
    usage = client.get("/api/v1/me", headers=h).json()["usage"]
    assert usage["requests_today"] == 1
    assert usage["tokens_today"] == 15 + 25


def test_editing_a_suggestion_confirms_it(client, make_user, learning_on) -> None:
    _use(ScriptedProvider(CAND))
    _, h = make_user()
    _chat(client, h, MSG)
    mid = _list(client, h)[0]["id"]
    r = client.patch(
        f"/api/v1/memories/{mid}", json={"content": "Wants very short answers"}, headers=h
    )
    assert r.status_code == 200
    assert r.json()["is_confirmed"] is True


def test_parse_candidates_handles_fences_and_garbage() -> None:
    from app.services.memory_extractor import parse_candidates

    good = '```json\n[{"category":"note","title":"t","content":"likes cricket a lot"}]\n```'
    assert len(parse_candidates(good)) == 1
    assert parse_candidates("no json here") == []
    assert parse_candidates("[1, 2, 3]") == []
