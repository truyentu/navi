"""Ed25519 + SHA-256 signing, bounded JSON parsing, ApiError helper & SQLite store."""

from __future__ import annotations

import base64
import binascii
import hashlib
import json
import os
import sqlite3
import threading
from pathlib import Path
from typing import Any

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
from starlette.requests import Request
from starlette.responses import JSONResponse

SCHEMA_PATH = Path(__file__).resolve().parents[1] / "db" / "schema.sql"
MAX_API_BODY_BYTES = 65_536


def _reject_non_finite(token: str) -> None:
    raise ValueError(f"Non-finite JSON constant rejected: {token}")


def sha256_hex(data: bytes) -> str: return hashlib.sha256(data).hexdigest()


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def _b64u_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode("ascii").rstrip("=")


def _b64u_decode(text: str) -> bytes:
    if not text or not text.isascii():
        raise ValueError("Invalid base64url input")
    padded = text + "=" * (-len(text) % 4)
    return base64.b64decode(padded.encode("ascii"), altchars=b"-_", validate=True)


class Ed25519Signer:
    """Real Ed25519 signer for offline pack manifests, speedcam deltas, and device overrides."""

    def __init__(self, private_key: Ed25519PrivateKey) -> None:
        self._key = private_key
        self.public_key_bytes = private_key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        self.public_key_b64 = _b64u_encode(self.public_key_bytes)

    @classmethod
    def generate(cls) -> Ed25519Signer: return cls(Ed25519PrivateKey.generate())

    @classmethod
    def from_env(cls) -> Ed25519Signer:
        raw_b64 = (os.getenv("NAVI_ED25519_PRIVATE_KEY_B64") or "").strip()
        if raw_b64:
            seed = _b64u_decode(raw_b64)
            if len(seed) != 32:
                raise ValueError("NAVI_ED25519_PRIVATE_KEY_B64 must decode to 32 raw bytes")
            return cls(Ed25519PrivateKey.from_private_bytes(seed))
        return cls.generate()

    def sign_bytes(self, message: bytes) -> str: return _b64u_encode(self._key.sign(message))

    def sign_payload(self, version: str, url_or_json: str) -> dict[str, str]:
        digest = sha256_hex(url_or_json.encode("utf-8"))
        return {"version": version, "sha256": digest, "ed25519_sig": self.sign_bytes(f"{version}:{digest}".encode("utf-8")), "url_or_json": url_or_json}

    def sign_manifest(self, release_id: str, packs: list[dict[str, Any]]) -> dict[str, Any]:
        sig = self.sign_bytes(canonical_json_bytes({"release_id": release_id, "packs": packs}))
        return {"release_id": release_id, "ed25519_sig": sig, "packs": packs}


def verify_ed25519(message: bytes, sig_b64: str, public_key_bytes: bytes) -> bool:
    try:
        raw_sig = _b64u_decode(sig_b64)
        if len(raw_sig) != 64:
            return False
        Ed25519PublicKey.from_public_bytes(public_key_bytes).verify(raw_sig, message)
        return True
    except (ValueError, binascii.Error, InvalidSignature):
        return False


def verify_signed_payload(payload: dict[str, Any], public_key_bytes: bytes) -> bool:
    try:
        ver, digest, sig, body = str(payload["version"]), str(payload["sha256"]), str(payload["ed25519_sig"]), str(payload["url_or_json"])
    except KeyError:
        return False
    return digest == sha256_hex(body.encode("utf-8")) and verify_ed25519(f"{ver}:{digest}".encode("utf-8"), sig, public_key_bytes)


def verify_manifest_sig(manifest: dict[str, Any], public_key_bytes: bytes) -> bool:
    if not isinstance(manifest.get("packs"), list) or "release_id" not in manifest or "ed25519_sig" not in manifest:
        return False
    msg = canonical_json_bytes({"release_id": manifest["release_id"], "packs": manifest["packs"]})
    return verify_ed25519(msg, str(manifest["ed25519_sig"]), public_key_bytes)


def api_error(status: int, code: str, *, retryable: bool, fallback_offline: bool, upstream_code: int | None = None, retry_after_s: int | None = None) -> JSONResponse:
    body: dict[str, Any] = {"error_code": code, "retryable": retryable, "fallback_offline": fallback_offline}
    if upstream_code is not None:
        body["upstream_code"] = upstream_code
    if retry_after_s is not None:
        body["retry_after_s"] = retry_after_s
    return JSONResponse(status_code=status, content=body, headers={"Retry-After": str(retry_after_s)} if retry_after_s is not None else None)


async def read_bounded_json(request: Request, max_bytes: int = MAX_API_BODY_BYTES) -> dict[str, Any] | None:
    raw_cl = request.headers.get("Content-Length")
    if raw_cl is not None:
        try:
            if not (0 <= int(raw_cl.strip()) <= max_bytes):
                return None
        except ValueError:
            return None
    buf = bytearray()
    async for chunk in request.stream():
        if len(buf) + len(chunk) > max_bytes:
            return None
        buf.extend(chunk)
    try:
        parsed = json.loads(buf.decode("utf-8"), parse_constant=_reject_non_finite)
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError, RecursionError):
        return None
    return parsed if isinstance(parsed, dict) else None


class BackendStore:
    """Thread-safe SQLite store initialized from backend/db/schema.sql."""

    def __init__(self, db_path: str = ":memory:") -> None:
        self.db_path = db_path
        if db_path != ":memory:":
            Path(db_path).parent.mkdir(parents=True, exist_ok=True)
        self.lock = threading.Lock()
        self.conn = sqlite3.connect(db_path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA foreign_keys = ON")
        self.conn.executescript(SCHEMA_PATH.read_text(encoding="utf-8"))
        self.conn.commit()

    def close(self) -> None:
        with self.lock:
            self.conn.close()
