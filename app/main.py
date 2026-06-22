"""FastAPI inference service.

Endpoints:
  GET  /health        liveness/readiness probe target
  POST /predict       run the model on {"text": "..."}
  GET  /metrics       Prometheus exposition (scraped via ServiceMonitor)
  GET  /debug/error   intentionally returns 500 (to demo the HighErrorRate alert)
  GET  /              tiny index
"""

from __future__ import annotations

import time

from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from pydantic import BaseModel, Field

from app.model import MODEL_VERSION
from app.model import predict as model_predict

app = FastAPI(title="Mini AI Inference Platform", version="1.0.0")

# ---- metrics -------------------------------------------------------------- #
REQUESTS = Counter(
    "http_requests_total",
    "Total HTTP requests",
    ["method", "path", "status"],
)
LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["method", "path"],
)
PREDICTIONS = Counter(
    "model_predictions_total",
    "Total predictions by label",
    ["label"],
)


def _route_path(request: Request) -> str:
    """Use the matched route template (e.g. /predict) so label cardinality
    stays bounded even if someone hits random URLs."""
    route = request.scope.get("route")
    return getattr(route, "path", request.url.path)


@app.middleware("http")
async def metrics_middleware(request: Request, call_next):
    start = time.perf_counter()
    method = request.method
    try:
        response = await call_next(request)
        status = response.status_code
    except Exception:
        path = _route_path(request)
        REQUESTS.labels(method, path, "500").inc()
        LATENCY.labels(method, path).observe(time.perf_counter() - start)
        raise
    path = _route_path(request)
    REQUESTS.labels(method, path, str(status)).inc()
    LATENCY.labels(method, path).observe(time.perf_counter() - start)
    return response


# ---- schemas -------------------------------------------------------------- #
class PredictRequest(BaseModel):
    text: str = Field(..., min_length=1, examples=["I love this product"])


class PredictResponse(BaseModel):
    # silence pydantic's "model_" protected-namespace warning for model_version
    model_config = {"protected_namespaces": ()}

    label: str
    confidence: float
    scores: dict[str, float]
    model_version: str


# ---- endpoints ------------------------------------------------------------ #
@app.get("/health")
def health():
    return {"status": "ok", "model_version": MODEL_VERSION}


@app.post("/predict", response_model=PredictResponse)
def predict(req: PredictRequest):
    out = model_predict(req.text)
    PREDICTIONS.labels(out["label"]).inc()
    return PredictResponse(model_version=MODEL_VERSION, **out)


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/debug/error", include_in_schema=False)
def debug_error():
    # Intentional 5xx for demoing the HighErrorRate alert. Not for production.
    raise HTTPException(status_code=500, detail="synthetic error for alert demo")


@app.get("/", include_in_schema=False)
def root():
    return {"service": "mini-ai-inference", "docs": "/docs", "metrics": "/metrics"}
