"""Unit tests for PoC-D1 safety patching, fail-closed checks, ranker, province math & verifier."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts/poc_d1"))

import poc_d1_eval  # noqa: E402
import run_poc_d1  # noqa: E402
import vn_pbf_tools  # noqa: E402


def test_vn_normalize_and_preprocess_query() -> None:
    assert vn_pbf_tools.vn_normalize("Đường Điện Biên Phủ") == "duong dien bien phu"
    assert run_poc_d1._preprocess_query("189/11 Hoàng Cầm") == "hoang cam"
    assert run_poc_d1._preprocess_query("Hẻm 45A/12 Lê Văn Sỹ") == "le van sy"
    assert run_poc_d1._preprocess_query("Ngõ 68 Ngách 12 Cầu Giấy") == "cau giay"
    assert run_poc_d1._preprocess_query("bv Chợ Rẫy") == "benh vien cho ray"


def test_patch_way_blocks_cao_bo_mai_son_120_and_strips_directional() -> None:
    # F-01: 120 km/h expressway mistakenly tagged motorcycle=yes + directional override
    tags = {
        "highway": "motorway", "name": "Đường cao tốc Cao Bồ - Mai Sơn", "ref": "CT.01",
        "maxspeed": "120", "motorcycle": "yes", "motorcycle:forward": "yes", "moped:backward": "yes",
    }
    out, reason = vn_pbf_tools.patch_way_tags(tags)
    assert reason == "motorway_blocked"
    assert out["motorcycle"] == "no" and out["moped"] == "no" and out["mofa"] == "no"
    assert "motorcycle:forward" not in out and "moped:backward" not in out


def test_patch_way_allows_legal_ct29_approach_and_rejects_mph() -> None:
    ct29 = {
        "highway": "motorway", "name": "Đường dẫn cao tốc TP.HCM - Long Thành - Dầu Giây",
        "ref": "CT.29", "maxspeed": "60", "maxspeed:motorcycle": "50",
        "motorcycle": "yes", "motorcycle:lanes": "no|no|yes",
    }
    out, reason = vn_pbf_tools.patch_way_tags(ct29)
    assert reason is None and out["motorcycle"] == "yes"

    mph_trap = {"highway": "motorway", "maxspeed": "60 mph", "motorcycle": "yes"}
    out2, reason2 = vn_pbf_tools.patch_way_tags(mph_trap)
    assert reason2 == "motorway_blocked" and out2["motorcycle"] == "no"


def test_patch_way_hard_blocks_tunnels_elevated_and_syncs_moped_no() -> None:
    hv, r1 = vn_pbf_tools.patch_way_tags({"highway": "trunk", "name": "Hầm đường bộ Hải Vân", "tunnel": "yes", "motorcycle": "yes"})
    assert r1 == "facility_hard_blocked" and hv["motorcycle"] == "no" and hv["moped"] == "no"

    vd3, r2 = vn_pbf_tools.patch_way_tags({"highway": "trunk_link", "name": "Cầu cạn Vành đai 3", "motorcycle": "yes"})
    assert r2 == "facility_hard_blocked" and vd3["motorcycle"] == "no" and vd3["moped"] == "no"

    airport, r3 = vn_pbf_tools.patch_way_tags({"highway": "tertiary", "motorcycle": "no"})
    assert r3 == "moped_synced_no" and airport["moped"] == "no"


def test_patch_node_barrier_guards() -> None:
    strict, r1 = vn_pbf_tools.patch_node_tags({"barrier": "motorcycle_barrier", "motorcycle": "yes"})
    assert r1 == "strict_barrier_locked" and strict["motorcycle"] == "no" and strict["moped"] == "no"

    ped, r2 = vn_pbf_tools.patch_node_tags({"barrier": "bollard", "access": "no"})
    assert r2 is None and ped.get("motorcycle") is None

    ok, r3 = vn_pbf_tools.patch_node_tags({"barrier": "bollard"})
    assert r3 == "bollard_opened" and ok["motorcycle"] == "yes" and ok["moped"] == "yes"


def test_anti_zigzag_ranker_enforces_105_bound_and_three_tier_motorcycle_only() -> None:
    resp = {
        "trip": {"summary": {"time": 120, "length": 1.2}, "legs": [{"maneuvers": [{}] * 10}]},
        "alternates": [
            {"trip": {"summary": {"time": 125, "length": 1.2}, "legs": [{"maneuvers": [{}] * 3}]}},
            {"trip": {"summary": {"time": 140, "length": 1.3}, "legs": [{"maneuvers": [{}] * 1}]}},
        ],
    }
    best, az_ok, alts, mans, reranked = run_poc_d1._rank_candidates(resp)
    assert az_ok is True and best["summary"]["time"] == 125 and alts == 2 and mans == 3 and reranked is True

    route = {"from": [10.8752, 106.7648], "to": [10.7725, 106.6980]}
    for tier, exp_r in ((1, 35), (2, 150), (3, 600)):
        req = run_poc_d1._build_route_req(route, "patched-vn", tier=tier)
        assert req["costing"] == "motorcycle"
        assert req["locations"][0]["radius"] == exp_r
    t3_loc = run_poc_d1._build_route_req(route, "patched-vn", tier=3)["locations"][0]
    assert t3_loc["minimum_reachability"] == 200
    assert t3_loc["search_filter"]["min_road_class"] == "residential"


def test_check_motorway_edges_is_fail_closed_and_strict_allowlist() -> None:
    req = {"costing": "motorcycle", "costing_options": {"motorcycle": {"top_speed": 60}}}
    trip = {"legs": [{"shape": "abc"}]}
    with mock.patch.object(poc_d1_eval, "_http_json", return_value=(400, {"error": "bad"})):
        viols, _, traced = run_poc_d1._check_motorway_edges("http://x", trip, req)
        assert viols == ["trace_failed:http_400_edges_0"] and traced == 0
    with mock.patch.object(poc_d1_eval, "_http_json", return_value=(200, {"edges": []})):
        viols, _, traced = run_poc_d1._check_motorway_edges("http://x", trip, req)
        assert viols == ["trace_failed:http_200_edges_0"] and traced == 0
    # Non-CT.29 motorway_link named "Đường dẫn" at 50km/h MUST be flagged as violation
    fake_edges = [
        {"road_class": "motorway", "names": ["Đường dẫn cao tốc Pháp Vân"], "speed_limit": 50, "way_id": 999},
        {"road_class": "trunk", "names": ["Cầu cạn Vành đai 3"], "speed_limit": 80, "way_id": 888},
        {"road_class": "motorway", "names": ["CT.29", "Đường dẫn cao tốc TP.HCM - Long Thành"], "speed_limit": 60, "way_id": 1548311022},
    ]
    with mock.patch.object(poc_d1_eval, "_http_json", return_value=(200, {"edges": fake_edges})):
        viols, legal, traced = run_poc_d1._check_motorway_edges("http://x", trip, req)
        assert traced == 3
        assert any("way=999" in v for v in viols)
        assert any("banned_elevated" in v for v in viols)
        assert len(legal) == 1 and "1548311022" in legal[0]


def test_province_disambiguation_benchmark_uniqueness_and_strict_verifier(tmp_path: Path) -> None:
    assert vn_pbf_tools._guess_province(10.7779, 106.7591) == "Ho Chi Minh"
    assert vn_pbf_tools._guess_province(10.7274, 106.7126) == "Ho Chi Minh"
    assert vn_pbf_tools._guess_province(10.4600, 105.6300) == "Dong Thap"
    routes = json.loads((REPO_ROOT / "tests/poc_d1/vn_50_routes.json").read_text(encoding="utf-8"))["routes"]
    queries = json.loads((REPO_ROOT / "tests/poc_d1/vn_500_queries.json").read_text(encoding="utf-8"))["queries"]
    assert len(routes) == 50 and len(queries) == 500
    assert len({vn_pbf_tools.vn_normalize(q["query"]) for q in queries}) == 500
    bad = tmp_path / "bad.json"
    bad.write_text(json.dumps({
        "patch_stats": {"vn_pbf_tools_sha256": "stale"},
        "patched_routes": {"mode": "patched-vn", "passed": 50, "total": 50, "error_442_count": 0, "motorway_violation_routes": 0, "zigzag_failures": 0, "details": []},
        "province_packs": {"province_count": 34, "packs": []},
        "meilisearch": {"total": 500, "recall_at_5": 0.96},
    }), encoding="utf-8")
    assert run_poc_d1.verify_results(bad, check_report=False) == 1
