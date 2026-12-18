"""ASGI search router implementing GET /v1/search from contracts/api/openapi-v1.yaml."""

from __future__ import annotations

import math
import os
import re
from contextlib import asynccontextmanager

from pydantic import BaseModel, Field, ValidationError
from starlette.applications import Starlette
from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.rate_limit import DeviceTokenRateLimiter, extract_device_token
from backend.search.meili_client import MeiliSearchClient, SearchUnavailableError
from backend.search.vn_normalizer import fold_vn

MAX_QUERY_LEN = 160
MIN_LIMIT, MAX_LIMIT, DEFAULT_LIMIT = 1, 20, 5
_STRICT_FLOAT_RE = re.compile(r"^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$", re.ASCII)


class SearchItem(BaseModel):
    id: str = Field(..., min_length=1)
    name: str = Field(..., min_length=1)
    province_34: str = Field(..., min_length=1)
    legacy_province_63: str | None = None
    lat: float = Field(..., ge=-90.0, le=90.0)
    lon: float = Field(..., ge=-180.0, le=180.0)


class SearchResponse(BaseModel):
    items: list[SearchItem]


class ApiError(BaseModel):
    error_code: str = Field(..., min_length=1)
    upstream_code: int | None = None
    retryable: bool
    fallback_offline: bool
    retry_after_s: int | None = Field(default=None, ge=0)


def _err(status: int, code: str, *, retryable: bool, fallback_offline: bool, retry_after_s: int | None = None) -> JSONResponse:
    body = ApiError(error_code=code, retryable=retryable, fallback_offline=fallback_offline, retry_after_s=retry_after_s).model_dump(exclude_none=True)
    headers = {"Retry-After": str(retry_after_s)} if retry_after_s is not None else None
    return JSONResponse(status_code=status, content=body, headers=headers)


def _parse_finite_float(raw: str | None, lo: float, hi: float) -> tuple[bool, float | None]:
    if raw is None or raw == "":
        return True, None
    cleaned = raw.strip()
    if len(cleaned) > 32 or not _STRICT_FLOAT_RE.match(cleaned):
        return False, None
    val = float(cleaned)
    return (math.isfinite(val) and lo <= val <= hi), val


def _parse_limit(raw: str | None) -> int | None:
    if raw is None or raw == "":
        return DEFAULT_LIMIT
    cleaned = raw.strip()
    if not (cleaned.isascii() and cleaned.isdigit()) or len(cleaned) > 6:
        return None
    val = int(cleaned)
    return val if MIN_LIMIT <= val <= MAX_LIMIT else None


def _parse_bool(raw: str | None, default: bool = True) -> bool | None:
    if raw is None or raw == "":
        return default
    low = raw.strip().lower()
    if low in {"true", "1"}:
        return True
    if low in {"false", "0"}:
        return False
    return None


def create_search_routes(client: MeiliSearchClient, limiter: DeviceTokenRateLimiter) -> list[Route]:
    """Build reusable Starlette routes for GET /v1/search."""

    async def search_places(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return _err(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return _err(429, "SEARCH_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)

        qp = request.query_params
        raw_q = qp.get("q")
        if raw_q is None or not raw_q.strip() or len(raw_q) > MAX_QUERY_LEN or not fold_vn(raw_q):
            return _err(400, "SEARCH_OFFLINE_FALLBACK", retryable=False, fallback_offline=False)
        limit = _parse_limit(qp.get("limit"))
        include_legacy = _parse_bool(qp.get("include_legacy_63"), default=True)
        lat_ok, lat = _parse_finite_float(qp.get("lat"), -90.0, 90.0)
        lon_ok, lon = _parse_finite_float(qp.get("lon"), -180.0, 180.0)
        if limit is None or include_legacy is None or not lat_ok or not lon_ok or ((lat is None) != (lon is None)):
            return _err(400, "SEARCH_OFFLINE_FALLBACK", retryable=False, fallback_offline=False)

        try:
            result = await run_in_threadpool(
                client.search, raw_q, lat=lat, lon=lon, limit=limit, include_legacy_63=include_legacy
            )
            validated = SearchResponse.model_validate(result)
        except (SearchUnavailableError, ValidationError) as exc:
            code = exc.error_code if isinstance(exc, SearchUnavailableError) else "NET_SERVER_ERROR"
            retry = exc.retry_after_s if isinstance(exc, SearchUnavailableError) else 5
            return _err(503, code, retryable=True, fallback_offline=True, retry_after_s=retry)
        return JSONResponse(status_code=200, content=validated.model_dump(exclude_none=True))

    return [Route("/v1/search", search_places, methods=["GET"])]


def create_app(
    meili_client: MeiliSearchClient | None = None,
    rate_limit_max: int | None = None,
    rate_limit_window_s: int | None = None,
    rate_limit_max_buckets: int = 10_000,
) -> Starlette:
    """Build standalone ASGI search app with injectable MeiliSearchClient & CGNAT-safe limiter."""
    owns_client = meili_client is None
    client = meili_client or MeiliSearchClient()
    max_req = rate_limit_max if rate_limit_max is not None else int(os.getenv("NAVI_SEARCH_RATE_LIMIT_MAX", "120"))
    win_s = rate_limit_window_s if rate_limit_window_s is not None else int(os.getenv("NAVI_SEARCH_RATE_LIMIT_WINDOW_S", "60"))
    limiter = DeviceTokenRateLimiter(max_requests=max_req, window_s=win_s, max_buckets=rate_limit_max_buckets)

    @asynccontextmanager
    async def _lifespan(_app: Starlette):
        try:
            yield
        finally:
            if owns_client:
                client.close()

    routes = [Route("/healthz", lambda _r: JSONResponse({"status": "ok"}), methods=["GET"])] + create_search_routes(client, limiter)
    app_inst = Starlette(routes=routes, lifespan=_lifespan)
    app_inst.state.rate_limiter = limiter
    return app_inst


app = create_app()
