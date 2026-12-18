"""Contract, negative, boundary & soak tests for M1-B1: POST /v1/route."""

from __future__ import annotations

import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

import httpx
import pytest
import yaml
from starlette.testclient import TestClient

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from backend.routing.anti_zigzag import rank_valhalla_trips  # noqa: E402
from backend.routing.app import MAX_REQUEST_BODY_BYTES, create_app  # noqa: E402
from backend.routing.valhalla_client import ValhallaClient, decode_polyline6, encode_polyline6  # noqa: E402

ERROR_CATALOG = {e["code"]: e for e in json.loads((REPO_ROOT / "contracts/errors/error_catalog.json").read_text(encoding="utf-8"))["errors"]}
OPENAPI = yaml.safe_load((REPO_ROOT / "contracts/api/openapi-v1.yaml").read_text(encoding="utf-8"))
ORIGIN, DEST = {"lat": 10.7889, "lon": 106.6784}, {"lat": 10.8185, "lon": 106.6588}
HDR_A = {"X-Device-Token": "dev-token-alpha-001", "X-Forwarded-For": "203.113.10.5"}
HDR_B = {"X-Device-Token": "dev-token-beta-002", "X-Forwarded-For": "203.113.10.5"}


def _trip(coords: list[tuple[float, float]], time_s: float, km: float, maneuvers: list[dict[str, Any]]) -> dict[str, Any]:
    return {"summary": {"time": time_s, "length": km}, "legs": [{"shape": encode_polyline6(coords), "maneuvers": maneuvers}]}


def _client(handler, **kw: Any) -> TestClient:
    return TestClient(create_app(valhalla_client=ValhallaClient("http://valhalla-mock:8002", transport=httpx.MockTransport(handler)), **kw))


def test_route_200_matches_openapi_and_healthz() -> None:
    assert "/v1/route" in OPENAPI["paths"]
    coords = [(10.7889, 106.6784), (10.8020, 106.6700), (10.8100, 106.6640), (10.8185, 106.6588)]
    trip = _trip(coords, 420.4, 4.382, [
        {"type": 1, "length": 1.5, "street_names": ["Lê Văn Sỹ"], "begin_shape_index": 0},
        {"type": 10, "length": 1.4, "street_names": ["Hoàng Văn Thụ"], "begin_shape_index": 1},
        {"type": 26, "length": 1.482, "street_names": ["Lăng Cha Cả"], "roundabout_exit_count": 2, "begin_shape_index": 2},
        {"type": 4, "length": 0.0, "street_names": ["Trường Sơn"], "begin_shape_index": 3},
    ])
    client = _client(lambda _r: httpx.Response(200, json={"trip": trip, "alternates": []}))
    assert client.get("/healthz").json() == {"status": "ok"}
    resp = client.post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"})
    r0 = resp.json()["routes"][0]
    assert resp.status_code == 200 and r0["distance_m"] == 4382 and r0["duration_s"] == 420
    assert r0["has_last_mile_walk"] is False and r0["last_mile_walk_m"] == 0 and len(decode_polyline6(r0["polyline6"])) == 4
    assert [s["maneuver_id"] for s in r0["steps"]] == [1, 6, 10, 14] and r0["steps"][2]["roundabout_exit"] == 2
    assert r0["steps"][1]["street_name"] == "Hoàng Văn Thụ" and abs(r0["steps"][1]["location"]["lat"] - 10.8020) < 1e-5


def test_anti_zigzag_ranker_enforces_exact_105_percent_bound() -> None:
    coords = [(10.7889, 106.6784), (10.8185, 106.6588)]
    zz = _trip(coords, 100.0, 2.0, [{"type": 15, "length": 0.2, "begin_shape_index": 0}] * 10)
    at_b = _trip(coords, 105.0, 2.1, [{"type": 1, "length": 1.0, "begin_shape_index": 0}] * 3)
    over = _trip(coords, 105.1, 2.2, [{"type": 1, "length": 2.2, "begin_shape_index": 0}])
    ranked, reranked = rank_valhalla_trips({"trip": zz, "alternates": [{"trip": at_b}, {"trip": over}]})
    assert reranked is True and [t["summary"]["time"] for t in ranked] == [105.0, 100.0, 105.1]


def test_anti_442_escalates_tier1_to_tier3_pure_motorcycle_and_walk_last_mile() -> None:
    seen: list[dict[str, Any]] = []
    t3 = _trip([(10.7889, 106.6784), (10.8175, 106.6588)], 322.0, 4.30, [
        {"type": 1, "length": 4.30, "street_names": ["Trường Sơn"], "begin_shape_index": 0},
        {"type": 4, "length": 0.0, "street_names": ["Trường Sơn"], "begin_shape_index": 1},
    ])

    def handler(req: httpx.Request) -> httpx.Response:
        seen.append(json.loads(req.content.decode("utf-8")))
        if len(seen) <= 2:
            return httpx.Response(400, json={"error_code": 442 if len(seen) == 1 else 170})
        return httpx.Response(200, json={"trip": t3, "alternates": []})

    resp = _client(handler).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle", "heading_deg": 45, "search_radius_m": 20})
    assert resp.status_code == 200 and len(seen) == 3 and [p["costing"] for p in seen] == ["motorcycle"] * 3
    assert [p["locations"][0]["radius"] for p in seen] == [20, 150, 400] and seen[0]["locations"][0]["heading"] == 45
    assert "heading" not in seen[1]["locations"][0] and "heading" not in seen[2]["locations"][0]
    assert seen[0]["costing_options"]["motorcycle"]["use_tolls"] == 0.0 and seen[0]["costing_options"]["motorcycle"]["maneuver_penalty"] == 12
    assert seen[2]["locations"][0]["minimum_reachability"] == 200 and seen[2]["locations"][0]["search_filter"]["min_road_class"] == "residential"
    route = resp.json()["routes"][0]
    assert route["has_last_mile_walk"] is True and 80 <= route["last_mile_walk_m"] <= 150
    assert route["steps"][-1]["maneuver_id"] == 15 and route["steps"][-1]["location"] == DEST


def test_anti_442_exhausted_returns_400_route_no_path() -> None:
    calls = 0

    def handler(_r: httpx.Request) -> httpx.Response:
        nonlocal calls
        calls += 1
        return httpx.Response(400, json={"error_code": 442})

    resp = _client(handler).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"})
    err = resp.json()
    assert calls == 3 and resp.status_code == 400 and err["error_code"] == "ROUTE_NO_PATH" and err["upstream_code"] == 442
    assert err["retryable"] is ERROR_CATALOG["ROUTE_NO_PATH"]["retryable"] and err["fallback_offline"] is ERROR_CATALOG["ROUTE_NO_PATH"]["fallback_offline"]


def test_rate_limit_429_cgnat_safe_and_lru_memory_bound_soak() -> None:
    trip = _trip([(10.7889, 106.6784), (10.8185, 106.6588)], 300.0, 3.0, [{"type": 1, "length": 3.0, "begin_shape_index": 0}])
    client = _client(lambda _r: httpx.Response(200, json={"trip": trip}), rate_limit_max=2, rate_limit_window_s=60, rate_limit_max_buckets=32)
    payload = {"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"}
    assert client.post("/v1/route", headers=HDR_A, json=payload).status_code == 200
    assert client.post("/v1/route", headers=HDR_A, json=payload).status_code == 200
    lim = client.post("/v1/route", headers=HDR_A, json=payload)
    assert lim.status_code == 429 and lim.json()["error_code"] == "NET_RATE_LIMITED" and lim.json()["fallback_offline"] is True and "Retry-After" in lim.headers
    assert client.post("/v1/route", headers=HDR_B, json=payload).status_code == 200  # CGNAT-safe: same IPv4, distinct device token
    limiter = client.app.state.rate_limiter
    with ThreadPoolExecutor(max_workers=8) as pool:
        assert all(pool.map(lambda i: limiter.allow(f"soak-tok-{i}")[0], range(200)))
    assert len(limiter._buckets) <= 32


@pytest.mark.parametrize("kind,exp_code", [
    ("502", "NET_SERVER_ERROR"), ("timeout", "NET_TIMEOUT"), ("404_proxy", "NET_SERVER_ERROR"),
    ("bad_json_nan", "NET_SERVER_ERROR"), ("bad_trip_null", "NET_SERVER_ERROR"),
])
def test_upstream_failures_and_malformed_responses_return_503(kind: str, exp_code: str) -> None:
    def handler(_r: httpx.Request) -> httpx.Response:
        if kind == "timeout":
            raise httpx.ReadTimeout("timed out")
        if kind == "404_proxy":
            return httpx.Response(404, json={"detail": "Not Found"})
        if kind == "bad_json_nan":
            return httpx.Response(200, content=b'{"trip":{"summary":{"time":NaN,"length":1},"legs":[{"shape":"_p~iF~ps|U"}]}}')
        if kind == "bad_trip_null":
            return httpx.Response(200, json={"trip": {"summary": {"time": None, "length": 1}, "legs": [{"shape": "_p~iF~ps|U"}]}})
        return httpx.Response(502, text="bad gateway")

    resp = _client(handler).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"})
    err = resp.json()
    assert resp.status_code == 503 and err["error_code"] == exp_code
    assert err["retryable"] is ERROR_CATALOG[exp_code]["retryable"] and err["fallback_offline"] is ERROR_CATALOG[exp_code]["fallback_offline"]


def test_auth_and_negative_validation_boundaries() -> None:
    client = _client(lambda _r: httpx.Response(200, json={}))
    assert client.post("/v1/route", json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"}).status_code == 401
    assert client.post("/v1/route", headers={"X-Device-Token": "x" * 300}, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"}).status_code == 401
    bad_payloads = [
        json.dumps({"origin": {"lat": 999, "lon": 106.6}, "destination": DEST, "mode": "motorcycle"}).encode(),
        json.dumps({"origin": {"lat": True, "lon": 106.6}, "destination": DEST, "mode": "motorcycle"}).encode(),
        json.dumps({"origin": ORIGIN, "destination": DEST, "mode": "motor_scooter"}).encode(),
        json.dumps({"origin": ORIGIN, "destination": DEST, "mode": "motorcycle", "alternates": 3}).encode(),
        json.dumps({"origin": ORIGIN, "destination": DEST, "mode": "motorcycle", "heading_deg": 360}).encode(),
        json.dumps({"origin": ORIGIN, "destination": DEST, "mode": "motorcycle", "heading_deg": None}).encode(),
        json.dumps({"origin": ORIGIN, "destination": DEST, "mode": "motorcycle", "via_points": [ORIGIN] * 21}).encode(),
        b"[]", b'{"origin":{"lat":NaN,"lon":106.6},"destination":{"lat":10.8,"lon":106.6},"mode":"car"}', b" " * (MAX_REQUEST_BODY_BYTES + 10),
    ]
    for raw in bad_payloads:
        r = client.post("/v1/route", headers=HDR_A, content=raw)
        assert r.status_code == 400 and r.json()["error_code"] in ERROR_CATALOG and r.json()["retryable"] is False


def test_banned_facilities_eth_folding_word_boundary_and_car_mode() -> None:
    coords = [(16.2355, 108.0812), (16.1215, 108.1332)]
    for name in ("Hầm \u00d0èo Cả", "Vành \u00f0ai 3 trên cao", "Cầu cạn Vành đai 2", "Hầm Hải Vân"):
        banned = _trip(coords, 100.0, 6.0, [{"type": 1, "length": 6.0, "street_names": [name], "begin_shape_index": 0}])
        fail = _client(lambda _r, b=banned: httpx.Response(200, json={"trip": b})).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"})
        assert fail.status_code == 400 and fail.json()["error_code"] == "ROUTE_NO_PATH"
    car_tun = _trip(coords, 100.0, 6.0, [{"type": 1, "length": 6.0, "street_names": ["Hầm Hải Vân"], "begin_shape_index": 0}])
    assert _client(lambda _r: httpx.Response(200, json={"trip": car_tun})).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "car"}).status_code == 200
    legal_zz = _trip(coords, 200.0, 12.0, [{"type": 15, "length": 1.0, "street_names": ["Phạm Văn Đồng", "Đèo Hải Vân"], "begin_shape_index": 0}] * 8)
    legal_ok = _trip(coords, 208.0, 12.4, [{"type": 1, "length": 6.0, "street_names": ["Đèo Hải Vân"], "begin_shape_index": 0}] * 2)
    resp = _client(lambda _r: httpx.Response(200, json={"trip": car_tun, "alternates": [{"trip": legal_zz}, {"trip": legal_ok}]})).post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "motorcycle"})
    assert resp.status_code == 200 and [r["duration_s"] for r in resp.json()["routes"]] == [208, 200]


def test_via_points_stitching_prefer_main_roads_and_walk_mode() -> None:
    captured: list[dict[str, Any]] = []
    leg1, leg2 = [(10.7889, 106.6784), (10.8000, 106.6700)], [(10.8000, 106.6700), (10.8185, 106.6588)]
    multi = {
        "summary": {"time": 360.0, "length": 4.2},
        "legs": [
            {"shape": encode_polyline6(leg1), "maneuvers": [{"type": 1, "length": 2.0, "street_names": ["QL.1A"], "begin_shape_index": 0}]},
            {"shape": encode_polyline6(leg2), "maneuvers": [{"type": 15, "length": 2.2, "street_names": ["Đèo Hải Vân"], "begin_shape_index": 0}]},
        ],
    }

    def handler(req: httpx.Request) -> httpx.Response:
        captured.append(json.loads(req.content.decode("utf-8")))
        return httpx.Response(200, json={"trip": multi})

    client = _client(handler)
    r_via = client.post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "via_points": [{"lat": 10.8, "lon": 106.67}], "destination": DEST, "mode": "motorcycle", "prefer_main_roads": True, "anti_442_tier": 2, "search_radius_m": 200})
    assert r_via.status_code == 200 and captured[0]["alternates"] == 0 and captured[0]["locations"][0]["radius"] == 200
    assert captured[0]["costing_options"]["motorcycle"]["maneuver_penalty"] == 18 and captured[0]["costing_options"]["motorcycle"]["alley_penalty"] == 40
    assert len(decode_polyline6(r_via.json()["routes"][0]["polyline6"])) == 3
    r_walk = client.post("/v1/route", headers=HDR_A, json={"origin": ORIGIN, "destination": DEST, "mode": "walk", "anti_442_tier": 3})
    assert r_walk.status_code == 200 and captured[1]["costing"] == "pedestrian" and "search_filter" not in captured[1]["locations"][0] and r_walk.json()["routes"][0]["has_last_mile_walk"] is False
