import os

# Must be set BEFORE the app is imported.
os.environ["ADMIN_EMAIL"] = "owner@evox.dev"
os.environ["ADMIN_PASSWORD"] = "OwnerPass123!"
os.environ["JWT_SECRET"] = "t" * 48
os.environ["DATABASE_URL"] = "sqlite://"
os.environ["AUTO_CREATE_TABLES"] = "false"
os.environ["DEFAULT_DAILY_REQUEST_LIMIT"] = "3"
os.environ["DEFAULT_DAILY_TOKEN_LIMIT"] = "1000"
os.environ["MEMORY_AI_EXTRACTION"] = "false"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import create_engine  # noqa: E402
from sqlalchemy.orm import sessionmaker  # noqa: E402
from sqlalchemy.pool import StaticPool  # noqa: E402

from app.core.ratelimit import login_limiter, register_limiter  # noqa: E402
from app.db import models  # noqa: E402,F401
from app.db.session import Base, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.services.auth_service import seed_admin  # noqa: E402

ADMIN_EMAIL = "owner@evox.dev"
ADMIN_PASSWORD = "OwnerPass123!"
USER_PASSWORD = "UserPass123!"


@pytest.fixture()
def client():
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool
    )
    Base.metadata.create_all(engine)
    factory = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)
    with factory() as db:
        seed_admin(db)

    def override_get_db():
        db = factory()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = override_get_db
    login_limiter.reset()
    register_limiter.reset()
    test_client = TestClient(app)
    test_client.session_factory = factory  # type: ignore[attr-defined]
    yield test_client
    app.dependency_overrides.clear()


def login(client, email, password):
    return client.post("/api/v1/auth/login", json={"email": email, "password": password})


def bearer(token):
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture()
def admin_headers(client):
    r = login(client, ADMIN_EMAIL, ADMIN_PASSWORD)
    assert r.status_code == 200, r.text
    return bearer(r.json()["access_token"])


@pytest.fixture()
def make_user(client, admin_headers):
    """Invites an email, registers it, returns (tokens_json, headers)."""

    def _make(email="alice@evox.dev"):
        r = client.post("/api/v1/admin/allowed-emails", json={"email": email}, headers=admin_headers)
        assert r.status_code == 201, r.text
        r = client.post(
            "/api/v1/auth/register", json={"email": email, "password": USER_PASSWORD}
        )
        assert r.status_code == 201, r.text
        data = r.json()
        return data, bearer(data["access_token"])

    return _make
