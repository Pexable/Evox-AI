from tests.conftest import ADMIN_EMAIL, USER_PASSWORD, bearer, login


def test_health(client):
    assert client.get("/health").json()["status"] == "ok"


def test_register_blocked_when_not_invited(client):
    r = client.post(
        "/api/v1/auth/register", json={"email": "stranger@evox.dev", "password": USER_PASSWORD}
    )
    assert r.status_code == 403
    assert r.json()["detail"]["code"] == "not_invited"


def test_register_after_invite_and_me(client, make_user):
    data, headers = make_user("alice@evox.dev")
    assert data["user"]["role"] == "user"
    r = client.get("/api/v1/me", headers=headers)
    assert r.status_code == 200
    assert r.json()["user"]["email"] == "alice@evox.dev"
    assert r.json()["usage"]["requests_remaining"] == 3


def test_email_is_case_insensitive(client, admin_headers):
    client.post("/api/v1/admin/allowed-emails", json={"email": "Bob@Evox.dev"}, headers=admin_headers)
    r = client.post(
        "/api/v1/auth/register", json={"email": "BOB@evox.DEV", "password": USER_PASSWORD}
    )
    assert r.status_code == 201
    assert r.json()["user"]["email"] == "bob@evox.dev"


def test_cannot_register_admin_email(client):
    r = client.post(
        "/api/v1/auth/register", json={"email": ADMIN_EMAIL, "password": "SomethingElse123"}
    )
    assert r.status_code == 409


def test_duplicate_register(client, make_user):
    make_user("alice@evox.dev")
    r = client.post(
        "/api/v1/auth/register", json={"email": "alice@evox.dev", "password": USER_PASSWORD}
    )
    assert r.status_code == 409


def test_weak_password_rejected(client, admin_headers):
    client.post("/api/v1/admin/allowed-emails", json={"email": "c@evox.dev"}, headers=admin_headers)
    r = client.post("/api/v1/auth/register", json={"email": "c@evox.dev", "password": "short"})
    assert r.status_code == 422


def test_wrong_password_and_unknown_email_look_the_same(client, make_user):
    make_user("alice@evox.dev")
    a = login(client, "alice@evox.dev", "wrong-password")
    b = login(client, "nobody@evox.dev", "wrong-password")
    assert a.status_code == b.status_code == 401
    assert a.json() == b.json()


def test_login_rate_limit(client, make_user):
    make_user("alice@evox.dev")
    for _ in range(5):
        assert login(client, "alice@evox.dev", "bad-password").status_code == 401
    r = login(client, "alice@evox.dev", USER_PASSWORD)
    assert r.status_code == 429
    assert r.json()["detail"]["code"] == "too_many_attempts"


def test_me_requires_token(client):
    assert client.get("/api/v1/me").status_code == 401
    assert client.get("/api/v1/me", headers=bearer("garbage")).status_code == 401


def test_refresh_rotation_and_reuse_detection(client, make_user):
    data, _ = make_user("alice@evox.dev")
    old_refresh = data["refresh_token"]

    r1 = client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert r1.status_code == 200
    new_refresh = r1.json()["refresh_token"]
    assert new_refresh != old_refresh

    # Re-using the old token fails and kills the new session too.
    assert client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh}).status_code == 401
    assert client.post("/api/v1/auth/refresh", json={"refresh_token": new_refresh}).status_code == 401


def test_logout_revokes_refresh_token(client, make_user):
    data, _ = make_user("alice@evox.dev")
    r = client.post("/api/v1/auth/logout", json={"refresh_token": data["refresh_token"]})
    assert r.status_code == 204
    r = client.post("/api/v1/auth/refresh", json={"refresh_token": data["refresh_token"]})
    assert r.status_code == 401


def test_change_password(client, make_user):
    data, headers = make_user("alice@evox.dev")
    bad = client.post(
        "/api/v1/me/password",
        json={"current_password": "nope-nope", "new_password": "BrandNewPass1"},
        headers=headers,
    )
    assert bad.status_code == 400
    ok = client.post(
        "/api/v1/me/password",
        json={"current_password": USER_PASSWORD, "new_password": "BrandNewPass1"},
        headers=headers,
    )
    assert ok.status_code == 204
    assert login(client, "alice@evox.dev", USER_PASSWORD).status_code == 401
    assert login(client, "alice@evox.dev", "BrandNewPass1").status_code == 200
    # old refresh token no longer works
    r = client.post("/api/v1/auth/refresh", json={"refresh_token": data["refresh_token"]})
    assert r.status_code == 401
