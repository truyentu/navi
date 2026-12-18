"""Negative, boundary, and fail-closed edge-case tests for M0-U4 sim-mock & watch_sim."""

from __future__ import annotations

import importlib.util
import json
import sys
import threading
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
SIM_MOCK_DIR = REPO_ROOT / "sim-mock"
TRACES_DIR = Path(__file__).resolve().parent


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def test_mock_api_rejects_malformed_inputs_without_crashing() -> None:
    srv = _load("navi_mock_api_edge", SIM_MOCK_DIR / "navi-mock-api" / "server.py")
    hdr = {"X-Device-Token": "dev-edge-001"}
    auth = {**hdr, "Authorization": "Bearer valid-token"}

    assert srv.handle_request("GET", "/v1/packs/manifest", {})[0] == 401
    assert srv.handle_request("GET", "/v1/search?q=test&limit=abc", hdr)[0] == 400
    assert srv.handle_request("GET", "/v1/search?q=test&scenario=429", hdr)[0] == 429
    assert srv.handle_request("GET", "/v1/search?q=test&scenario=503", hdr)[0] == 503
    assert srv.handle_request("POST", "/v1/auth/refresh", hdr, json.dumps({"refresh_token": None}).encode())[0] == 401
    assert srv.handle_request("POST", "/v1/auth/trial", hdr, b"[1, 2, 3]")[0] == 400
    assert srv.handle_request("POST", "/v1/route", hdr, json.dumps({"origin": "bad", "destination": {"lat": 10.8, "lon": 106.7}, "mode": "motorcycle"}).encode())[0] == 400
    assert srv.handle_request("POST", "/v1/route", hdr, json.dumps({"origin": {"lat": 10.7, "lon": 106.7}, "destination": {"lat": 10.8, "lon": 106.7}, "mode": "airplane"}).encode())[0] == 400
    assert srv.handle_request("POST", "/v1/route", hdr, json.dumps({"origin": {"lat": 10.7, "lon": 106.7}, "destination": {"lat": 10.8, "lon": 106.7}, "mode": "motorcycle", "anti_442_tier": "bad"}).encode())[0] == 400
    assert srv.handle_request("POST", "/v1/pins", auth, json.dumps({"cam_type": 2}).encode())[0] == 400
    assert srv.handle_request("POST", "/v1/pins", auth, json.dumps({"lat": 10.7, "lon": 106.7, "cam_type": "x"}).encode())[0] == 400
    assert srv.handle_request("GET", "/v1/unknown", hdr)[0] == 404

    server = srv.create_server("127.0.0.1", 0)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/search?q=abc&limit=bad", headers=hdr, method="GET")
        try:
            urllib.request.urlopen(req, timeout=2.0)
            raise AssertionError("Expected HTTP 400")
        except urllib.error.HTTPError as err:
            assert err.code == 400 and json.loads(err.read().decode("utf-8"))["error_code"]
    finally:
        server.shutdown()
        server.server_close()


def test_replay_runner_fail_closed_invariants_and_boundaries() -> None:
    rr = _load("navi_replay_edge", TRACES_DIR / "replay_runner.py")
    profiles = {p["model_id"]: p for p in rr.load_profiles()}

    # 1. Zero-Spam Idle Silence violation
    res_idle = rr.replay_events([{"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "idle_window", "duration_s": 60, "spurious_tx": 1}], profiles["huawei.watch_fit5"])
    assert not res_idle["passed"] and any("Zero-Spam" in v for v in res_idle["violations"])

    # 2. GNSS after trip_end rejected (Zero-Spam Idle Silence)
    res_gnss_idle = rr.replay_events([
        {"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"},
        {"ts_ms": 1000, "kind": "gnss", "doppler_speed_mps": 5.0, "heading_deg": 0, "speed_limit_kph": 50, "maneuver_id": 1, "maneuver_dist_m": 200, "street": "A"},
    ], profiles["xiaomi.band9"])
    assert not res_gnss_idle["passed"] and any("Idle" in v for v in res_gnss_idle["violations"])

    # 3. map_drought <= 5000ms is valid no-op (not unknown event)
    res_short_drought = rr.replay_events([
        {"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"},
        {"ts_ms": 1000, "kind": "trip_start", "trip_id": 1},
        {"ts_ms": 2000, "kind": "map_drought", "drought_ms": 4000},
    ], profiles["huawei.watch_fit5"])
    assert res_short_drought["passed"] and res_short_drought["metrics"]["anti_black_screen_events"] == 0

    # 4. Forbidden bitmap on VECTOR_CANVAS, TEXT_ONLY, and oversized bitmap on MICRO_BITMAP_PARTIAL
    text_only = dict(profiles["garmin.fr165"], model_id="garmin.text_only", render={"tier": "TEXT_ONLY"})
    for prof in (profiles["huawei.watch_fit5"], text_only):
        res_bmp = rr.replay_events([{"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_start", "trip_id": 2}, {"ts_ms": 2000, "kind": "force_bitmap_on_watch", "bitmap_bytes": 1800}], prof)
        assert not res_bmp["passed"] and any("Forbidden 0x04" in v for v in res_bmp["violations"])
    res_big_bmp = rr.replay_events([{"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_start", "trip_id": 2}, {"ts_ms": 2000, "kind": "force_bitmap_on_watch", "bitmap_bytes": 3200}], profiles["xiaomi.band9"])
    assert not res_big_bmp["passed"] and any("max_png_bytes" in v for v in res_big_bmp["violations"])

    # 5. Latency budgets & negative latency rejected
    for ev in (
        {"ts_ms": 2000, "kind": "api_fault", "status_code": 503, "fallback_elapsed_ms": 250},
        {"ts_ms": 2000, "kind": "api_fault", "status_code": 503, "fallback_elapsed_ms": -5},
        {"ts_ms": 2000, "kind": "watch_event", "trip_id": 3, "event_type": 10, "resync_ms": 350},
        {"ts_ms": 2000, "kind": "zalo_notif", "app_id": 1, "call_id": 1, "caller": "A", "text": "Đến", "actions": ["Nghe", "Từ chối"], "uses_chronometer": False, "latency_ms": 210},
        {"ts_ms": 2000, "kind": "ble_drop", "silence_ms": 6000, "reconnect_backoff_s": [4, 2]},
    ):
        res = rr.replay_events([{"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_start", "trip_id": 3}, ev], profiles["huawei.watch_fit5"])
        assert not res["passed"], f"Expected fail-closed for {ev}"

    # 6. Non-monotonic ts_ms & Wear OS high ram_budget_kb clamping
    res_ts = rr.replay_events([{"ts_ms": 2000, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_end"}], profiles["huawei.watch_fit5"])
    assert not res_ts["passed"] and any("Non-monotonic" in v for v in res_ts["violations"])
    wearos = dict(profiles["amazfit.bip6"], model_id="wearos.watch7", vendor="wearos", ram_budget_kb=1048576)
    res_wear = rr.replay_events([{"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_start", "trip_id": 9}], wearos)
    assert res_wear["passed"]

    # 7. FLAT_INT32_ARRAY wire overflow caught cleanly
    tight_garmin = dict(profiles["garmin.fr165"], transport={**profiles["garmin.fr165"]["transport"], "max_msg_bytes": 64})
    sim = rr.VirtualWatchSim(tight_garmin)
    sim._emit({"msg_type": 0x03, "seq": 1, "flags": 1, "scale_cm_per_unit": 150, "origin_dx_m": 0, "origin_dy_m": 0, "route_pts": [(-20 + i, 20 - i) for i in range(30)], "side_segs": [], "pois": []})
    assert any("FLAT_INT32_ARRAY overflow" in v for v in sim.violations)

    # 8. Arrival Hysteresis resets dwell timer when leaving <25m radius
    gnss_base: dict[str, Any] = {"kind": "gnss", "accel_var": 0.01, "gyro_norm": 0.01, "heading_deg": 0, "speed_limit_kph": 30, "maneuver_id": 14, "maneuver_dist_m": 10, "street": "A"}
    res_hyst = rr.replay_events([
        {"ts_ms": 0, "kind": "trace_meta", "trace_id": "t"}, {"ts_ms": 1000, "kind": "trip_start", "trip_id": 5},
        {**gnss_base, "ts_ms": 2000, "doppler_speed_mps": 6.0, "accel_var": 0.4, "gyro_norm": 0.2, "dist_to_dest_m": 60},
        {**gnss_base, "ts_ms": 3000, "doppler_speed_mps": 0.2, "dist_to_dest_m": 10},
        {**gnss_base, "ts_ms": 4000, "doppler_speed_mps": 3.0, "accel_var": 0.3, "gyro_norm": 0.1, "dist_to_dest_m": 40},
        {**gnss_base, "ts_ms": 8000, "doppler_speed_mps": 0.2, "dist_to_dest_m": 10},
    ], profiles["xiaomi.band9"])
    assert res_hyst["passed"] and res_hyst["metrics"]["final_state"] == "Navigating"
