"""Contract, Ed25519 signing, rotation, security & 9/9 OpenAPI v1 tests for M1-B3."""

from __future__ import annotations

import base64
import json
import re
import sqlite3
import sys
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import httpx
import pytest
import yaml
from starlette.testclient import TestClient

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from backend.api.app import create_gateway_app  # noqa: E402
from backend.api.signing import Ed25519Signer, sha256_hex, verify_ed25519, verify_manifest_sig, verify_signed_payload  # noqa: E402
from backend.routing.valhalla_client import ValhallaClient, encode_polyline6  # noqa: E402
from backend.search.meili_client import MeiliSearchClient  # noqa: E402

OPENAPI = yaml.safe_load((REPO_ROOT / "contracts/api/openapi-v1.yaml").read_text(encoding="utf-8"))
ERROR_CATALOG = {e["code"]: e for e in json.loads((REPO_ROOT / "contracts/errors/error_catalog.json").read_text(encoding="utf-8"))["errors"]}
HDR_DEV = {"X-Device-Token": "dev-m1b3-alpha-001", "X-Forwarded-For": "14.161.5.10"}
HDR_DEV2 = {"X-Device-Token": "dev-m1b3-beta-002", "X-Forwarded-For": "14.161.5.10"}
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


@contextmanager
def _client_ctx(tmp_path: Path, **kw: Any):
    signer = Ed25519Signer.generate()
    trip = {"summary": {"time": 120.0, "length": 1.5}, "legs": [{"shape": encode_polyline6([(10.77, 106.70), (10.78, 106.71)]), "maneuvers": [{"type": 1, "length": 1.5, "begin_shape_index": 0}]}]}
    vclient = ValhallaClient("http://valhalla-mock:8002", transport=httpx.MockTransport(lambda _r: httpx.Response(200, json={"trip": trip})))
    mclient = MeiliSearchClient("http://meili-mock:7700", transport=httpx.MockTransport(lambda _r: httpx.Response(200, json={"hits": [{"id": "n1", "name": "Chợ Bến Thành", "province_new": "Ho Chi Minh", "lat": 10.7726, "lon": 106.6993}]})))
    app = create_gateway_app(db_path=str(tmp_path / "navi2.sqlite"), signer=signer, valhalla_client=vclient, meili_client=mclient, **kw)
    with TestClient(app) as client:
        yield client, signer


def test_schema_sql_applies_cleanly_and_enforces_constraints(tmp_path: Path) -> None:
    schema = (REPO_ROOT / "backend/db/schema.sql").read_text(encoding="utf-8")
    assert len(schema.splitlines()) <= 200
    con = sqlite3.connect(str(tmp_path / "check.sqlite"))
    con.execute("PRAGMA foreign_keys = ON")
    con.executescript(schema)
    tables = {r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()}
    assert {"device_trials", "auth_sessions", "entitlements", "community_pins", "offline_packs", "device_overrides", "speedcam_deltas"} <= tables
    con.close()


def test_packs_manifest_34_unique_provinces_and_strict_ed25519(tmp_path: Path) -> None:
    with _client_ctx(tmp_path) as (client, signer):
        assert client.get("/v1/packs/manifest").status_code == 401
        resp = client.get("/v1/packs/manifest", headers=HDR_DEV)
        assert resp.status_code == 200
        body = resp.json()
        assert body["release_id"] and len(body["packs"]) == 34
        assert len({p["province_code"] for p in body["packs"]}) == 34 and len({p["pack_id"] for p in body["packs"]}) == 34
        for p in body["packs"]:
            assert p["province_code"].startswith("VN-") and p["size_bytes"] >= 1 and SHA256_RE.match(p["sha256"]) and p["r2_url"].startswith("https://")
        assert verify_manifest_sig(body, signer.public_key_bytes) is True
        assert verify_manifest_sig({**body, "release_id": "tampered"}, signer.public_key_bytes) is False
        # Signature malleability (appended invalid base64 chars) MUST fail
        assert verify_ed25519(b"msg", signer.sign_bytes(b"msg") + "!!!!", signer.public_key_bytes) is False


def test_trial_security_anti_takeover_rotation_expiry_and_entitlements(tmp_path: Path) -> None:
    with _client_ctx(tmp_path, rate_limit_max=100) as (client, _):
        # Non-IAP 7-day trial works on non-GMS android_direct without Play Integrity
        t1 = client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-android-0001", "account_id": "acc-42", "platform": "android_direct"})
        assert t1.status_code == 200
        d1 = t1.json()
        assert d1["access_token"] and d1["refresh_token"] and d1["trial_expires_at"].endswith("Z")
        # Plaintext tokens MUST NEVER be stored in auth_sessions
        store = client.app.state.store
        with store.lock:
            row = store.conn.execute("SELECT access_token_hash, refresh_token_hash FROM auth_sessions LIMIT 1").fetchone()
        assert SHA256_RE.match(row["access_token_hash"]) and d1["access_token"] not in dict(row).values() and d1["refresh_token"] not in dict(row).values()

        # Idempotent on same device+account; rejects rebind to different account or takeover from another device
        t2 = client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-android-0001", "account_id": "acc-42", "platform": "ios"})
        assert t2.status_code == 200 and t2.json()["trial_expires_at"] == d1["trial_expires_at"]
        assert client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-android-0001", "account_id": "acc-99", "platform": "ios"}).status_code == 401
        assert client.post("/v1/auth/trial", headers=HDR_DEV2, json={"device_id": "dev-attacker-002", "account_id": "acc-42", "platform": "android_direct"}).status_code == 401
        # Zero-credential takeover of pre-existing pro account MUST be blocked (401)
        with store.lock, store.conn:
            store.conn.execute("INSERT INTO entitlements VALUES ('acc:victim-pro', 'victim-pro', NULL, 'pro', '2099-01-01T00:00:00Z', '2026-12-18T00:00:00Z')")
        assert client.post("/v1/auth/trial", headers=HDR_DEV2, json={"device_id": "dev-attacker-003", "account_id": "victim-pro", "platform": "android_direct"}).status_code == 401

        # Reject whitespace/control chars & invalid TrialRequest boundaries
        for bad_t in (
            {"device_id": "dev-android-0001 ", "platform": "ios"}, {"device_id": "short", "platform": "ios"},
            {"device_id": "dev-ctrl-\x00-0001", "platform": "ios"}, {"device_id": "dev-valid-0001", "account_id": None, "platform": "ios"},
            {"device_id": "dev-valid-0001", "platform": "windows"},
        ):
            assert client.post("/v1/auth/trial", headers=HDR_DEV, json=bad_t).status_code == 400

        # Refresh rotation, concurrent race (only 1 winner), replay family revocation & oversized refresh_token
        assert client.post("/v1/auth/refresh", headers=HDR_DEV, json={"refresh_token": "x" * 600}).status_code == 401
        with ThreadPoolExecutor(max_workers=6) as pool:
            resps = list(pool.map(lambda _i: client.post("/v1/auth/refresh", headers=HDR_DEV, json={"refresh_token": d1["refresh_token"]}), range(6)))
        winners = [r for r in resps if r.status_code == 200]
        assert len(winners) == 1 and all(r.status_code == 401 for r in resps if r is not winners[0])
        # Replay triggered family revocation -> old access_token & rotated refresh_token are both rejected
        assert client.get("/v1/entitlements", headers={**HDR_DEV, "Authorization": f"Bearer {d1['access_token']}"}).status_code == 401
        assert client.post("/v1/auth/refresh", headers=HDR_DEV, json={"refresh_token": winners[0].json()["refresh_token"]}).status_code == 401

        # Expired access/refresh token, expired trial -> free (active_until: null), pro wins over active trial, lifetime pro
        t3 = client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-ent-000001", "account_id": "acc-ent", "platform": "android_appgallery"}).json()
        with store.lock, store.conn:
            store.conn.execute("INSERT OR REPLACE INTO entitlements VALUES ('dev:dev-ent-000001', NULL, 'dev-ent-000001', 'trial', '2099-01-01T00:00:00Z', '2026-12-18T00:00:00Z')")
            store.conn.execute("UPDATE entitlements SET tier = 'pro', active_until = '2098-06-01T00:00:00Z' WHERE subject_key = 'acc:acc-ent'")
        pro = client.get("/v1/entitlements", headers={**HDR_DEV, "Authorization": f"Bearer {t3['access_token']}"})
        assert pro.status_code == 200 and pro.json() == {"tier": "pro", "active_until": "2098-06-01T00:00:00Z"}
        with store.lock, store.conn:
            store.conn.execute("UPDATE entitlements SET active_until = NULL WHERE subject_key = 'acc:acc-ent'")
        assert client.get("/v1/entitlements", headers={**HDR_DEV, "Authorization": f"Bearer {t3['access_token']}"}).json() == {"tier": "pro", "active_until": None}
        with store.lock, store.conn:
            store.conn.execute("DELETE FROM entitlements WHERE subject_key = 'dev:dev-ent-000001'")
            store.conn.execute("UPDATE entitlements SET tier = 'trial', active_until = '2020-01-01T00:00:00Z' WHERE subject_key = 'acc:acc-ent'")
        assert client.get("/v1/entitlements", headers={**HDR_DEV, "Authorization": f"Bearer {t3['access_token']}"}).json() == {"tier": "free", "active_until": None}
        with store.lock, store.conn:
            store.conn.execute("UPDATE auth_sessions SET access_expires_at = '2020-01-01T00:00:00Z', refresh_expires_at = '2020-01-01T00:00:00Z' WHERE device_id = 'dev-ent-000001'")
        assert client.get("/v1/entitlements", headers={**HDR_DEV, "Authorization": f"Bearer {t3['access_token']}"}).status_code == 401
        assert client.post("/v1/auth/refresh", headers=HDR_DEV, json={"refresh_token": t3["refresh_token"]}).status_code == 401


def test_pins_speedcams_no_poisoning_and_device_overrides(tmp_path: Path) -> None:
    with _client_ctx(tmp_path, rate_limit_max=100) as (client, signer):
        tok = client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-ios-000001", "platform": "ios"}).json()["access_token"]
        auth_hdr = {**HDR_DEV, "Authorization": f"Bearer {tok}"}
        assert client.post("/v1/pins", headers=HDR_DEV, json={"lat": 10.77, "lon": 106.70, "cam_type": 1}).status_code == 401
        pin = client.post("/v1/pins", headers=auth_hdr, json={"lat": 10.7726, "lon": 106.6993, "cam_type": 2, "zone_flag_bit": 1, "speed_limit_kph": 50, "heading_deg": 90})
        assert pin.status_code == 201 and pin.json()["status"] == "queued" and pin.json()["pin_id"]
        # Bad pins: range, explicit null, bool, NaN, >64KB body, deeply nested JSON (RecursionError -> 400, NOT 500)
        deep_json = (b'{"a":' * 1500) + b"0" + (b"}" * 1500)
        for raw in (
            json.dumps({"lat": 10.7, "lon": 106.7, "cam_type": 5}).encode(),
            json.dumps({"lat": 10.7, "lon": 106.7, "cam_type": 1, "heading_deg": None}).encode(),
            json.dumps({"lat": True, "lon": 106.7, "cam_type": 1}).encode(),
            b'{"lat":NaN,"lon":106.7,"cam_type":1}', b" " * 70_000, deep_json,
        ):
            r_bad = client.post("/v1/pins", headers=auth_hdr, content=raw)
            assert r_bad.status_code == 400 and r_bad.json()["error_code"] in ERROR_CATALOG

        # SpeedCam delta: since_ver MUST NOT poison DB seed; oversized >=500KB -> 503
        d1 = client.get("/v1/speedcams/delta", headers=HDR_DEV, params={"since_ver": "caller-1-ver"})
        d2 = client.get("/v1/speedcams/delta", headers=HDR_DEV, params={"since_ver": "caller-2-ver"})
        assert d1.status_code == 200 and d2.status_code == 200 and "caller-1-ver" not in d2.json()["url_or_json"]
        assert d1.json()["sha256"] == sha256_hex(d1.json()["url_or_json"].encode("utf-8"))
        assert verify_signed_payload(d1.json(), signer.public_key_bytes) is True
        assert client.get("/v1/speedcams/delta", headers=HDR_DEV, params={"since_ver": "bad\x00ver"}).status_code == 400
        store = client.app.state.store
        with store.lock, store.conn:
            big = "x" * 500_001
            store.conn.execute("INSERT INTO speedcam_deltas VALUES ('2099.1', ?, ?, '2099-01-01T00:00:00Z')", (big, sha256_hex(big.encode())))
        assert client.get("/v1/speedcams/delta", headers=HDR_DEV).status_code == 503

        # Device overrides: missing/ctrl/long params -> 400; default & DB-backed override verified by Ed25519
        for bad_ov in ({"model_id": "xiaomi.band9"}, {"fw_ver": "1.0"}, {"model_id": "a\x7fb", "fw_ver": "1.0"}, {"model_id": "m" * 65, "fw_ver": "1.0"}):
            assert client.get("/v1/config/device-overrides", headers=HDR_DEV, params=bad_ov).status_code == 400
        with store.lock, store.conn:
            store.conn.execute("INSERT INTO device_overrides VALUES ('xiaomi.band9', '2.1.0', '2026.52.1', '{\"force_unlock_ms\":800}', '2026-12-18T00:00:00Z')")
        ov_db = client.get("/v1/config/device-overrides", headers=HDR_DEV, params={"model_id": "xiaomi.band9", "fw_ver": "2.1.0"})
        assert ov_db.status_code == 200 and verify_signed_payload(ov_db.json(), signer.public_key_bytes) is True
        assert json.loads(ov_db.json()["url_or_json"])["force_unlock_ms"] == 800
        ov_def = client.get("/v1/config/device-overrides", headers=HDR_DEV, params={"model_id": "xiaomi.band9pro", "fw_ver": "1.2.3"})
        assert ov_def.status_code == 200 and verify_signed_payload(ov_def.json(), signer.public_key_bytes) is True


def test_gateway_9_endpoints_cgnat_rate_limit_from_env_and_store_hygiene(tmp_path: Path, monkeypatch) -> None:
    expected_paths = set(OPENAPI["paths"].keys())
    assert len(expected_paths) == 9
    with _client_ctx(tmp_path, rate_limit_max=2) as (client, _):
        assert expected_paths <= {r.path for r in client.app.routes}
        assert client.post("/v1/route", headers=HDR_DEV, json={"origin": {"lat": 10.77, "lon": 106.70}, "destination": {"lat": 10.78, "lon": 106.71}, "mode": "motorcycle"}).status_code == 200
        assert client.get("/v1/search", headers=HDR_DEV, params={"q": "Ben Thanh"}).status_code == 200
        lim = client.post("/v1/auth/trial", headers=HDR_DEV, json={"device_id": "dev-rate-0001", "platform": "ios"})
        assert lim.status_code == 429 and lim.json()["error_code"] == "NET_RATE_LIMITED" and "Retry-After" in lim.headers
        assert client.post("/v1/auth/trial", headers=HDR_DEV2, json={"device_id": "dev-rate-0002", "platform": "android_appgallery"}).status_code == 200

    seed_b64 = base64.urlsafe_b64encode(b"\x11" * 32).decode("ascii").rstrip("=")
    monkeypatch.setenv("NAVI_ED25519_PRIVATE_KEY_B64", seed_b64)
    assert Ed25519Signer.from_env().public_key_bytes == Ed25519Signer.from_env().public_key_bytes
    monkeypatch.setenv("NAVI_ED25519_PRIVATE_KEY_B64", "AAAA")
    with pytest.raises(ValueError):
        Ed25519Signer.from_env()
    for path in (REPO_ROOT / "backend/api").glob("*.py"):
        low = path.read_text(encoding="utf-8").lower()
        assert not any(bad in low for bad in ("vietqr", "chuyển khoản", "play_integrity", "safetynet"))
