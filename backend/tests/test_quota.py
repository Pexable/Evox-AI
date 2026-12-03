import pytest
from fastapi import HTTPException
from sqlalchemy import select

from app.db.models import User
from app.services.quota_service import consume
from tests.conftest import ADMIN_EMAIL, bearer, login, ADMIN_PASSWORD


def test_request_limit_blocks_and_admin_can_reset(client, admin_headers, make_user):
    data, headers = make_user("alice@evox.dev")  # default limit in tests = 3
    for i in range(3):
        r = client.post("/api/v1/agent/ping", headers=headers)
        assert r.status_code == 200
        assert r.json()["usage"]["requests_remaining"] == 2 - i

    r = client.post("/api/v1/agent/ping", headers=headers)
    assert r.status_code == 429
    assert r.json()["detail"]["code"] == "quota_exceeded"

    uid = data["user"]["id"]
    assert client.post(f"/api/v1/admin/users/{uid}/reset-usage", headers=admin_headers).status_code == 204
    assert client.post("/api/v1/agent/ping", headers=headers).status_code == 200


def test_admin_can_raise_limit(client, admin_headers, make_user):
    data, headers = make_user("alice@evox.dev")
    uid = data["user"]["id"]
    client.patch(f"/api/v1/admin/users/{uid}", json={"daily_request_limit": 10}, headers=admin_headers)
    for _ in range(5):
        assert client.post("/api/v1/agent/ping", headers=headers).status_code == 200


def test_zero_limit_blocks_user(client, admin_headers, make_user):
    data, headers = make_user("alice@evox.dev")
    uid = data["user"]["id"]
    client.patch(f"/api/v1/admin/users/{uid}", json={"daily_request_limit": 0}, headers=admin_headers)
    assert client.post("/api/v1/agent/ping", headers=headers).status_code == 429


def test_token_limit_enforced(client, admin_headers, make_user):
    make_user("alice@evox.dev")  # token limit in tests = 1000
    with client.session_factory() as db:
        user = db.scalar(select(User).where(User.email == "alice@evox.dev"))
        consume(db, user, requests=1, tokens=900)
        with pytest.raises(HTTPException) as exc:
            consume(db, user, requests=1, tokens=200)
        assert exc.value.status_code == 429
        assert exc.value.detail["code"] == "token_quota_exceeded"


def test_admin_is_never_blocked(client, admin_headers):
    for _ in range(6):  # more than the default limit of 3
        assert client.post("/api/v1/agent/ping", headers=admin_headers).status_code == 200
