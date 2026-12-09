"""데모용. 두 번째 테스트는 일부러 실패한다."""

from fastapi.testclient import TestClient

from app import app

client = TestClient(app)


def test_health_passes():
    assert client.get("/health").json() == {"status": "ok"}


def test_health_intentionally_fails():
    assert client.get("/health").json() == {"status": "unhealthy"}
