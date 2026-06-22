from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health():
    r = client.get("/health")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ok"
    assert "model_version" in body


def test_predict_positive():
    r = client.post("/predict", json={"text": "I absolutely love this, fantastic!"})
    assert r.status_code == 200
    body = r.json()
    assert body["label"] in {"positive", "negative"}
    assert 0.0 <= body["confidence"] <= 1.0
    assert set(body["scores"]) == {"positive", "negative"}
    assert body["model_version"]


def test_predict_validation():
    # empty text fails min_length=1 -> 422
    r = client.post("/predict", json={"text": ""})
    assert r.status_code == 422


def test_metrics_exposed():
    client.get("/health")  # generate at least one request
    r = client.get("/metrics")
    assert r.status_code == 200
    assert "http_requests_total" in r.text
    assert "http_request_duration_seconds" in r.text
