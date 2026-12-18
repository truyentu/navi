"""Non-IAP 7-day Trial & Silent Refresh Token Rotation (/v1/auth/trial, /v1/auth/refresh)."""

from __future__ import annotations

import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Literal, Mapping

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.rate_limit import DeviceTokenRateLimiter, extract_device_token
from backend.api.signing import BackendStore, api_error, read_bounded_json, sha256_hex

TRIAL_DAYS, ACCESS_TTL_MIN, REFRESH_TTL_DAYS, MAX_TOKEN_LEN = 7, 60, 30, 512


def utc_now() -> datetime: return datetime.now(timezone.utc).replace(microsecond=0)
def iso_utc(dt: datetime) -> str: return dt.astimezone(timezone.utc).replace(microsecond=0).strftime("%Y-%m-%dT%H:%M:%SZ")
def parse_iso_utc(raw: str) -> datetime: return datetime.fromisoformat(raw.replace("Z", "+00:00")).astimezone(timezone.utc)
def _clean_ident(val: str) -> bool: return val == val.strip() and not any(ord(c) < 32 or ord(c) == 127 for c in val)


class TrialRequest(BaseModel):
    model_config = ConfigDict(strict=True)
    device_id: str = Field(..., min_length=8, max_length=128)
    account_id: str | None = Field(default=None, min_length=1, max_length=128)
    platform: Literal["ios", "android_gms", "android_direct", "android_appgallery"]


class RefreshRequest(BaseModel):
    model_config = ConfigDict(strict=True)
    refresh_token: str = Field(..., min_length=1)


def verify_bearer_session(store: BackendStore, headers: Mapping[str, str]) -> dict[str, Any] | None:
    """Validate Authorization: Bearer <token> against non-revoked, unexpired auth_sessions."""
    auth = headers.get("Authorization") or headers.get("authorization")
    if auth is None:
        auth = next((v for k, v in headers.items() if k.lower() == "authorization"), "")
    parts = auth.strip().split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    token = parts[1].strip()
    if not token or len(token) > MAX_TOKEN_LEN:
        return None
    tok_hash, now_dt = sha256_hex(token.encode("utf-8")), utc_now()
    with store.lock:
        row = store.conn.execute(
            "SELECT session_id, device_id, account_id, access_expires_at, revoked_at FROM auth_sessions WHERE access_token_hash = ?",
            (tok_hash,),
        ).fetchone()
    if row is None or row["revoked_at"] is not None or parse_iso_utc(str(row["access_expires_at"])) <= now_dt:
        return None
    return {"session_id": row["session_id"], "device_id": row["device_id"], "account_id": row["account_id"]}


def _issue_session_locked(store: BackendStore, device_id: str, account_id: str | None, now: datetime) -> tuple[str, str]:
    acc, ref = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
    store.conn.execute(
        "INSERT INTO auth_sessions VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?)",
        (
            f"sess-{uuid.uuid4().hex}", device_id, account_id,
            sha256_hex(acc.encode("utf-8")), sha256_hex(ref.encode("utf-8")),
            iso_utc(now + timedelta(minutes=ACCESS_TTL_MIN)), iso_utc(now + timedelta(days=REFRESH_TTL_DAYS)), iso_utc(now),
        ),
    )
    return acc, ref


def _start_trial_sync(store: BackendStore, req: TrialRequest) -> dict[str, Any] | None:
    now = utc_now()
    now_iso = iso_utc(now)
    with store.lock, store.conn:
        existing = store.conn.execute("SELECT trial_expires_at, account_id FROM device_trials WHERE device_id = ?", (req.device_id,)).fetchone()
        if existing is not None and existing["account_id"] and req.account_id and req.account_id != existing["account_id"]:
            return None  # Reject rebinding device_id to a different account_id
        eff_account = req.account_id if (existing is None or not existing["account_id"]) else str(existing["account_id"])
        if eff_account:
            other_dev = store.conn.execute(
                "SELECT device_id FROM device_trials WHERE account_id = ? AND device_id != ? LIMIT 1", (eff_account, req.device_id)
            ).fetchone()
            if other_dev is not None:
                return None  # Fail-closed: prevent unauthenticated account takeover & infinite trial reset
            if existing is None or not existing["account_id"]:
                pre_ent = store.conn.execute("SELECT 1 FROM entitlements WHERE subject_key = ?", (f"acc:{eff_account}",)).fetchone()
                if pre_ent is not None:
                    return None  # Fail-closed: cannot claim existing account entitlement without IdP auth
        if existing is None:
            expires_iso = iso_utc(now + timedelta(days=TRIAL_DAYS))
            store.conn.execute("INSERT INTO device_trials VALUES (?, ?, ?, ?, ?, ?)", (req.device_id, eff_account, req.platform, now_iso, expires_iso, now_iso))
        else:
            expires_iso = str(existing["trial_expires_at"])
            if eff_account and not existing["account_id"]:
                store.conn.execute("UPDATE device_trials SET account_id = ? WHERE device_id = ?", (eff_account, req.device_id))
        subj = f"acc:{eff_account}" if eff_account else f"dev:{req.device_id}"
        store.conn.execute("INSERT OR IGNORE INTO entitlements VALUES (?, ?, ?, 'trial', ?, ?)", (subj, eff_account, req.device_id, expires_iso, now_iso))
        acc, ref = _issue_session_locked(store, req.device_id, eff_account, now)
    return {"access_token": acc, "refresh_token": ref, "trial_expires_at": expires_iso}


def _refresh_sync(store: BackendStore, refresh_token: str) -> dict[str, Any] | None:
    now = utc_now()
    now_iso, ref_hash = iso_utc(now), sha256_hex(refresh_token.encode("utf-8"))
    with store.lock, store.conn:
        row = store.conn.execute(
            "SELECT session_id, device_id, account_id, refresh_expires_at, revoked_at FROM auth_sessions WHERE refresh_token_hash = ?",
            (ref_hash,),
        ).fetchone()
        if row is None:
            return None
        if row["revoked_at"] is not None:
            store.conn.execute("UPDATE auth_sessions SET revoked_at = ? WHERE device_id = ? AND revoked_at IS NULL", (now_iso, row["device_id"]))
            return None
        if parse_iso_utc(str(row["refresh_expires_at"])) <= now:
            return None  # Expired token: reject without revoking newer unrelated sessions on retry
        cur = store.conn.execute("UPDATE auth_sessions SET revoked_at = ? WHERE session_id = ? AND revoked_at IS NULL", (now_iso, row["session_id"]))
        if cur.rowcount != 1:
            return None
        acc, new_ref = _issue_session_locked(store, row["device_id"], row["account_id"], now)
        trial = store.conn.execute("SELECT trial_expires_at FROM device_trials WHERE device_id = ?", (row["device_id"],)).fetchone()
    return {"access_token": acc, "refresh_token": new_ref, "trial_expires_at": trial["trial_expires_at"] if trial else None}


def create_auth_routes(store: BackendStore, limiter: DeviceTokenRateLimiter) -> list[Route]:
    """Create Starlette routes for POST /v1/auth/trial and POST /v1/auth/refresh."""

    async def start_trial(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        parsed = await read_bounded_json(request)
        if parsed is None or ("account_id" in parsed and parsed["account_id"] is None):
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            req_model = TrialRequest.model_validate(parsed)
        except ValidationError:
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        if not _clean_ident(req_model.device_id) or (req_model.account_id is not None and not _clean_ident(req_model.account_id)):
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        res = await run_in_threadpool(_start_trial_sync, store, req_model)
        if res is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        return JSONResponse(status_code=200, content=res)

    async def refresh_session(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        parsed = await read_bounded_json(request)
        if parsed is None:
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        try:
            req_model = RefreshRequest.model_validate(parsed)
        except ValidationError:
            return api_error(400, "NET_TLS_OR_HTTP_ERROR", retryable=False, fallback_offline=False)
        if len(req_model.refresh_token) > MAX_TOKEN_LEN:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        rotated = await run_in_threadpool(_refresh_sync, store, req_model.refresh_token)
        if rotated is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        return JSONResponse(status_code=200, content=rotated)

    return [Route("/v1/auth/trial", start_trial, methods=["POST"]), Route("/v1/auth/refresh", refresh_session, methods=["POST"])]
