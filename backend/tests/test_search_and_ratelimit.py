"""Contract, negative, CGNAT rate-limit & TOS tests for M1-B2: GET /v1/search & Martin."""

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

from backend.api.rate_limit import DeviceTokenRateLimiter  # noqa: E402
from backend.search.meili_client import MeiliSearchClient  # noqa: E402
from backend.search.router import create_app  # noqa: E402
from backend.search.vn_normalizer import fold_vn, normalize_search_query  # noqa: E402

ERROR_CATALOG = {e["code"]: e for e in json.loads((REPO_ROOT / "contracts/errors/error_catalog.json").read_text(encoding="utf-8"))["errors"]}
OPENAPI = yaml.safe_load((REPO_ROOT / "contracts/api/openapi-v1.yaml").read_text(encoding="utf-8"))
HDR_A = {"X-Device-Token": "dev-search-alpha-001", "X-Forwarded-For": "113.161.22.9"}
HDR_B = {"X-Device-Token": "dev-search-beta-002", "X-Forwarded-For": "113.161.22.9"}


def _client(handler, api_key: str | None = None, **kw: Any) -> TestClient:
    mclient = MeiliSearchClient(base_url="http://meili-mock:7700", api_key=api_key, transport=httpx.MockTransport(handler))
    return TestClient(create_app(meili_client=mclient, **kw))


def test_vn_normalizer_d_eth_folding_multi_slash_alleys_and_provinces() -> None:
    assert fold_vn("Đường Điện Biên Phủ") == "duong dien bien phu"
    assert fold_vn("Hẻm \u00d0èo Cả \u00f0ồng nai") == "hem deo ca dong nai"
    q1 = normalize_search_query("189/11/4 Hoàng Cầm, Thủ Đức")
    assert q1.alley_prefix == "189/11/4" and q1.search_q == "hoang cam, thu duc"
    q2 = normalize_search_query("Hẻm 45A/12/3B Lê Văn Sỹ")
    assert q2.alley_prefix == "45a/12/3b" and q2.search_q == "le van sy"
    assert normalize_search_query("Ngõ 68 Ngách 12/4 Cầu Giấy").search_q == "cau giay"
    assert normalize_search_query("bv Chợ Rẫy").search_q == "benh vien cho ray"
    assert normalize_search_query("QL 4D Lào Cai").search_q == "quoc lo 4d lao cai"
    assert normalize_search_query("189/11").search_q == "189/11"
    q_leg = normalize_search_query("Đường Ngô Quyền Hải Dương", include_legacy_63=True)
    assert q_leg.matched_legacy_63 == "Hai Duong" and q_leg.mapped_province_34 == "Hai Phong"
    q_brvt = normalize_search_query("Bãi Sau Bà Rịa - Vũng Tàu", include_legacy_63=True)
    assert q_brvt.matched_legacy_63 == "Ba Ria Vung Tau" and q_brvt.mapped_province_34 == "Ho Chi Minh"
    q_hue = normalize_search_query("Chùa Thiên Mụ Thừa Thiên Huế", include_legacy_63=True)
    assert q_hue.matched_legacy_63 == "Thua Thien Hue" and q_hue.mapped_province_34 == "Hue"
    q_noleg = normalize_search_query("Đường Ngô Quyền Hải Dương", include_legacy_63=False)
    assert q_noleg.matched_legacy_63 is None and q_noleg.mapped_province_34 is None


def test_search_200_openapi_geo_sort_legacy_toggle_and_no_alias_blob_leak() -> None:
    assert "/v1/search" in OPENAPI["paths"]
    seen: list[dict[str, Any]] = []
    hits = [
        {"id": "w101", "name": "Đường Ngô Quyền", "province_new": "Hai Phong", "lat": 20.9490, "lon": 106.3102},
        {"id": "w102", "name": "Đường Ngô Quyền", "province_new": "Hai Phong", "province_legacy": "Hai Duong", "lat": 20.9316, "lon": 106.3228},
    ]

    def handler(req: httpx.Request) -> httpx.Response:
        seen.append(json.loads(req.content.decode("utf-8")))
        return httpx.Response(200, json={"hits": hits})

    client = _client(handler)
    assert client.get("/healthz").json() == {"status": "ok"}
    r_leg = client.get("/v1/search", headers=HDR_A, params={"q": "duong Ngo Quyen Hai Duong", "lat": "20.94", "lon": "106.31", "limit": "3"})
    assert r_leg.status_code == 200 and seen[0]["q"] == "ngo quyen hai duong" and seen[0]["limit"] == 3
    assert seen[0]["sort"] == ["_geoPoint(20.94,106.31):asc"] and "attributesToSearchOn" not in seen[0]
    items = r_leg.json()["items"]
    assert len(items) == 2 and items[0]["province_34"] == "Hai Phong" and items[0]["legacy_province_63"] == "Hai Duong"

    r_34 = client.get("/v1/search", headers=HDR_A, params={"q": "Ngo Quyen", "include_legacy_63": "false"})
    assert r_34.status_code == 200 and seen[1]["attributesToSearchOn"] == ["name_ascii", "name", "street", "province_new"]
    assert all("legacy_province_63" not in item for item in r_34.json()["items"])

    # Default query without legacy province MUST NOT leak multi-alias blobs or guess legacies[0]
    hcm_hits = [
        {"id": "n1", "name": "Chợ Bến Thành", "province_new": "Ho Chi Minh", "province_legacy": "Binh Duong Ba Ria Vung Tau Thu Duc", "lat": 10.7726, "lon": 106.6993},
        {"id": "n2", "name": "Dinh Độc Lập", "province_new": "Ho Chi Minh", "lat": 10.7769, "lon": 106.6953},
    ]
    r_hcm = _client(lambda _r: httpx.Response(200, json={"hits": hcm_hits})).get("/v1/search", headers=HDR_A, params={"q": "Cho Ben Thanh"})
    assert r_hcm.status_code == 200 and all("legacy_province_63" not in it for it in r_hcm.json()["items"])


def test_search_rate_limit_429_is_cgnat_safe_and_lru_bounded() -> None:
    client = _client(lambda _r: httpx.Response(200, json={"hits": []}), rate_limit_max=2, rate_limit_window_s=60, rate_limit_max_buckets=32)
    assert client.get("/v1/search", headers=HDR_A, params={"q": "Ben Thanh"}).status_code == 200
    assert client.get("/v1/search", headers=HDR_A, params={"q": "Ben Thanh"}).status_code == 200
    lim = client.get("/v1/search", headers=HDR_A, params={"q": "Ben Thanh"})
    err = lim.json()
    assert lim.status_code == 429 and err["error_code"] == "SEARCH_RATE_LIMITED"
    assert err["retryable"] is ERROR_CATALOG["SEARCH_RATE_LIMITED"]["retryable"]
    assert err["fallback_offline"] is ERROR_CATALOG["SEARCH_RATE_LIMITED"]["fallback_offline"]
    assert err["retry_after_s"] >= 1 and "Retry-After" in lim.headers
    assert client.get("/v1/search", headers=HDR_B, params={"q": "Ben Thanh"}).status_code == 200
    limiter: DeviceTokenRateLimiter = client.app.state.rate_limiter
    with ThreadPoolExecutor(max_workers=8) as pool:
        assert all(pool.map(lambda i: limiter.allow(f"search-soak-{i}")[0], range(200)))
    assert len(limiter._buckets) <= 32


@pytest.mark.parametrize("kind,exp_code", [
    ("502", "NET_SERVER_ERROR"), ("302", "NET_SERVER_ERROR"), ("timeout", "NET_TIMEOUT"),
    ("bad_json_nan", "NET_SERVER_ERROR"), ("missing_hits", "NET_SERVER_ERROR"),
])
def test_search_upstream_failures_and_api_key_header(kind: str, exp_code: str) -> None:
    seen_auth: list[str] = []

    def handler(req: httpx.Request) -> httpx.Response:
        seen_auth.append(req.headers.get("authorization", ""))
        if kind == "timeout":
            raise httpx.ReadTimeout("meilisearch timeout")
        if kind == "302":
            return httpx.Response(302, headers={"Location": "http://other"})
        if kind == "bad_json_nan":
            return httpx.Response(200, content=b'{"hits":[{"id":"1","name":"A","province_new":"Ha Noi","lat":NaN,"lon":105.8}]}')
        if kind == "missing_hits":
            return httpx.Response(200, json={"unexpected": True})
        return httpx.Response(502, text="bad gateway")

    secret = "test-meili-secret-key"
    resp = _client(handler, api_key=secret).get("/v1/search", headers=HDR_A, params={"q": "Hoan Kiem"})
    err = resp.json()
    assert seen_auth == [f"Bearer {secret}"] and secret not in resp.text
    assert resp.status_code == 503 and err["error_code"] == exp_code
    assert err["retryable"] is ERROR_CATALOG[exp_code]["retryable"]
    assert err["fallback_offline"] is ERROR_CATALOG[exp_code]["fallback_offline"]
    assert err["retry_after_s"] >= 1 and "Retry-After" in resp.headers


def test_search_auth_and_query_validation_boundaries() -> None:
    client = _client(lambda _r: httpx.Response(200, json={"hits": []}))
    assert client.get("/v1/search", params={"q": "Ha Noi"}).status_code == 401
    assert client.get("/v1/search", headers={"X-Device-Token": "t" * 300}, params={"q": "Ha Noi"}).status_code == 401
    bad_params = [
        {}, {"q": ""}, {"q": "   "}, {"q": "\u0301"}, {"q": "a" * 161},
        {"q": "Ha Noi", "limit": "0"}, {"q": "Ha Noi", "limit": "21"}, {"q": "Ha Noi", "limit": "abc"},
        {"q": "Ha Noi", "limit": "\u00b2"}, {"q": "Ha Noi", "limit": "9" * 4500},
        {"q": "Ha Noi", "lat": "21.0"}, {"q": "Ha Noi", "lon": "105.8"},
        {"q": "Ha Noi", "lat": "95.0", "lon": "105.8"}, {"q": "Ha Noi", "lat": "NaN", "lon": "105.8"},
        {"q": "Ha Noi", "lat": "1_0.5", "lon": "105.8"}, {"q": "Ha Noi", "include_legacy_63": "maybe"},
    ]
    for params in bad_params:
        r = client.get("/v1/search", headers=HDR_A, params=params)
        assert r.status_code == 400 and r.json()["error_code"] in ERROR_CATALOG and r.json()["fallback_offline"] is False


def test_legacy_63_fallback_rewrite_and_malformed_hit_sanitization() -> None:
    queries_seen: list[str] = []

    def handler(req: httpx.Request) -> httpx.Response:
        q = json.loads(req.content.decode("utf-8"))["q"]
        queries_seen.append(q)
        if "ho chi minh" in q:
            return httpx.Response(200, json={"hits": [
                None,
                {"id": "bad1", "name": "Bad", "province_new": "Ho Chi Minh", "lat": True, "lon": 106.7},
                {"id": ["bad2"], "name": "ListId", "province_new": "Ho Chi Minh", "lat": 10.3, "lon": 107.0},
                {"id": 201, "housenumber": "12", "street": "Thùy Vân", "province_new": "Ho Chi Minh", "lat": "", "lon": "", "_geo": {"lat": 10.336, "lng": 107.088}, "province_legacy": ["ignored"]},
            ]})
        return httpx.Response(200, json={"hits": []})

    resp = _client(handler).get("/v1/search", headers=HDR_A, params={"q": "Bãi Sau Bà Rịa - Vũng Tàu"})
    assert resp.status_code == 200 and len(queries_seen) == 2 and queries_seen[1] == "bai sau ho chi minh"
    items = resp.json()["items"]
    assert len(items) == 1 and items[0]["id"] == "201" and items[0]["name"] == "12 Thùy Vân"
    assert items[0]["lat"] == 10.336 and items[0]["lon"] == 107.088 and items[0]["legacy_province_63"] == "Ba Ria Vung Tau"


def test_zero_google_maps_geocoding_and_martin_yaml_config() -> None:
    forbidden = ("maps.googleapis.com", "geocode/json", "googlemaps", "places.googleapis.com")
    for path in list((REPO_ROOT / "backend/search").glob("*.py")) + [REPO_ROOT / "backend/tiles/martin.yaml"]:
        text = path.read_text(encoding="utf-8").lower()
        assert not any(tok in text for tok in forbidden), f"Forbidden Google geocoding token in {path}"
    cfg = yaml.safe_load((REPO_ROOT / "backend/tiles/martin.yaml").read_text(encoding="utf-8"))
    assert cfg["listen_addresses"] == "0.0.0.0:3000" and int(cfg["cache_size_mb"]) >= 128
    assert cfg["pmtiles"]["paths"] and cfg["mbtiles"]["paths"]
