import os
import tempfile
import pytest

_tmp = tempfile.mkdtemp()
os.environ["JWT_SECRET"] = "test-secret-test-secret-test-secret-1234"
os.environ["DATABASE_URL"] = f"sqlite:///{_tmp}/test.db"

from fastapi.testclient import TestClient  # noqa: E402
from app.main import app  # noqa: E402
from app.bootstrap import init_database, create_owner  # noqa: E402
from app.db import SessionLocal  # noqa: E402


@pytest.fixture(scope="session")
def client():
    with TestClient(app) as c:
        with SessionLocal() as db:
            create_owner(db, "owner", "OwnerPassword123", "Owner")
        yield c


def login(client, username, password):
    r = client.post("/v1/auth/login", json={"username": username, "password": password})
    assert r.status_code == 200, r.text
    return {"Authorization": "Bearer " + r.json()["access_token"]}


@pytest.fixture(scope="session")
def owner(client):
    return login(client, "owner", "OwnerPassword123")


@pytest.fixture(autouse=True)
def _reset_rate_limits():
    from app import ratelimit
    ratelimit._events.clear()
    yield
