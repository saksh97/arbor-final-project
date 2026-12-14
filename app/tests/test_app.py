import pytest

from main import app
from ui_config import UI


@pytest.fixture()
def client():
    app.config.update(TESTING=True)
    return app.test_client()


def test_index_renders_headline(client):
    resp = client.get("/")
    assert resp.status_code == 200
    assert UI["headline"].encode() in resp.data


def test_healthz(client):
    resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_api_info_has_version_and_pod(client, monkeypatch):
    monkeypatch.setenv("APP_VERSION", "abc1234")
    monkeypatch.setenv("POD_NAME", "pod-1")
    data = client.get("/api/info").get_json()
    assert data["version"] == "abc1234"
    assert data["pod"] == "pod-1"
    assert data["headline"] == UI["headline"]


def test_metrics_exposed(client):
    client.get("/")
    resp = client.get("/metrics")
    assert resp.status_code == 200
    assert b"webapp_http_requests_total" in resp.data
