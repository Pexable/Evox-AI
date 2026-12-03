from app.main import app
from app.services.llm.router import LLMRouter, get_llm_router
from tests.conftest import ADMIN_EMAIL
from tests.test_chat import FakeProvider


def test_usage_flag_unlimited_only_for_admin(client, admin_headers, make_user):
    assert client.get("/api/v1/me", headers=admin_headers).json()["usage"]["unlimited"] is True
    _, user_headers = make_user("alice@evox.dev")
    assert client.get("/api/v1/me", headers=user_headers).json()["usage"]["unlimited"] is False


def test_admin_can_chat_past_every_limit(client, admin_headers):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([FakeProvider(tokens=5000)])
    # Test settings: 3 requests and 1000 tokens per day for normal users.
    for _ in range(5):
        r = client.post("/api/v1/chat", json={"message": "hi"}, headers=admin_headers)
        assert r.status_code == 200, r.text
    usage = client.get("/api/v1/me", headers=admin_headers).json()["usage"]
    assert usage["requests_today"] == 5  # still counted, never blocked
    assert usage["tokens_today"] == 25000


def test_cannot_set_limits_on_the_owner(client, admin_headers):
    users = client.get("/api/v1/admin/users", headers=admin_headers).json()
    admin_id = next(u["id"] for u in users if u["email"] == ADMIN_EMAIL)
    r = client.patch(
        f"/api/v1/admin/users/{admin_id}",
        json={"daily_request_limit": 5},
        headers=admin_headers,
    )
    assert r.status_code == 400
    assert r.json()["detail"]["code"] == "admin_no_limits"


def test_system_endpoint_lists_brains_without_keys(client, admin_headers, make_user):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter(
        [FakeProvider(), FakeProvider(configured=False)]
    )
    r = client.get("/api/v1/admin/system", headers=admin_headers)
    assert r.status_code == 200
    body = r.json()
    assert body["app_name"] == "EVOX AI"
    assert [p["configured"] for p in body["providers"]] == [True, False]
    assert set(body["providers"][0]) == {"name", "configured", "model"}

    _, user_headers = make_user("alice@evox.dev")
    assert client.get("/api/v1/admin/system", headers=user_headers).status_code == 403
    assert client.get("/api/v1/admin/system").status_code == 401
