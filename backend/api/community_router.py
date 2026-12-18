"""Community pins, signed SpeedCam delta & Ed25519 DeviceProfile overrides."""

from __future__ import annotations

import json
import uuid
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.auth_router import iso_utc, utc_now, verify_bearer_session
from backend.api.rate_limit import DeviceTokenRateLimiter, extract_device_token
from backend.api.signing import BackendStore, Ed25519Signer, api_error, read_bounded_json, sha256_hex

DEFAULT_DELTA_VER, DEFAULT_OVERRIDE_VER = "2026.51.1", "2026.51.1"
MAX_PARAM_LEN, MAX_DELTA_BYTES = 64, 500_000


def _has_ctrl(text: str) -> bool:
    return any(ord(c) < 32 or ord(c) == 127 for c in text)


class PinRequest(BaseModel):
    model_config = ConfigDict(strict=True)
    lat: float = Field(..., ge=-90.0, le=90.0)
    lon: float = Field(..., ge=-180.0, le=180.0)
    cam_type: int = Field(..., ge=1, le=4)
    zone_flag_bit: int | None = Field(default=None, ge=0, le=5)
    speed_limit_kph: int | None = Field(default=None, ge=10, le=120)
    heading_deg: int | None = Field(default=None, ge=0, le=359)


def _insert_pin_sync(store: BackendStore, session: dict[str, Any], req: PinRequest) -> dict[str, str]:
    pin_id, now_iso = f"pin-{uuid.uuid4().hex[:12]}", iso_utc(utc_now())
    with store.lock, store.conn:
        store.conn.execute(
            "INSERT INTO community_pins VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'queued', ?)",
            (pin_id, session["device_id"], session.get("account_id"), float(req.lat), float(req.lon), int(req.cam_type), req.zone_flag_bit, req.speed_limit_kph, req.heading_deg, now_iso),
        )
    return {"status": "queued", "pin_id": pin_id}


def _get_speedcam_delta_sync(store: BackendStore, signer: Ed25519Signer) -> dict[str, str]:
    with store.lock, store.conn:
        row = store.conn.execute("SELECT version, payload_json FROM speedcam_deltas ORDER BY created_at DESC, rowid DESC LIMIT 1").fetchone()
        if row is None:
            body = json.dumps({"regulation": "ND-168-2024", "upserts": [], "deletes": []}, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
            store.conn.execute("INSERT INTO speedcam_deltas VALUES (?, ?, ?, ?)", (DEFAULT_DELTA_VER, body, sha256_hex(body.encode("utf-8")), iso_utc(utc_now())))
            ver = DEFAULT_DELTA_VER
        else:
            ver, body = str(row["version"]), str(row["payload_json"])
    if len(body.encode("utf-8")) >= MAX_DELTA_BYTES:
        raise ValueError("Speedcam delta exceeds 500KB budget")
    return signer.sign_payload(ver, body)


def _get_override_sync(store: BackendStore, signer: Ed25519Signer, model_id: str, fw_ver: str) -> dict[str, str]:
    with store.lock:
        row = store.conn.execute("SELECT version, override_json FROM device_overrides WHERE model_id = ? AND fw_ver = ?", (model_id, fw_ver)).fetchone()
    if row is not None:
        return signer.sign_payload(str(row["version"]), str(row["override_json"]))
    default_json = json.dumps({"model_id": model_id, "fw_ver": fw_ver, "overrides": {}}, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return signer.sign_payload(DEFAULT_OVERRIDE_VER, default_json)


def create_community_routes(store: BackendStore, signer: Ed25519Signer, limiter: DeviceTokenRateLimiter) -> list[Route]:
    """Create routes for /v1/pins, /v1/speedcams/delta, and /v1/config/device-overrides."""

    async def submit_pin(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        session = await run_in_threadpool(verify_bearer_session, store, request.headers)
        if session is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        parsed = await read_bounded_json(request)
        if parsed is None or any(k in parsed and parsed[k] is None for k in ("zone_flag_bit", "speed_limit_kph", "heading_deg")):
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            req_model = PinRequest.model_validate(parsed)
        except ValidationError:
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        return JSONResponse(status_code=201, content=await run_in_threadpool(_insert_pin_sync, store, session, req_model))

    async def get_speedcam_delta(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        since_ver = (request.query_params.get("since_ver") or "").strip()
        if len(since_ver) > MAX_PARAM_LEN or _has_ctrl(since_ver):
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            return JSONResponse(status_code=200, content=await run_in_threadpool(_get_speedcam_delta_sync, store, signer))
        except ValueError:
            return api_error(503, "NET_SERVER_ERROR", retryable=True, fallback_offline=True, retry_after_s=5)

    async def get_device_overrides(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        mid, fw = (request.query_params.get("model_id") or "").strip(), (request.query_params.get("fw_ver") or "").strip()
        if not mid or not fw or len(mid) > MAX_PARAM_LEN or len(fw) > MAX_PARAM_LEN or _has_ctrl(mid + fw):
            return api_error(400, "INVALID_DEVICE_PROFILE", retryable=False, fallback_offline=False)
        return JSONResponse(status_code=200, content=await run_in_threadpool(_get_override_sync, store, signer, mid, fw))

    return [
        Route("/v1/pins", submit_pin, methods=["POST"]),
        Route("/v1/speedcams/delta", get_speedcam_delta, methods=["GET"]),
        Route("/v1/config/device-overrides", get_device_overrides, methods=["GET"]),
    ]
