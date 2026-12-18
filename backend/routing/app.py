"""ASGI routing service implementing POST /v1/route from contracts/api/openapi-v1.yaml."""

from __future__ import annotations

import hashlib
import json
import math
import os
import threading
import time
from collections import OrderedDict, deque
from contextlib import asynccontextmanager
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from starlette.applications import Starlette
from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.routing.anti_442 import RouteNoPathError, UpstreamUnavailableError
from backend.routing.valhalla_client import ValhallaClient

MAX_REQUEST_BODY_BYTES, MAX_DEVICE_TOKEN_LEN = 262_144, 256


def _reject_non_finite(token: str) -> None:
    raise ValueError(f"Non-finite JSON constant rejected: {token}")


class GeoPoint(BaseModel):
    model_config = ConfigDict(strict=True)
    lat: float = Field(..., ge=-90.0, le=90.0)
    lon: float = Field(..., ge=-180.0, le=180.0)

class RouteRequest(BaseModel):
    model_config = ConfigDict(strict=True)
    origin: GeoPoint
    destination: GeoPoint
    via_points: list[GeoPoint] = Field(default_factory=list, max_length=20)
    mode: Literal["motorcycle", "car", "walk"]
    alternates: int = Field(default=2, ge=0, le=2)
    prefer_main_roads: bool = False
    heading_deg: int | None = Field(default=None, ge=0, le=359)
    heading_tolerance_deg: int = Field(default=60, ge=15, le=90)
    search_radius_m: int = Field(default=35, ge=15, le=500)
    anti_442_tier: int = Field(default=1, ge=1, le=3)

class RouteStep(BaseModel):
    maneuver_id: int = Field(..., ge=0, le=15)
    roundabout_exit: int = Field(default=0, ge=0, le=8)
    distance_m: int = Field(..., ge=0)
    street_name: str
    location: GeoPoint

class RouteCandidate(BaseModel):
    distance_m: int = Field(..., ge=0)
    duration_s: int = Field(..., ge=0)
    polyline6: str = Field(..., min_length=1)
    steps: list[RouteStep]
    has_last_mile_walk: bool = False
    last_mile_walk_m: int = Field(default=0, ge=0)

class RouteResponse(BaseModel):
    routes: list[RouteCandidate]

class ApiError(BaseModel):
    error_code: str = Field(..., min_length=1)
    upstream_code: int | None = None
    retryable: bool
    fallback_offline: bool
    retry_after_s: int | None = Field(default=None, ge=0)


class _DeviceTokenRateLimiter:
    """CGNAT-safe O(1) LRU-bounded sliding-window limiter keyed by X-Device-Token hash."""

    def __init__(self, max_requests: int, window_s: int, max_buckets: int = 10_000) -> None:
        self.max_requests, self.window_s, self.max_buckets = max(1, max_requests), max(1, window_s), max(1, max_buckets)
        self._buckets: OrderedDict[bytes, deque[float]] = OrderedDict()
        self._lock = threading.Lock()

    def allow(self, device_token: str) -> tuple[bool, int]:
        key = hashlib.blake2s(device_token.encode("utf-8"), digest_size=16).digest()
        now = time.monotonic()
        cutoff = now - self.window_s
        with self._lock:
            bucket = self._buckets.get(key)
            if bucket is None:
                while len(self._buckets) >= self.max_buckets:
                    self._buckets.popitem(last=False)
                bucket = self._buckets[key] = deque()
            else:
                self._buckets.move_to_end(key)
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()
            if len(bucket) >= self.max_requests:
                return False, max(1, int(math.ceil(self.window_s - (now - bucket[0]))))
            bucket.append(now)
            return True, 0


def _err(status: int, code: str, *, retryable: bool, fallback_offline: bool, upstream_code: int | None = None, retry_after_s: int | None = None) -> JSONResponse:
    body = ApiError(error_code=code, upstream_code=upstream_code, retryable=retryable, fallback_offline=fallback_offline, retry_after_s=retry_after_s).model_dump(exclude_none=True)
    return JSONResponse(status_code=status, content=body, headers={"Retry-After": str(retry_after_s)} if retry_after_s is not None else None)


async def _read_bounded_body(request: Request) -> bytes | None:
    raw_cl = request.headers.get("Content-Length")
    if raw_cl is not None:
        try:
            if not (0 <= int(raw_cl.strip()) <= MAX_REQUEST_BODY_BYTES):
                return None
        except ValueError:
            return None
    buf = bytearray()
    async for chunk in request.stream():
        if len(buf) + len(chunk) > MAX_REQUEST_BODY_BYTES:
            return None
        buf.extend(chunk)
    return bytes(buf)


def create_app(
    valhalla_client: ValhallaClient | None = None, rate_limit_max: int | None = None,
    rate_limit_window_s: int | None = None, rate_limit_max_buckets: int = 10_000,
) -> Starlette:
    owns_client, client = valhalla_client is None, valhalla_client or ValhallaClient()
    max_req = rate_limit_max if rate_limit_max is not None else int(os.getenv("NAVI_RATE_LIMIT_MAX", "60"))
    win_s = rate_limit_window_s if rate_limit_window_s is not None else int(os.getenv("NAVI_RATE_LIMIT_WINDOW_S", "60"))
    limiter = _DeviceTokenRateLimiter(max_requests=max_req, window_s=win_s, max_buckets=rate_limit_max_buckets)

    @asynccontextmanager
    async def _lifespan(_app: Starlette):
        try:
            yield
        finally:
            if owns_client: client.close()

    async def compute_route(request: Request) -> JSONResponse:
        token = (request.headers.get("X-Device-Token") or "").strip()
        if not token or len(token) > MAX_DEVICE_TOKEN_LEN:
            return _err(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return _err(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        raw_body = await _read_bounded_body(request)
        if raw_body is None:
            return _err(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            parsed = json.loads(raw_body.decode("utf-8"), parse_constant=_reject_non_finite)
            if not isinstance(parsed, dict) or ("heading_deg" in parsed and parsed["heading_deg"] is None):
                raise ValueError("Invalid RouteRequest JSON shape")
            req_model = RouteRequest.model_validate(parsed)
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError, ValidationError):
            return _err(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            result = await run_in_threadpool(client.compute_ranked_routes, req_model.model_dump())
            validated = RouteResponse.model_validate(result)
        except RouteNoPathError as exc:
            return _err(400, "ROUTE_NO_PATH", retryable=False, fallback_offline=False, upstream_code=exc.upstream_code)
        except (UpstreamUnavailableError, ValidationError) as exc:
            code = exc.error_code if isinstance(exc, UpstreamUnavailableError) else "NET_SERVER_ERROR"
            retry = exc.retry_after_s if isinstance(exc, UpstreamUnavailableError) else 5
            return _err(503, code, retryable=True, fallback_offline=True, retry_after_s=retry)
        return JSONResponse(status_code=200, content=validated.model_dump())

    app_inst = Starlette(
        routes=[Route("/healthz", lambda _r: JSONResponse({"status": "ok"}), methods=["GET"]), Route("/v1/route", compute_route, methods=["POST"])],
        lifespan=_lifespan,
    )
    app_inst.state.rate_limiter = limiter
    return app_inst


app = create_app()
