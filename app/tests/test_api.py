"""Unit tests. They mock the database, so CI can run them without MariaDB."""
import pytest

from orders_api import db
from orders_api.main import create_app


@pytest.fixture
def client():
    app = create_app()
    app.testing = True
    return app.test_client()


def test_healthz_needs_no_database(client):
    resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_readyz_ok_when_db_answers(client, monkeypatch):
    monkeypatch.setattr(db, "ping", lambda: None)
    assert client.get("/readyz").status_code == 200


def test_readyz_503_when_db_down(client, monkeypatch):
    def boom():
        raise ConnectionError("db unreachable")
    monkeypatch.setattr(db, "ping", boom)
    resp = client.get("/readyz")
    assert resp.status_code == 503
    assert resp.get_json()["status"] == "not ready"


def test_version_reads_env(client, monkeypatch):
    monkeypatch.setenv("APP_VERSION", "1.2.3")
    monkeypatch.setenv("GIT_SHA", "abc1234")
    body = client.get("/version").get_json()
    assert body["version"] == "1.2.3"
    assert body["commit"] == "abc1234"


def test_create_order_validates_input(client):
    assert client.post("/orders", json={}).status_code == 400
    assert client.post("/orders", json={"item": "x" * 65}).status_code == 400


def test_create_order(client, monkeypatch):
    monkeypatch.setattr(db, "create_order", lambda item: 42)
    resp = client.post("/orders", json={"item": "green tea"})
    assert resp.status_code == 201
    assert resp.get_json() == {"id": 42, "item": "green tea"}
