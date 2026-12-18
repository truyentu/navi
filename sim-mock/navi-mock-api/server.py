"""Deterministic OpenAPI v1 mock HTTP server for AG-3/AG-4 mobile testing (M0-U4)."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
import unicodedata
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qs, urlsplit

MAX_BODY_BYTES = 1_048_576
VALID_MODES = {"motorcycle", "car", "walk"}
VALID_PLATFORMS = {"ios", "android_gms", "android_direct", "android_appgallery"}

MOCK_PLACES = [
    {"id": "vn-hcm-01", "name": "189/11 Hoàng Cầm, Thủ Đức", "province_34": "TP. Hồ Chí Minh", "legacy_province_63": "TP. Hồ Chí Minh", "lat": 10.8712, "lon": 106.7689},
    {"id": "vn-hcm-02", "name": "94 Nguyễn Văn Kỉnh, Thạnh Mỹ Lợi", "province_34": "TP. Hồ Chí Minh", "legacy_province_63": "TP. Hồ Chí Minh", "lat": 10.7736, "lon": 106.7568},
    {"id": "vn-hp-03", "name": "Cầu Tự Phú → Ngô Quyền, Hải Dương", "province_34": "TP. Hải Phòng", "legacy_province_63": "Hải Dương", "lat": 20.9470, "lon": 106.2540},
    {"id": "vn-lc-04", "name": "011 Soi Tiền, QL.4D Lào Cai", "province_34": "Lào Cai", "legacy_province_63": "Lào Cai", "lat": 22.4856, "lon": 103.9707},
    {"id": "vn-kh-05", "name": "Trần Phú, Nha Trang, Khánh Hòa", "province_34": "Khánh Hòa", "legacy_province_63": "Khánh Hòa", "lat": 12.2388, "lon": 109.1967},
]

MOCK_PACKS = [
    {"pack_id": "vn-sg-2026w51", "province_code": "VN-SG", "size_bytes": 28450000, "sha256": hashlib.sha256(b"vn-sg").hexdigest(), "r2_url": "https://r2.navi.vn/packs/vn-sg.tar.zst"},
    {"pack_id": "vn-hn-2026w51", "province_code": "VN-HN", "size_bytes": 25900000, "sha256": hashlib.sha256(b"vn-hn").hexdigest(), "r2_url": "https://r2.navi.vn/packs/vn-hn.tar.zst"},
    {"pack_id": "vn-kh-2026w51", "province_code": "VN-KH", "size_bytes": 27100000, "sha256": hashlib.sha256(b"vn-kh").hexdigest(), "r2_url": "https://r2.navi.vn/packs/vn-kh.tar.zst"},
]


def _fold_vn(text: str) -> str:
    s = unicodedata.normalize("NFD", text.replace("đ", "d").replace("Đ", "D"))
    return "".join(ch for ch in s if unicodedata.category(ch) != "Mn").lower().strip()


def _safe_int(val: Any) -> int | None:
    if isinstance(val, bool) or val is None:
        return None
    if isinstance(val, int):
        return val
    try:
        return int(val.strip()) if isinstance(val, str) else None
    except ValueError:
        return None


def _is_geopoint(pt: Any) -> bool:
    return (
        isinstance(pt, dict)
        and isinstance(pt.get("lat"), (int, float)) and not isinstance(pt.get("lat"), bool)
        and isinstance(pt.get("lon"), (int, float)) and not isinstance(pt.get("lon"), bool)
        and -90.0 <= float(pt["lat"]) <= 90.0 and -180.0 <= float(pt["lon"]) <= 180.0
    )


def _api_error(code: str, retryable: bool, fallback_offline: bool, upstream_code: int | None = None, retry_after_s: int | None = None) -> dict[str, Any]:
    err: dict[str, Any] = {"error_code": code, "retryable": retryable, "fallback_offline": fallback_offline}
    if upstream_code is not None:
        err["upstream_code"] = upstream_code
    if retry_after_s is not None:
        err["retry_after_s"] = retry_after_s
    return err


def _has_bearer(headers: dict[str, str]) -> bool:
    auth = headers.get("authorization", "")
    return auth.startswith("Bearer ") and len(auth.strip()) > 7 and "expired" not in auth


def _handle_route(payload: dict[str, Any], scenario: str) -> tuple[int, dict[str, Any]]:
    if scenario == "442": return 400, _api_error("ROUTE_NO_PATH", False, False, upstream_code=442)
    if scenario == "429": return 429, _api_error("NET_RATE_LIMITED", True, True, retry_after_s=3)
    if scenario == "503": return 503, _api_error("NET_SERVER_ERROR", True, True, retry_after_s=5)
    mode = payload.get("mode")
    if mode not in VALID_MODES or not _is_geopoint(payload.get("origin")) or not _is_geopoint(payload.get("destination")):
        return 400, _api_error("ROUTE_NO_PATH", False, False, upstream_code=442)
    tier = _safe_int(payload.get("anti_442_tier", 1))
    if tier is None or not (1 <= tier <= 3):
        return 400, _api_error("ROUTE_NO_PATH", False, False, upstream_code=442)
    walk = scenario == "walk_last_mile" or tier == 3
    steps_0 = [
        {"maneuver_id": 1, "roundabout_exit": 0, "distance_m": 1200, "street_name": "Xa lộ Hà Nội", "location": payload["origin"]},
        {"maneuver_id": 3, "roundabout_exit": 0, "distance_m": 180, "street_name": "189/11 Hoàng Cầm, Thủ Đức", "location": payload["destination"]},
    ]
    if walk:
        steps_0.append({"maneuver_id": 15, "roundabout_exit": 0, "distance_m": 45, "street_name": "Hẻm 189/11/4 (Đi bộ)", "location": payload["destination"]})
    routes = [
        {"distance_m": 6400, "duration_s": 920, "polyline6": "_p~iF~ps|U_ulLnnqC_mqNvxq`@", "steps": steps_0, "has_last_mile_walk": walk, "last_mile_walk_m": 45 if walk else 0},
        {"distance_m": 7100, "duration_s": 1050, "polyline6": "_p~iF~ps|U_ulLnnqC_aaAaaA", "steps": steps_0[:2], "has_last_mile_walk": False, "last_mile_walk_m": 0},
    ]
    return 200, {"routes": routes}


def _handle_search(query: dict[str, list[str]], scenario: str) -> tuple[int, dict[str, Any]]:
    if scenario == "429":
        return 429, _api_error("SEARCH_RATE_LIMITED", True, True, retry_after_s=2)
    if scenario == "503":
        return 503, _api_error("NET_SERVER_ERROR", True, True, retry_after_s=5)
    raw_q = query.get("q", [""])[0]
    if not raw_q.strip():
        return 400, _api_error("SEARCH_OFFLINE_FALLBACK", False, True)
    raw_lim = _safe_int(query.get("limit", ["5"])[0])
    if raw_lim is None or not (1 <= raw_lim <= 20):
        return 400, _api_error("SEARCH_OFFLINE_FALLBACK", False, True)
    include_legacy = query.get("include_legacy_63", ["true"])[0].lower() != "false"
    tokens = [t for t in _fold_vn(raw_q).split() if t not in {"duong", "phuong", "quan", "tp", "tinh"}]
    items = []
    for place in MOCK_PLACES:
        hay = _fold_vn(f"{place['name']} {place['province_34']} {place['legacy_province_63'] if include_legacy else ''}")
        if not tokens or all(tok in hay for tok in tokens):
            items.append({k: v for k, v in place.items() if include_legacy or k != "legacy_province_63"})
    return 200, {"items": items[:raw_lim]}


def handle_request(method: str, raw_path: str, headers: dict[str, str], raw_body: bytes = b"") -> tuple[int, dict[str, Any]]:
    """Pure deterministic router matching all 9 endpoints of contracts/api/openapi-v1.yaml."""
    norm_hdrs = {k.lower(): v for k, v in headers.items()}
    parsed = urlsplit(raw_path)
    path = parsed.path.rstrip("/") or "/"
    query = parse_qs(parsed.query)
    scenario = (query.get("scenario", [""])[0] or norm_hdrs.get("x-mock-scenario", "")).strip().lower()
    if not norm_hdrs.get("x-device-token", "").strip():
        return 401, _api_error("AUTH_SESSION_EXPIRED", False, False)

    payload: dict[str, Any] = {}
    if raw_body:
        try:
            parsed_json = json.loads(raw_body.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return 400, _api_error("NET_TLS_OR_HTTP_ERROR", False, False)
        if not isinstance(parsed_json, dict):
            return 400, _api_error("NET_TLS_OR_HTTP_ERROR", False, False)
        payload = parsed_json

    if method == "POST" and path == "/v1/route": return _handle_route(payload, scenario)
    if method == "GET" and path == "/v1/search": return _handle_search(query, scenario)
    if method == "GET" and path == "/v1/packs/manifest":
        return 200, {"release_id": "2026-w51", "ed25519_sig": "mock-ed25519-sig-v1", "packs": MOCK_PACKS}
    if method == "POST" and path == "/v1/auth/trial":
        if scenario == "429":
            return 429, _api_error("NET_RATE_LIMITED", True, True, retry_after_s=3)
        dev_id, plat = payload.get("device_id"), payload.get("platform")
        if not isinstance(dev_id, str) or len(dev_id) < 8 or plat not in VALID_PLATFORMS:
            return 400, _api_error("AUTH_SESSION_EXPIRED", False, False)
        return 200, {"access_token": f"mock-acc-{dev_id[:8]}", "refresh_token": f"mock-ref-{dev_id[:8]}", "trial_expires_at": "2026-12-25T23:59:59Z"}
    if method == "POST" and path == "/v1/auth/refresh":
        rt = payload.get("refresh_token")
        if scenario == "401" or not isinstance(rt, str) or not rt.strip() or rt == "expired":
            return 401, _api_error("AUTH_SESSION_EXPIRED", True, False)
        return 200, {"access_token": "mock-acc-rotated", "refresh_token": "mock-ref-rotated", "trial_expires_at": "2026-12-25T23:59:59Z"}
    if method == "GET" and path == "/v1/entitlements":
        if scenario == "401" or not _has_bearer(norm_hdrs):
            return 401, _api_error("AUTH_SESSION_EXPIRED", True, False)
        return 200, {"tier": "trial", "active_until": "2026-12-25T23:59:59Z"}
    if method == "POST" and path == "/v1/pins":
        if scenario == "401" or not _has_bearer(norm_hdrs):
            return 401, _api_error("AUTH_SESSION_EXPIRED", True, False)
        if scenario == "429":
            return 429, _api_error("NET_RATE_LIMITED", True, True, retry_after_s=3)
        cam = _safe_int(payload.get("cam_type"))
        if cam is None or not (1 <= cam <= 4) or not _is_geopoint(payload):
            return 400, _api_error("NET_TLS_OR_HTTP_ERROR", False, False)
        return 201, {"status": "queued", "pin_id": "pin-mock-001"}
    if method == "GET" and path == "/v1/speedcams/delta":
        return 200, {"version": "2026.51.1", "sha256": hashlib.sha256(b"speedcam-delta").hexdigest(), "ed25519_sig": "mock-ed25519-sig-v1", "url_or_json": "https://r2.navi.vn/speedcams/delta-2026w51.bin"}
    if method == "GET" and path == "/v1/config/device-overrides":
        mid, fw = query.get("model_id", [""])[0], query.get("fw_ver", [""])[0]
        if not mid or not fw:
            return 400, _api_error("INVALID_DEVICE_PROFILE", False, False)
        ov = json.dumps({"model_id": mid, "fw_ver": fw, "force_unlock_ms": 800})
        return 200, {"version": "2026.51.1", "sha256": hashlib.sha256(ov.encode()).hexdigest(), "ed25519_sig": "mock-ed25519-sig-v1", "url_or_json": ov}
    return 404, _api_error("NET_TLS_OR_HTTP_ERROR", False, True)


class _MockHttpServer(ThreadingHTTPServer):
    daemon_threads = True


class _MockApiHandler(BaseHTTPRequestHandler):
    def _send_json(self, status: int, resp: dict[str, Any]) -> None:
        raw = json.dumps(resp, ensure_ascii=False).encode("utf-8")
        self.send_response(status); self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)

    def _dispatch(self) -> None:
        length = _safe_int(self.headers.get("Content-Length", "0"))
        if length is None or length < 0 or length > MAX_BODY_BYTES:
            self._send_json(413 if (length or 0) > MAX_BODY_BYTES else 400, _api_error("NET_TLS_OR_HTTP_ERROR", False, False))
            return
        body = self.rfile.read(length) if length > 0 else b""
        self._send_json(*handle_request(self.command, self.path, dict(self.headers.items()), body))

    def do_GET(self) -> None: self._dispatch()
    def do_POST(self) -> None: self._dispatch()
    def log_message(self, format: str, *args: object) -> None: return


def create_server(host: str = "127.0.0.1", port: int = 8089) -> ThreadingHTTPServer:
    return _MockHttpServer((host, port), _MockApiHandler)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run deterministic navi2 OpenAPI v1 mock server.")
    parser.add_argument("--host", default="127.0.0.1"); parser.add_argument("--port", type=int, default=8089)
    args = parser.parse_args(argv); srv = create_server(args.host, args.port)
    print(f"navi-mock-api listening on http://{args.host}:{srv.server_address[1]}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
