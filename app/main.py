"""KubePulse - Kubernetes FinOps & SRE analyzer (simulated data)."""
import asyncio
import json
import logging
import math
import sys
import time
from pathlib import Path

from fastapi import FastAPI, Query, Request, Response
from fastapi.responses import FileResponse, JSONResponse
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)

STATIC_DIR = Path(__file__).parent / "static"

# t3.medium (2 vCPU) on-demand in ap-south-1 is roughly $0.0416/hr -> per vCPU-hour:
CPU_RATE_USD_PER_VCPU_HR = 0.0208
FAULT_DURATION_S = 30
EXEMPT_FROM_FAULTS = {"/healthz", "/metrics"}


# ---------------------------------------------------------------- logging
class JsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        entry = {
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(record.created))
            + f".{int(record.msecs):03d}Z",
            "level": record.levelname,
            "logger": record.name,
            "msg": record.getMessage(),
        }
        extra = getattr(record, "fields", None)
        if extra:
            entry.update(extra)
        if record.exc_info:
            entry["exc"] = self.formatException(record.exc_info)
        return json.dumps(entry)


def _json_handler() -> logging.Handler:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    return handler


log = logging.getLogger("kubepulse")
log.setLevel(logging.INFO)
log.handlers = [_json_handler()]
log.propagate = False

# ---------------------------------------------------------------- metrics
registry = CollectorRegistry()
REQUESTS = Counter(
    "kubepulse_requests",  # exposed as kubepulse_requests_total
    "Total HTTP requests handled by KubePulse",
    ["method", "path", "status"],
    registry=registry,
)
LATENCY = Histogram(
    "kubepulse_request_duration_seconds",
    "HTTP request latency in seconds",
    ["path"],
    registry=registry,
)
SIM_COST = Gauge(
    "kubepulse_simulated_cost_usd",
    "Simulated hourly cost (USD) of the monitored pods",
    registry=registry,
)
CPU_EFF = Gauge(
    "kubepulse_pod_cpu_efficiency",
    "Simulated fleet CPU efficiency (used / requested, 0-1)",
    registry=registry,
)

# ---------------------------------------------------------------- simulation
class Faults:
    spike_until = 0.0
    latency_until = 0.0
    latency_ms = 0


faults = Faults()

# name, namespace, cpu_request (vCPU), baseline cpu_used, mem_request_mi, mem_used_mi
POD_TEMPLATES = [
    ("checkout-api-7d9f", "shop", 1.0, 0.22, 1024, 410),
    ("payments-worker-5c4b", "shop", 2.0, 0.35, 2048, 700),
    ("search-indexer-8a1e", "search", 1.5, 0.90, 1536, 1100),
    ("recommender-6f3d", "ml", 4.0, 0.80, 8192, 2600),
    ("frontend-web-9b2a", "web", 0.5, 0.31, 512, 280),
    ("batch-reports-2e7c", "data", 2.0, 0.12, 4096, 650),
]


def build_pods() -> dict:
    now = time.time()
    spike = now < faults.spike_until
    pods = []
    for i, (name, ns, cpu_req, cpu_base, mem_req, mem_used) in enumerate(POD_TEMPLATES):
        jitter = 1 + 0.12 * math.sin(now / 5 + i)
        used = cpu_base * jitter * (1.8 if spike else 1.0)
        used = min(used, cpu_req * 0.98)
        cost_hr = cpu_req * CPU_RATE_USD_PER_VCPU_HR * (1.5 if spike else 1.0)
        waste_hr = (cpu_req - used) * CPU_RATE_USD_PER_VCPU_HR
        pods.append(
            {
                "name": name,
                "namespace": ns,
                "cpu_request": cpu_req,
                "cpu_used": round(used, 3),
                "mem_request_mi": mem_req,
                "mem_used_mi": mem_used,
                "efficiency": round(used / cpu_req, 3),
                "cost_hr": round(cost_hr, 5),
                "waste_hr": round(waste_hr, 5),
            }
        )
    total_req = sum(p["cpu_request"] for p in pods)
    total_used = sum(p["cpu_used"] for p in pods)
    totals = {
        "cost_hr": round(sum(p["cost_hr"] for p in pods), 5),
        "waste_hr": round(sum(p["waste_hr"] for p in pods), 5),
        "efficiency": round(total_used / total_req, 3),
    }
    faults_state = {
        "spike": spike,
        "latency_ms": faults.latency_ms if now < faults.latency_until else 0,
        "spike_seconds_left": max(0, round(faults.spike_until - now)),
        "latency_seconds_left": max(0, round(faults.latency_until - now)),
    }
    return {"pods": pods, "totals": totals, "faults": faults_state}


# ---------------------------------------------------------------- app
app = FastAPI(title="KubePulse", docs_url=None, redoc_url=None)


@app.on_event("startup")
async def _route_uvicorn_logs_to_json() -> None:
    for name in ("uvicorn", "uvicorn.error"):
        lg = logging.getLogger(name)
        lg.handlers = [_json_handler()]
        lg.propagate = False
    log.info("kubepulse started", extra={"fields": {"event": "startup"}})


@app.middleware("http")
async def observe(request: Request, call_next):
    path = request.url.path
    start = time.perf_counter()
    if (
        path not in EXEMPT_FROM_FAULTS
        and faults.latency_ms
        and time.time() < faults.latency_until
    ):
        await asyncio.sleep(faults.latency_ms / 1000)
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        duration = time.perf_counter() - start
        # Keep label cardinality bounded: unknown paths collapse to "other".
        label = path if path in KNOWN_PATHS else "other"
        REQUESTS.labels(request.method, label, str(status)).inc()
        LATENCY.labels(label).observe(duration)
        if path != "/metrics":
            log.info(
                "request",
                extra={
                    "fields": {
                        "method": request.method,
                        "path": path,
                        "status": status,
                        "duration_ms": round(duration * 1000, 2),
                    }
                },
            )


KNOWN_PATHS = {
    "/",
    "/healthz",
    "/metrics",
    "/api/pods",
    "/api/simulate/traffic-spike",
    "/api/simulate/latency",
    "/api/simulate/reset",
}


@app.get("/", include_in_schema=False)
async def index() -> FileResponse:
    return FileResponse(STATIC_DIR / "index.html")


@app.get("/healthz")
async def healthz() -> dict:
    return {"status": "ok"}


@app.get("/metrics")
async def metrics() -> Response:
    data = build_pods()
    SIM_COST.set(data["totals"]["cost_hr"])
    CPU_EFF.set(data["totals"]["efficiency"])
    return Response(generate_latest(registry), media_type=CONTENT_TYPE_LATEST)


@app.get("/api/pods")
async def api_pods() -> dict:
    return build_pods()


@app.post("/api/simulate/traffic-spike")
async def traffic_spike() -> dict:
    faults.spike_until = time.time() + FAULT_DURATION_S
    log.warning("traffic spike injected", extra={"fields": {"event": "fault", "type": "traffic_spike"}})
    return {"status": "spike started", "seconds": FAULT_DURATION_S}


@app.post("/api/simulate/latency")
async def inject_latency(ms: int = Query(800, ge=0, le=5000)) -> JSONResponse:
    faults.latency_ms = ms
    faults.latency_until = time.time() + FAULT_DURATION_S
    log.warning("latency injected", extra={"fields": {"event": "fault", "type": "latency", "ms": ms}})
    return JSONResponse({"status": "latency injected", "ms": ms, "seconds": FAULT_DURATION_S})


@app.post("/api/simulate/reset")
async def reset_faults() -> dict:
    faults.spike_until = 0.0
    faults.latency_until = 0.0
    faults.latency_ms = 0
    log.info("faults reset", extra={"fields": {"event": "fault", "type": "reset"}})
    return {"status": "reset"}
