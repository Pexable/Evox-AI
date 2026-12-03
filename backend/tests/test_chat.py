import pytest

from app.main import app
from app.services.llm.base import ChatTurn, LLMError, LLMResult
from app.services.llm.router import LLMRouter, get_llm_router
from tests.conftest import bearer, login


class FakeProvider:
    name = "fake"

    def __init__(self, tokens: int = 15, error: LLMError | None = None, configured: bool = True):
        self.tokens = tokens
        self.error = error
        self.configured = configured
        self.calls: list[list] = []

    def is_configured(self) -> bool:
        return self.configured

    def generate(self, system, turns):
        self.calls.append(list(turns))
        if self.error:
            raise self.error
        return LLMResult(
            text=f"echo: {turns[-1].content}",
            prompt_tokens=10,
            completion_tokens=self.tokens - 10,
            total_tokens=self.tokens,
            provider="fake",
            model="fake-1",
        )


@pytest.fixture()
def use_provider(client):
    def _use(provider):
        app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
        return provider

    return _use


def test_chat_creates_conversation_and_counts_usage(client, make_user, use_provider):
    provider = use_provider(FakeProvider(tokens=15))
    _, headers = make_user("alice@evox.dev")

    r = client.post("/api/v1/chat", json={"message": "  hello  "}, headers=headers)
    assert r.status_code == 200, r.text
    data = r.json()
    assert data["reply"]["role"] == "assistant"
    assert data["reply"]["content"] == "echo: hello"
    assert data["title"] == "hello"
    assert data["usage"]["requests_today"] == 1
    assert data["usage"]["tokens_today"] == 15
    assert len(provider.calls[0]) == 1


def test_followup_sends_history(client, make_user, use_provider):
    provider = use_provider(FakeProvider())
    _, headers = make_user("alice@evox.dev")
    first = client.post("/api/v1/chat", json={"message": "one"}, headers=headers).json()
    client.post(
        "/api/v1/chat",
        json={"message": "two", "conversation_id": first["conversation_id"]},
        headers=headers,
    )
    turns = provider.calls[1]
    assert [t.content for t in turns] == ["one", "echo: one", "two"]
    assert [t.role for t in turns] == ["user", "assistant", "user"]


def test_cannot_use_someone_elses_conversation(client, make_user, use_provider):
    use_provider(FakeProvider())
    _, alice = make_user("alice@evox.dev")
    _, bob = make_user("bob@evox.dev")
    conv = client.post("/api/v1/chat", json={"message": "secret"}, headers=alice).json()
    cid = conv["conversation_id"]

    assert client.post(
        "/api/v1/chat", json={"message": "hi", "conversation_id": cid}, headers=bob
    ).status_code == 404
    assert client.get(f"/api/v1/conversations/{cid}/messages", headers=bob).status_code == 404
    assert client.delete(f"/api/v1/conversations/{cid}", headers=bob).status_code == 404
    assert client.get("/api/v1/conversations", headers=bob).json() == []


def test_request_quota_blocks_before_calling_ai(client, make_user, use_provider):
    provider = use_provider(FakeProvider(tokens=12))
    _, headers = make_user("alice@evox.dev")  # 3 requests per day in tests
    for _ in range(3):
        assert client.post("/api/v1/chat", json={"message": "hi"}, headers=headers).status_code == 200
    r = client.post("/api/v1/chat", json={"message": "hi"}, headers=headers)
    assert r.status_code == 429
    assert r.json()["detail"]["code"] == "quota_exceeded"
    assert len(provider.calls) == 3  # the 4th request never reached the AI


def test_token_quota_blocks_next_chat(client, admin_headers, make_user, use_provider):
    use_provider(FakeProvider(tokens=60))
    data, headers = make_user("alice@evox.dev")
    client.patch(
        f"/api/v1/admin/users/{data['user']['id']}",
        json={"daily_token_limit": 50},
        headers=admin_headers,
    )
    # First answer used 60 tokens (the work already happened, so it is delivered and counted).
    assert client.post("/api/v1/chat", json={"message": "hi"}, headers=headers).status_code == 200
    r = client.post("/api/v1/chat", json={"message": "again"}, headers=headers)
    assert r.status_code == 429
    assert r.json()["detail"]["code"] == "token_quota_exceeded"


def test_ai_failure_saves_nothing_and_charges_nothing(client, make_user, use_provider):
    use_provider(FakeProvider(error=LLMError("llm_error", "AI broke.", 502)))
    _, headers = make_user("alice@evox.dev")
    r = client.post("/api/v1/chat", json={"message": "hi"}, headers=headers)
    assert r.status_code == 502
    assert r.json()["detail"]["code"] == "llm_error"
    assert client.get("/api/v1/conversations", headers=headers).json() == []
    assert client.get("/api/v1/me", headers=headers).json()["usage"]["requests_today"] == 0


def test_not_configured(client, make_user, use_provider):
    use_provider(FakeProvider(configured=False))
    _, headers = make_user("alice@evox.dev")
    r = client.post("/api/v1/chat", json={"message": "hi"}, headers=headers)
    assert r.status_code == 503
    assert r.json()["detail"]["code"] == "llm_not_configured"


def test_message_validation(client, make_user, use_provider):
    use_provider(FakeProvider())
    _, headers = make_user("alice@evox.dev")
    assert client.post("/api/v1/chat", json={"message": "   "}, headers=headers).status_code == 422
    too_long = "x" * 4001
    r = client.post("/api/v1/chat", json={"message": too_long}, headers=headers)
    assert r.status_code == 422


def test_chat_requires_login(client):
    assert client.post("/api/v1/chat", json={"message": "hi"}).status_code == 401


def test_list_read_and_delete(client, make_user, use_provider):
    use_provider(FakeProvider())
    _, headers = make_user("alice@evox.dev")
    cid = client.post("/api/v1/chat", json={"message": "hello"}, headers=headers).json()[
        "conversation_id"
    ]
    convs = client.get("/api/v1/conversations", headers=headers).json()
    assert [c["id"] for c in convs] == [cid]
    msgs = client.get(f"/api/v1/conversations/{cid}/messages", headers=headers).json()
    assert [m["role"] for m in msgs] == ["user", "assistant"]
    assert client.delete(f"/api/v1/conversations/{cid}", headers=headers).status_code == 204
    assert client.get("/api/v1/conversations", headers=headers).json() == []


def test_router_falls_back_to_second_brain(client):
    first = FakeProvider(error=LLMError("llm_timeout", "slow", 504))
    second = FakeProvider()
    result = LLMRouter([first, second]).generate("sys", [ChatTurn("user", "hi")])
    assert result.provider == "fake" and len(second.calls) == 1


def test_router_does_not_fall_back_on_auth_error(client):
    first = FakeProvider(error=LLMError("llm_auth", "bad key", 502))
    second = FakeProvider()
    with pytest.raises(LLMError) as exc:
        LLMRouter([first, second]).generate("sys", [ChatTurn("user", "hi")])
    assert exc.value.code == "llm_auth" and second.calls == []


def test_login_unaffected(client, make_user):
    make_user("alice@evox.dev")
    assert login(client, "alice@evox.dev", "UserPass123!").status_code == 200
    assert bearer("x") == {"Authorization": "Bearer x"}
