"""Cross-contract integrity tests for OpenAPI, UniFFI UDL, DeviceProfile, and Design Tokens."""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

import jsonschema
import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
CONTRACTS_DIR = REPO_ROOT / "contracts"
if str(REPO_ROOT / "scripts") not in sys.path:
    sys.path.insert(0, str(REPO_ROOT / "scripts"))

import gate_watch_safety  # noqa: E402


def _collect_refs(node: object) -> list[str]:
    refs: list[str] = []
    if isinstance(node, dict):
        if "$ref" in node and isinstance(node["$ref"], str):
            refs.append(node["$ref"])
        for v in node.values():
            refs.extend(_collect_refs(v))
    elif isinstance(node, list):
        for item in node:
            refs.extend(_collect_refs(item))
    return refs


def _resolve_pointer(doc: dict, ref: str) -> object:
    assert ref.startswith("#/"), f"Non-local $ref not allowed in frozen contract: {ref}"
    cur: object = doc
    for part in ref[2:].split("/"):
        assert isinstance(cur, dict) and part in cur, f"Unresolved $ref: {ref}"
        cur = cur[part]
    return cur


def test_device_profile_schema_all_anchors_and_negative_cases() -> None:
    schema = json.loads((CONTRACTS_DIR / "profiles" / "device_profile.schema.json").read_text(encoding="utf-8"))
    jsonschema.Draft202012Validator.check_schema(schema)
    validator = jsonschema.Draft202012Validator(schema)

    anchors = [
        {
            "model_id": "xiaomi.band9", "vendor": "xiaomi_vela", "archetype": "CAPSULE",
            "resolution": [192, 490], "corner_radius_px": 0, "min_map_app_ver": "1.0.0",
            "pinned_rpk_sha256": "a" * 64,
            "transport": {"max_msg_bytes": 940, "ble_chunk_bytes": 244, "force_unlock_ms": 800, "ack_window": 4},
            "render": {"tier": "MICRO_BITMAP_PARTIAL", "partial_viewport_portrait": [176, 200],
                       "partial_viewport_landscape": [148, 172], "max_png_bytes": 2500,
                       "long_straight_freeze_m": 800, "active_map_refresh_s": 4},
            "power": {"default_sleep_mode": "TRUE_BLACK_OLED", "keep_screen_on": True, "accel_wake_interval_ms": 200},
            "haptic": {"driver": "SETTIMEOUT_EMULATION"},
            "quirks": {"single_ble_session_conflict_mifitness": True, "cn_fw_ascii_fallback_opt": True},
        },
        {
            "model_id": "xiaomi.band9pro", "vendor": "xiaomi_vela", "archetype": "RECT_NARROW",
            "resolution": [336, 480], "corner_radius_px": 48, "dpr": 2.1, "ram_budget_kb": 16384,
            "supported_platforms": ["ios", "android"], "min_map_app_ver": "1.0.0", "artifact_target": "band-pro",
            "transport": {"max_msg_bytes": 940, "ble_chunk_bytes": 244, "force_unlock_ms": 800},
            "render": {"tier": "MICRO_BITMAP_PARTIAL", "partial_viewport_portrait": [200, 200], "max_png_bytes": 2500},
            "power": {"default_sleep_mode": "AUTO_ECO", "keep_screen_on": True},
            "haptic": {"driver": "SETTIMEOUT_EMULATION"},
            "quirks": {"single_ble_session_conflict_mifitness": True, "ios_ble_v2_supported": True},
        },
        {
            "model_id": "xiaomi.band8pro", "vendor": "xiaomi_vela", "archetype": "RECT_NARROW",
            "resolution": [336, 480], "corner_radius_px": 48, "supported_platforms": ["android"],
            "min_map_app_ver": "1.0.0",
            "transport": {"max_msg_bytes": 940, "force_unlock_ms": 800},
            "render": {"tier": "MICRO_BITMAP_PARTIAL"},
            "power": {"default_sleep_mode": "AUTO_ECO", "keep_screen_on": True},
            "haptic": {"driver": "SETTIMEOUT_EMULATION"},
            "quirks": {"ios_ble_v2_supported": False},
        },
        {
            "model_id": "huawei.watch_fit5", "vendor": "huawei_lite", "archetype": "RECT",
            "resolution": [408, 480], "corner_radius_px": 68, "min_map_app_ver": "1.0.0",
            "transport": {"max_msg_bytes": 1024, "force_unlock_ms": 1500, "encoding": "BASE64_WRAP"},
            "render": {"tier": "VECTOR_CANVAS", "max_vector_pts": 45, "vector_refresh_hz": 1},
            "power": {"default_sleep_mode": "AUTO_ECO", "keep_screen_on": True},
            "haptic": {"driver": "SETTIMEOUT_EMULATION"},
            "quirks": {"screen_window": "408*480", "huawei_lite_es5_only": True},
        },
        {
            "model_id": "amazfit.bip6", "vendor": "amazfit_zeppos", "archetype": "RECT",
            "resolution": [390, 450], "corner_radius_px": 86, "min_map_app_ver": "1.0.0",
            "transport": {"max_msg_bytes": 512, "force_unlock_ms": 300, "encoding": "RAW_BINARY"},
            "render": {"tier": "VECTOR_CANVAS", "max_vector_pts": 60, "vector_refresh_hz": 1},
            "power": {"default_sleep_mode": "TRUE_BLACK_OLED", "keep_screen_on": True, "zepp_drop_wrist_duration_ms": 0},
            "haptic": {"driver": "HW_SEQUENCE"},
            "quirks": {},
        },
        {
            "model_id": "garmin.fr165", "vendor": "garmin_ciq", "archetype": "ROUND",
            "resolution": [390, 390], "corner_radius_px": 0, "ram_budget_kb": 768, "min_map_app_ver": "1.0.0",
            "transport": {"max_msg_bytes": 512, "force_unlock_ms": 500, "encoding": "FLAT_INT32_ARRAY"},
            "render": {"tier": "VECTOR_CANVAS", "max_vector_pts": 40, "vector_refresh_hz": 1},
            "power": {"default_sleep_mode": "DIM_SLEEP", "keep_screen_on": False, "backlight_timeout_s": 60},
            "haptic": {"driver": "HW_SEQUENCE"},
            "quirks": {"has_gyro": False},
        },
    ]
    for prof in anchors:
        validator.validate(prof)

    negatives = [
        dict(anchors[0], vendor="unknown_watch"),
        dict(anchors[0], resolution=[192]),
        dict(anchors[0], unknown_top_key=True),
        dict(anchors[3], render={"tier": "VECTOR_CANVAS", "max_vector_pts": 91}),
        dict(anchors[3], quirks={"screen_window": "480*408"}),
    ]
    for bad in negatives:
        with pytest.raises(jsonschema.ValidationError):
            validator.validate(bad)


def test_openapi_v1_valid_refs_steps_442_and_security() -> None:
    doc = yaml.safe_load((CONTRACTS_DIR / "api" / "openapi-v1.yaml").read_text(encoding="utf-8"))
    assert str(doc["openapi"]).startswith("3.1.")
    for ref in _collect_refs(doc):
        _resolve_pointer(doc, ref)

    paths = doc["paths"]
    for req_path in (
        "/v1/route", "/v1/search", "/v1/packs/manifest",
        "/v1/auth/trial", "/v1/auth/refresh", "/v1/entitlements",
        "/v1/pins", "/v1/speedcams/delta", "/v1/config/device-overrides",
    ):
        assert req_path in paths, f"Missing OpenAPI path: {req_path}"

    schemas = doc["components"]["schemas"]
    assert "bearerAuth" in doc["components"]["securitySchemes"]
    assert "deviceToken" in doc["components"]["securitySchemes"]
    route_item_props = schemas["RouteResponse"]["properties"]["routes"]["items"]["properties"]
    assert {"polyline6", "steps", "has_last_mile_walk", "last_mile_walk_m"}.issubset(route_item_props)
    assert "upstream_code" in schemas["ApiError"]["properties"]
    assert schemas["PinRequest"]["properties"]["cam_type"]["maximum"] == 4
    assert "heading_deg" in schemas["PinRequest"]["properties"]
    assert "null" in schemas["EntitlementResponse"]["properties"]["active_until"]["type"]
    assert "null" in schemas["AuthTokenResponse"]["properties"]["trial_expires_at"]["type"]


def test_uniffi_udl_boundary_methods_throws_and_clean_syntax() -> None:
    text = (CONTRACTS_DIR / "uniffi" / "navi_core.udl").read_text(encoding="utf-8")
    assert "namespace navi_core" in text
    assert not re.search(r",\s*\}\s*;", text), "Trailing comma before enum close in navi_core.udl"
    for required in (
        "dictionary SessionConfig",
        "dictionary WatchAction",
        "dictionary RouteStep",
        "f64 snapped_lat;",
        "u8 zone_flags;",
        "constructor(SessionConfig config);",
        "WatchAction? handle_watch_bytes(bytes raw_frame);",
        "plan_route", "push_sensor_sample", "push_incoming_call", "mount_offline_pack",
        "encode_uwp_frame", "decode_uwp_frame", "poll_next_tx_frame",
        "pack_vector_frame", "pack_micro_bitmap",
        "check_route_regulations", "parse_share_link",
    ):
        assert required in text, f"Missing UDL contract item: {required}"
    assert re.search(r"\[Throws=NaviError\]\s+bytes\s+ble_v2_start_auth\(", text)
    assert re.search(r"\[Throws=NaviError\]\s+BleV2Step2Verification\s+ble_v2_verify_step2_candidates\(", text)


def test_design_tokens_build_assets_determinism_es5_and_path_guard(tmp_path: Path) -> None:
    tok = json.loads((CONTRACTS_DIR / "design-tokens" / "tokens.json").read_text(encoding="utf-8"))
    script = CONTRACTS_DIR / "design-tokens" / "build-assets.mjs"
    assert set(tok["archetypes"].keys()) == {"ROUND", "RECT", "CAPSULE", "LANDSCAPE_MOUNT"}
    assert tok["rotations_deg"] == [0, 90, 180, 270]
    assert tok["typography"]["clock_px"]["default"] >= 24
    assert len(tok["icons"]["maneuver"]) == 16 and len(tok["icons"]["alert"]) == 6

    chk = subprocess.run(["node", str(script), "--check"], capture_output=True, text=True, check=False)
    assert chk.returncode == 0 and '"total_icons":22' in chk.stdout

    out1, out2 = tmp_path / "run1", tmp_path / "run2"
    r1 = subprocess.run(["node", str(script), "--out-dir", str(out1)], capture_output=True, text=True, check=False)
    r2 = subprocess.run(["node", str(script), "--out-dir", str(out2)], capture_output=True, text=True, check=False)
    assert r1.returncode == 0 and r2.returncode == 0
    assert "OneDrive" not in r1.stdout and "Users" not in r1.stdout

    es5_text = (out1 / "tokens_es5.js").read_text(encoding="utf-8")
    assert not gate_watch_safety.ES6_SYNTAX_RE.search(gate_watch_safety._strip_js_comments_and_strings(es5_text))
    for rel in ("tokens_es5.js", "tokens_arkts.ets", "tokens_monkeyc.mc", "asset_manifest.json"):
        assert (out1 / rel).read_bytes() == (out2 / rel).read_bytes()
    assert len(list((out1 / "icons-svg").glob("*.svg"))) == 22

    bad_in_contracts = subprocess.run(
        ["node", str(script), "--out-dir", str(CONTRACTS_DIR / "generated")],
        capture_output=True, text=True, check=False,
    )
    assert bad_in_contracts.returncode != 0
    bad_flag = subprocess.run(["node", str(script), "--out-dir", "--check"], capture_output=True, text=True, check=False)
    assert bad_flag.returncode != 0
