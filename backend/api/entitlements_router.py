"""Cross-platform account entitlement sync compliant with Store 3.1.3(b) (/v1/entitlements)."""

from __future__ import annotations

from datetime import datetime
from typing import Any

from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.auth_router import parse_iso_utc, utc_now, verify_bearer_session
from backend.api.rate_limit import DeviceTokenRateLimiter, extract_device_token
from backend.api.signing import BackendStore, api_error

TIER_PRIORITY = {"pro": 2, "trial": 1, "free": 0}


def _resolve_entitlement_sync(store: BackendStore, session: dict[str, Any]) -> dict[str, Any]:
    now_dt = utc_now()
    keys = [f"dev:{session['device_id']}"]
    if session.get("account_id"):
        keys.append(f"acc:{session['account_id']}")
    placeholders = ",".join("?" for _ in keys)
    with store.lock:
        rows = store.conn.execute(
            f"SELECT tier, active_until FROM entitlements WHERE subject_key IN ({placeholders})",
            tuple(keys),
        ).fetchall()
    best_tier, best_until, best_dt = "free", None, None
    for row in rows:
        tier, until = str(row["tier"]), row["active_until"]
        if tier == "pro" and until is None:
            return {"tier": "pro", "active_until": None}
        if tier in {"pro", "trial"} and until:
            until_dt: datetime = parse_iso_utc(str(until))
            if until_dt > now_dt and (
                TIER_PRIORITY[tier] > TIER_PRIORITY[best_tier]
                or (tier == best_tier and (best_dt is None or until_dt > best_dt))
            ):
                best_tier, best_until, best_dt = tier, str(until), until_dt
    return {"tier": best_tier, "active_until": best_until}


def create_entitlements_routes(store: BackendStore, limiter: DeviceTokenRateLimiter) -> list[Route]:
    """Create Starlette route for GET /v1/entitlements (3.1.3(b) multiplatform sync)."""

    async def get_entitlements(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        session = await run_in_threadpool(verify_bearer_session, store, request.headers)
        if session is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        return JSONResponse(status_code=200, content=await run_in_threadpool(_resolve_entitlement_sync, store, session))

    return [Route("/v1/entitlements", get_entitlements, methods=["GET"])]
