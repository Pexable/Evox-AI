import pytest

from tests.conftest import ADMIN_EMAIL, USER_PASSWORD, bearer, login

ADMIN_ROUTES = [
    ("get", "/api/v1/admin/allowed-emails", None),
    ("post", "/api/v1/admin/allowed-emails", {"email": "x@evox.dev"}),
    ("delete", "/api/v1/admin/allowed-emails/x@evox.dev", None),
    ("get", "/api/v1/admin/users", None),
    ("patch", "/api/v1/admin/users/1", {"status": "suspended"}),
    ("post", "/api/v1/admin/users/1/reset-usage", None),
    ("get", "/api/v1/admin/audit", None),
]


@pytest.mark.parametrize("method,url,body", ADMIN_ROUTES)
def test_admin_routes_reject_anonymous(client, method, url, body):
    r = client.request(method, url, json=body)
    assert r.status_code == 401


@pytest.mark.parametrize("method,url,body", ADMIN_ROUTES)
def test_admin_routes_reject_normal_user(client, make_user, method, url, body):
    _, headers = make_user("alice@evox.dev")
    r = client.request(method, url, json=body, headers=headers)
    assert r.status_code == 403
    assert r.json()["detail"]["code"] == "admin_only"


def test_invite_list_duplicate_and_remove(client, admin_headers):
    r = client.post(
        "/api/v1/admin/allowed-emails",
        json={"email": "dev@evox.dev", "note": "friend"},
        headers=admin_headers,
    )
    assert r.status_code == 201
    assert client.post(
        "/api/v1/admin/allowed-emails", json={"email": "DEV@evox.dev"}, headers=admin_headers
    ).status_code == 409

    rows = client.get("/api/v1/admin/allowed-emails", headers=admin_headers).json()
    assert [x["email"] for x in rows] == ["dev@evox.dev"]

    assert client.delete(
        "/api/v1/admin/allowed-emails/dev@evox.dev", headers=admin_headers
    ).status_code == 204
    assert client.delete(
        "/api/v1/admin/allowed-emails/dev@evox.dev", headers=admin_headers
    ).status_code == 404


def test_cannot_remove_admin_email(client, admin_headers):
    r = client.delete(f"/api/v1/admin/allowed-emails/{ADMIN_EMAIL}", headers=admin_headers)
    assert r.status_code == 400


def test_removing_invite_suspends_existing_user(client, admin_headers, make_user):
    _, headers = make_user("alice@evox.dev")
    client.delete("/api/v1/admin/allowed-emails/alice@evox.dev", headers=admin_headers)
    assert client.get("/api/v1/me", headers=headers).status_code == 403
    assert login(client, "alice@evox.dev", USER_PASSWORD).status_code == 403


def test_suspend_is_immediate_and_reversible(client, admin_headers, make_user):
    data, headers = make_user("alice@evox.dev")
    uid = data["user"]["id"]

    r = client.patch(f"/api/v1/admin/users/{uid}", json={"status": "suspended"}, headers=admin_headers)
    assert r.status_code == 200 and r.json()["status"] == "suspended"

    # Existing access token stops working at once.
    r = client.get("/api/v1/me", headers=headers)
    assert r.status_code == 403 and r.json()["detail"]["code"] == "account_suspended"
    # Login and refresh are blocked.
    assert login(client, "alice@evox.dev", USER_PASSWORD).status_code == 403
    r = client.post("/api/v1/auth/refresh", json={"refresh_token": data["refresh_token"]})
    assert r.status_code in (401, 403)

    client.patch(f"/api/v1/admin/users/{uid}", json={"status": "active"}, headers=admin_headers)
    assert login(client, "alice@evox.dev", USER_PASSWORD).status_code == 200


def test_cannot_suspend_admin(client, admin_headers):
    users = client.get("/api/v1/admin/users", headers=admin_headers).json()
    admin_id = next(u["id"] for u in users if u["email"] == ADMIN_EMAIL)
    r = client.patch(
        f"/api/v1/admin/users/{admin_id}", json={"status": "suspended"}, headers=admin_headers
    )
    assert r.status_code == 400


def test_update_validation(client, admin_headers, make_user):
    data, _ = make_user("alice@evox.dev")
    uid = data["user"]["id"]
    assert client.patch(
        f"/api/v1/admin/users/{uid}", json={"daily_request_limit": -5}, headers=admin_headers
    ).status_code == 422
    assert client.patch(f"/api/v1/admin/users/{uid}", json={}, headers=admin_headers).status_code == 400
    assert client.patch(
        "/api/v1/admin/users/9999", json={"status": "active"}, headers=admin_headers
    ).status_code == 404


def test_audit_log_records_actions(client, admin_headers, make_user):
    make_user("alice@evox.dev")
    actions = [a["action"] for a in client.get("/api/v1/admin/audit", headers=admin_headers).json()]
    assert "allowlist.add" in actions
    assert "user.register" in actions
