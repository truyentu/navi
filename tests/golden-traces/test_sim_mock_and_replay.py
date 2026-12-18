"""Contract-driven tests for M0-U4 sim-mock suite and 5 VN golden traces (Risk: R2)."""

from __future__ import annotations

import importlib.util
import json
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

import jsonschema
import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
CONTRACTS_DIR = REPO_ROOT / "contracts"
SIM_MOCK_DIR = REPO_ROOT / "sim-mock"
TRACES_DIR = Path(__file__).resolve().parent

for _p in (REPO_ROOT / "tests" / "contracts", TRACES_DIR):
    if str(_p) not in sys.path:
        sys.path.insert(0, str(_p))

from uwp_codec_ref import decode_uwp  # noqa: E402


def _load_module(name: str, path: Path):
    assert path.is_file(), f"Missing module file: {path.relative_to(REPO_ROOT)}"
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def _snake_to_camel(name: str) -> str:
    parts = name.split("_")
    return parts[0] + "".join(p.capitalize() for p in parts[1:])


def _http_json(url: str, method: str = "GET", headers: dict[str, str] | None = None, body: Any = None) -> tuple[int, dict[str, Any], float]:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req_headers = {"Content-Type": "application/json", **(headers or {})}
    req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
    t0 = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=2.0) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8")), (time.perf_counter() - t0) * 1000.0
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read().decode("utf-8")), (time.perf_counter() - t0) * 1000.0


def test_mock_phone_matches_all_valid_golden_uwp_fixtures() -> None:
    mp = _load_module("navi_mock_phone", SIM_MOCK_DIR / "navi-mock-phone" / "mock_phone.py")
    emitted = dict(mp.emit_golden_sequence())
    valid_dir = CONTRACTS_DIR / "uwp-nav-v1" / "fixtures" / "valid"
    expected_files = sorted(valid_dir.glob("*.bin"))
    assert len(expected_files) == 7 and set(emitted.keys()) == {p.name for p in expected_files}
    for fpath in expected_files:
        raw = emitted[fpath.name]
        assert raw == fpath.read_bytes(), f"Golden wire mismatch for {fpath.name}"
        assert decode_uwp(raw)["msg_type"] in {0x01, 0x02, 0x03, 0x04, 0x05, 0x06}


def test_mock_phone_demo_trip_encodings_vector45_and_utf8_bounds() -> None:
    mp = _load_module("navi_mock_phone", SIM_MOCK_DIR / "navi-mock-phone" / "mock_phone.py")
    p1, p2 = mp.MockPhone(trip_id=2048), mp.MockPhone(trip_id=2048)
    s1, s2 = p1.generate_demo_trip(), p2.generate_demo_trip()
    assert s1 == s2 and len(s1) >= 6
    assert {0x01, 0x02, 0x03, 0x04, 0x06}.issubset({decode_uwp(raw)["msg_type"] for raw in s1})

    for npts in (29, 45, 90):
        vec = decode_uwp(p1.build_vector_frame(npts))
        assert len(vec["route_pts"]) == npts

    long_street = "Đường Nguyễn Văn Linh nối dài Khu đô thị Phú Mỹ Hưng, Quận 7"
    f02 = p1.build_nav_telemetry(speed_kph_x10=420, speed_limit_kph=50, maneuver_id=3, maneuver_dist_m=120, street=long_street, zone_flags=0x41)
    assert len(f02) <= 64 and f02[28] == 0x41 and len(decode_uwp(f02)["street_utf8"].encode("utf-8")) <= 33
    assert mp.truncate_utf8_bytes("abĐx", 4) == "abĐ".encode("utf-8") and mp.truncate_utf8_bytes("abĐx", 3) == b"ab" and mp.truncate_utf8_bytes("ab", 0) == b""
    assert isinstance(mp.wrap_for_transport(f02, "BASE64_WRAP"), str) and mp.wrap_for_transport(f02, "FLAT_INT32_ARRAY")[0] == len(f02)

    cli = subprocess.run([sys.executable, str(SIM_MOCK_DIR / "navi-mock-phone" / "mock_phone.py"), "--mode", "golden", "--format", "hex"], capture_output=True, text=True, check=False)
    assert cli.returncode == 0 and len(cli.stdout.strip().splitlines()) == 7
    cli_b64 = subprocess.run([sys.executable, str(SIM_MOCK_DIR / "navi-mock-phone" / "mock_phone.py"), "--mode", "trip", "--encoding", "BASE64_WRAP"], capture_output=True, text=True, check=False)
    assert cli_b64.returncode == 0 and len(cli_b64.stdout.strip().splitlines()) >= 6


def test_mock_core_swift_and_kotlin_stubs_match_frozen_udl_and_public_inits() -> None:
    udl = (CONTRACTS_DIR / "uniffi" / "navi_core.udl").read_text(encoding="utf-8")
    err_variants = re.findall(r'"([A-Za-z0-9]+)"', re.search(r"\[Error\]\s*enum\s+NaviError\s*\{([^}]+)\}", udl, re.DOTALL).group(1))
    dicts = re.findall(r"dictionary\s+(\w+)\s*\{", udl)
    enums = re.findall(r"enum\s+(\w+)\s*\{", udl)
    ns_funcs = re.findall(r"\b([a-z][a-z0-9_]+)\s*\(", re.search(r"namespace\s+navi_core\s*\{([^}]+)\}", udl, re.DOTALL).group(1))
    methods = [m for m in re.findall(r"\b([a-z][a-z0-9_]+)\s*\(", re.search(r"interface\s+NaviCoreSession\s*\{([^}]+)\}", udl, re.DOTALL).group(1)) if m != "constructor"]

    stub_dirs = [
        ("swift", SIM_MOCK_DIR / "navi-mock-core" / "SwiftStub", "*.swift"),
        ("kotlin", SIM_MOCK_DIR / "navi-mock-core" / "KotlinStub", "*.kt"),
    ]
    for lang, sdir, pat in stub_dirs:
        files = sorted(sdir.glob(pat))
        assert files, f"No {lang} stubs in {sdir}"
        combined = []
        for path in files:
            raw = path.read_bytes()
            assert b"\r\n" not in raw, f"CRLF in {path.name}"
            txt = raw.decode("utf-8")
            assert txt.count("{") == txt.count("}") and txt.count("(") == txt.count(")")
            assert "0xFFFFFFFF" not in txt.upper() and "OneDrive" not in txt and "Users/brand" not in txt
            combined.append(txt)
        text = "\n".join(combined)
        for name in enums + dicts + ["NaviCoreSession"]:
            assert re.search(rf"\b{name}\b", text), f"{lang} stub missing type {name}"
        for var in err_variants:
            target = var[0].lower() + var[1:] if lang == "swift" else var
            assert re.search(rf"\b{target}\b", text), f"{lang} stub missing NaviError::{var}"
        for fn in ns_funcs + methods:
            assert re.search(rf"\b{_snake_to_camel(fn)}\s*\(", text), f"{lang} stub missing method {_snake_to_camel(fn)}()"
        if lang == "swift":
            for struct_name in dicts:
                m = re.search(rf"public\s+struct\s+{struct_name}\b[^{{]*\{{([^}}]+)\}}", text, re.DOTALL)
                assert m and "public init(" in m.group(1), f"Swift struct {struct_name} missing explicit public init(...)"
            assert "raw[0]" not in text, "Swift decodeUwpFrame must convert Data slice to 0-based [UInt8]"


def test_mock_api_live_http_endpoints_and_fault_modes() -> None:
    srv_mod = _load_module("navi_mock_api", SIM_MOCK_DIR / "navi-mock-api" / "server.py")
    error_codes = {e["code"] for e in json.loads((CONTRACTS_DIR / "errors" / "error_catalog.json").read_text(encoding="utf-8"))["errors"]}
    assert len(yaml.safe_load((CONTRACTS_DIR / "api" / "openapi-v1.yaml").read_text(encoding="utf-8"))["paths"]) == 9

    server = srv_mod.create_server("127.0.0.1", 0)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{port}"
    dev_hdr = {"X-Device-Token": "dev-token-001"}
    auth_hdr = {**dev_hdr, "Authorization": "Bearer mock-access-token"}
    route_req = {"origin": {"lat": 10.7769, "lon": 106.7009}, "destination": {"lat": 10.8712, "lon": 106.7689}, "mode": "motorcycle", "alternates": 2}
    try:
        st, body, ms = _http_json(f"{base}/v1/route", "POST", dev_hdr, route_req)
        assert st == 200 and ms < 200.0 and len(body["routes"]) >= 2
        assert {"distance_m", "duration_s", "polyline6", "steps", "has_last_mile_walk", "last_mile_walk_m"}.issubset(body["routes"][0])

        st, body, _ = _http_json(f"{base}/v1/route", "POST", dev_hdr, {**route_req, "anti_442_tier": 3})
        assert st == 200 and body["routes"][0]["has_last_mile_walk"] is True and body["routes"][0]["steps"][-1]["maneuver_id"] == 15

        st, body, _ = _http_json(f"{base}/v1/route?scenario=442", "POST", dev_hdr, route_req)
        assert st == 400 and body["error_code"] == "ROUTE_NO_PATH" and body["upstream_code"] == 442 and body["fallback_offline"] is False
        st, body, ms = _http_json(f"{base}/v1/route?scenario=429", "POST", dev_hdr, route_req)
        assert st == 429 and body["error_code"] == "NET_RATE_LIMITED" and body["fallback_offline"] is True and body["retry_after_s"] >= 1 and ms < 200.0
        st, body, ms = _http_json(f"{base}/v1/route?scenario=503", "POST", dev_hdr, route_req)
        assert st == 503 and body["error_code"] == "NET_SERVER_ERROR" and body["fallback_offline"] is True and ms < 200.0

        st, body, _ = _http_json(f"{base}/v1/search?q=Hai+Duong&limit=5", "GET", dev_hdr)
        assert st == 200 and any(it.get("legacy_province_63") == "Hải Dương" for it in body["items"])
        st, body, _ = _http_json(f"{base}/v1/search?q=Duong+Hoang+Cam", "GET", dev_hdr)
        assert st == 200 and len(body["items"]) >= 1
        st, body, _ = _http_json(f"{base}/v1/packs/manifest", "GET", dev_hdr)
        assert st == 200 and len(body["packs"]) >= 3 and re.match(r"^[0-9a-f]{64}$", body["packs"][0]["sha256"])

        st, body, _ = _http_json(f"{base}/v1/auth/trial", "POST", dev_hdr, {"device_id": "device-vn-123456", "platform": "ios"})
        assert st == 200 and body["access_token"] and body["refresh_token"]
        st, body, _ = _http_json(f"{base}/v1/auth/refresh", "POST", dev_hdr, {"refresh_token": "mock-ref-device-v"})
        assert st == 200 and body["access_token"]
        st, body, _ = _http_json(f"{base}/v1/auth/refresh", "POST", dev_hdr, {"refresh_token": "expired"})
        assert st == 401 and body["error_code"] == "AUTH_SESSION_EXPIRED"

        st, _, _ = _http_json(f"{base}/v1/entitlements", "GET", dev_hdr)
        assert st == 401
        st, body, _ = _http_json(f"{base}/v1/entitlements", "GET", auth_hdr)
        assert st == 200 and body["tier"] in {"free", "trial", "pro"}
        st, _, _ = _http_json(f"{base}/v1/pins", "POST", auth_hdr, {"lat": 10.78, "lon": 106.7, "cam_type": 2, "heading_deg": 90})
        assert st == 201
        st, body, _ = _http_json(f"{base}/v1/speedcams/delta?since_ver=0", "GET", dev_hdr)
        assert st == 200 and re.match(r"^[0-9a-f]{64}$", body["sha256"])
        st, body, _ = _http_json(f"{base}/v1/config/device-overrides?model_id=xiaomi.band9&fw_ver=2.3.1", "GET", dev_hdr)
        assert st == 200 and re.match(r"^[0-9a-f]{64}$", body["sha256"])
        assert {"ROUTE_NO_PATH", "NET_RATE_LIMITED", "NET_SERVER_ERROR", "AUTH_SESSION_EXPIRED", "SEARCH_RATE_LIMITED"}.issubset(error_codes)
    finally:
        server.shutdown()
        server.server_close()


def test_sample_profiles_validate_against_frozen_schema() -> None:
    schema = json.loads((CONTRACTS_DIR / "profiles" / "device_profile.schema.json").read_text(encoding="utf-8"))
    validator = jsonschema.Draft202012Validator(schema)
    raw = (TRACES_DIR / "sample_profiles.json").read_bytes()
    assert b"\r\n" not in raw, "CRLF in sample_profiles.json"
    profiles = json.loads(raw.decode("utf-8"))
    expected = {"xiaomi.band9", "xiaomi.band9pro", "huawei.watch_fit5", "huawei.watch_gt5", "amazfit.bip6", "garmin.fr165"}
    assert {p["model_id"] for p in profiles} == expected
    for prof in profiles:
        validator.validate(prof)


def test_five_golden_traces_replay_100pct_across_all_profiles() -> None:
    rr = _load_module("navi_replay_runner", TRACES_DIR / "replay_runner.py")
    for fname in (
        "trace_01_hcm_alleys.jsonl", "trace_02_tunnel_overpass.jsonl", "trace_03_highway_150km_4h.jsonl",
        "trace_04_decree168_zalo_storm.jsonl", "trace_05_ble_drop_idle_8h.jsonl",
    ):
        fpath = TRACES_DIR / fname
        assert fpath.is_file() and b"\r\n" not in fpath.read_bytes()

    results = rr.run_all_traces()
    assert len(results) == 30 and not [r for r in results if not r["passed"]]
    by_key = {(r["trace_id"], r["model_id"]): r["metrics"] for r in results}

    m1 = by_key[("trace_01_hcm_alleys", "xiaomi.band9")]
    assert m1["zupt_clamped_count"] >= 1 and m1["premature_arrival_blocked"] is True and m1["final_state"] == "Arrived" and m1["walk_last_mile_seen"] is True and m1["bitmap_chunks_tx"] >= 2

    m2 = by_key[("trace_02_tunnel_overpass", "huawei.watch_fit5")]
    assert m2["baro_false_cam_suppressed"] >= 1 and 0 <= m2["offline_fallback_ms"] < 200 and m2["anti_black_screen_events"] >= 1 and m2["in_tunnel_flags_seen"] >= 1 and m2["vector_frames_tx"] >= 1

    m3 = by_key[("trace_03_highway_150km_4h", "xiaomi.band9pro")]
    assert m3["soak_ticks"] >= 14400 and m3["eco_freeze_map_packets"] == 0 and m3["detach_kept_navigating"] is True and 0 <= m3["resync_ms"] < 300 and m3["stale_trip_events_dropped"] >= 1 and m3["haptic_cooldown_suppressed"] >= 1

    m4 = by_key[("trace_04_decree168_zalo_storm", "huawei.watch_gt5")]
    assert m4["zalo_outgoing_blocked"] >= 2 and m4["zalo_incoming_emitted"] == 1 and 0 <= m4["zalo_call_latency_ms"] < 200 and m4["p0_preempted_p2"] is True
    assert m4["gmaps_preview_blocked"] >= 1 and m4["gmaps_opt_in_blocked"] >= 1 and m4["gmaps_active_accepted"] >= 1 and m4["decree168_wrong_heading_suppressed"] >= 1 and m4["odd_even_ban_flag_seen"] is True

    m5 = by_key[("trace_05_ble_drop_idle_8h", "xiaomi.band9")]
    assert m5["watchdog_5s_triggered"] is True and m5["watchdog_10s_haptic9_triggered"] is True and m5["reconnect_backoff_seq"] == [1, 2, 4, 8]
    assert m5["idle_8h_seconds"] >= 28800 and m5["idle_8h_tx_packets"] == 0 and m5["idle_8h_wakeups"] == 0 and m5["auto_yield_ble_triggered"] is True

    assert by_key[("trace_01_hcm_alleys", "amazfit.bip6")]["vector_frames_tx"] >= 1 and by_key[("trace_01_hcm_alleys", "amazfit.bip6")]["bitmap_chunks_tx"] == 0
    assert by_key[("trace_04_decree168_zalo_storm", "garmin.fr165")]["zalo_incoming_emitted"] == 1 and by_key[("trace_04_decree168_zalo_storm", "garmin.fr165")]["bitmap_chunks_tx"] == 0

    cli = subprocess.run([sys.executable, str(TRACES_DIR / "replay_runner.py"), "--all"], capture_output=True, text=True, check=False)
    assert cli.returncode == 0 and "30/30 PASS" in cli.stdout


def test_m0_u4_file_line_caps_and_lf_hygiene() -> None:
    caps = {
        SIM_MOCK_DIR / "navi-mock-phone" / "mock_phone.py": 250,
        SIM_MOCK_DIR / "navi-mock-core" / "SwiftStub" / "NaviCoreMockTypes.swift": 200,
        SIM_MOCK_DIR / "navi-mock-core" / "SwiftStub" / "NaviCoreMock.swift": 200,
        SIM_MOCK_DIR / "navi-mock-core" / "KotlinStub" / "NaviCoreMockTypes.kt": 200,
        SIM_MOCK_DIR / "navi-mock-core" / "KotlinStub" / "NaviCoreMock.kt": 200,
        SIM_MOCK_DIR / "navi-mock-api" / "server.py": 220,
        TRACES_DIR / "watch_sim.py": 250,
        TRACES_DIR / "replay_runner.py": 250,
        TRACES_DIR / "test_sim_mock_and_replay.py": 300,
        TRACES_DIR / "test_sim_mock_edge_cases.py": 300,
    }
    for path, limit in caps.items():
        assert path.is_file(), f"Missing {path.relative_to(REPO_ROOT)}"
        raw = path.read_bytes()
        assert b"\r\n" not in raw, f"CRLF detected in {path.relative_to(REPO_ROOT)}"
        lines = len(raw.decode("utf-8").splitlines())
        assert lines <= limit, f"{path.relative_to(REPO_ROOT)} has {lines} lines (max {limit})"
