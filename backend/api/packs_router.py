"""Signed 34-province R2 offline pack manifest (/v1/packs/manifest)."""

from __future__ import annotations

import os
from typing import Any

from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.auth_router import iso_utc, utc_now
from backend.api.rate_limit import DeviceTokenRateLimiter, extract_device_token
from backend.api.signing import BackendStore, Ed25519Signer, api_error, sha256_hex

DEFAULT_RELEASE_ID, DEFAULT_R2_BASE = "2026-w51", "https://r2.navi.vn/packs"

# Official 34 Vietnam Provinces (Resolution 202/2025/QH15): (province_code, slug, L2+FTS5 size_bytes)
PROVINCE_34_PACKS: tuple[tuple[str, str, int], ...] = (
    ("VN-AG", "an-giang", 9_258_926), ("VN-BN", "bac-ninh", 47_406_121), ("VN-CM", "ca-mau", 9_741_271),
    ("VN-CT", "can-tho", 24_840_765), ("VN-CB", "cao-bang", 4_938_793), ("VN-DN", "da-nang", 15_382_610),
    ("VN-DL", "dak-lak", 20_363_346), ("VN-DB", "dien-bien", 8_273_265), ("VN-NAI", "dong-nai", 46_399_488),
    ("VN-DT", "dong-thap", 18_507_366), ("VN-GL", "gia-lai", 25_060_966), ("VN-HN", "ha-noi", 57_357_107),
    ("VN-HT", "ha-tinh", 17_773_363), ("VN-HP", "hai-phong", 40_747_663), ("VN-SG", "ho-chi-minh", 54_798_582),
    ("VN-HUE", "hue", 10_255_073), ("VN-HY", "hung-yen", 50_268_733), ("VN-KH", "khanh-hoa", 8_472_494),
    ("VN-LCU", "lai-chau", 7_151_288), ("VN-LD", "lam-dong", 38_818_284), ("VN-LS", "lang-son", 23_236_444),
    ("VN-LC", "lao-cai", 31_771_853), ("VN-NA", "nghe-an", 23_152_558), ("VN-NB", "ninh-binh", 26_916_946),
    ("VN-PT", "phu-tho", 66_175_631), ("VN-QNG", "quang-ngai", 24_253_563), ("VN-QN", "quang-ninh", 31_195_136),
    ("VN-QT", "quang-tri", 11_586_765), ("VN-SL", "son-la", 33_952_891), ("VN-TN", "tay-ninh", 42_739_958),
    ("VN-TNG", "thai-nguyen", 39_499_858), ("VN-TH", "thanh-hoa", 25_690_112), ("VN-TQ", "tuyen-quang", 28_730_982),
    ("VN-VL", "vinh-long", 19_566_428),
)


def _load_signed_manifest_sync(store: BackendStore, signer: Ed25519Signer, release_id: str, r2_base: str) -> dict[str, Any]:
    with store.lock, store.conn:
        if int(store.conn.execute("SELECT COUNT(*) FROM offline_packs").fetchone()[0]) == 0:
            now_iso = iso_utc(utc_now())
            rows = [
                (f"{slug}-{release_id}", release_id, code, sz, sha256_hex(f"{release_id}:{code}:{sz}".encode("utf-8")), f"{r2_base}/{release_id}/{slug}.tar.zst", now_iso)
                for code, slug, sz in PROVINCE_34_PACKS
            ]
            store.conn.executemany("INSERT INTO offline_packs VALUES (?, ?, ?, ?, ?, ?, ?)", rows)
        db_rows = store.conn.execute("SELECT pack_id, release_id, province_code, size_bytes, sha256, r2_url FROM offline_packs ORDER BY province_code ASC").fetchall()
    eff_rel = str(db_rows[0]["release_id"]) if db_rows else release_id
    packs = [
        {"pack_id": str(r["pack_id"]), "province_code": str(r["province_code"]), "size_bytes": int(r["size_bytes"]), "sha256": str(r["sha256"]), "r2_url": str(r["r2_url"])}
        for r in db_rows
    ]
    return signer.sign_manifest(eff_rel, packs)


def create_packs_routes(store: BackendStore, signer: Ed25519Signer, limiter: DeviceTokenRateLimiter) -> list[Route]:
    """Create Starlette route for GET /v1/packs/manifest (34 provinces on Cloudflare R2)."""
    release_id = (os.getenv("NAVI_PACKS_RELEASE_ID") or "").strip() or DEFAULT_RELEASE_ID
    r2_base = (os.getenv("NAVI_R2_PUBLIC_BASE") or "").strip().rstrip("/") or DEFAULT_R2_BASE

    async def get_manifest(request: Request) -> JSONResponse:
        token = extract_device_token(request.headers)
        if token is None:
            return api_error(401, "AUTH_SESSION_EXPIRED", retryable=True, fallback_offline=False)
        allowed, retry_after = limiter.allow(token)
        if not allowed:
            return api_error(429, "NET_RATE_LIMITED", retryable=True, fallback_offline=True, retry_after_s=retry_after)
        return JSONResponse(status_code=200, content=await run_in_threadpool(_load_signed_manifest_sync, store, signer, release_id, r2_base))

    return [Route("/v1/packs/manifest", get_manifest, methods=["GET"])]
