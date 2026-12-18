"""Complete coverage for WatchSafetyTokenScanGate across all 4 watch ecosystems."""

from __future__ import annotations

from pathlib import Path

import pytest
from conftest import make_clean_repo, run_gate


@pytest.mark.parametrize(
    ("rel_path", "content", "should_fail"),
    [
        # Huawei Lite Wearable
        ("watches/huawei-lite-js/targets/entry-rect/config.json", '{"screenWindow":{"value":["480*408"]}}', True),
        ("watches/huawei-lite-js/targets/entry-rect/config.json", '{"app":{"apiVersion":{"compatible":7}}}', True),
        ("watches/huawei-lite-js/targets/entry-rect/config.json", '{"app":null,"apiVersion":{"target":60101024}}', True),
        ("watches/huawei-lite-js/build-profile.json5", '{"compileSdkVersion":"6.0.0"}', True),
        ("watches/huawei-lite-js/targets/entry-rect/config.json", '{"app":{"apiVersion":{"compatible":6,"target":6}}}', False),
        ("watches/huawei-lite-js/shared/generated/asset_config.json", '{"app":{"apiVersion":{"compatible":99}}}', False),
        ("watches/huawei-lite-js/shared/transport.js", "P2pClient.sendFile(path);\n", True),
        ("watches/huawei-lite-js/shared/es6.js", "const{a}=obj;\n", True),
        ("watches/huawei-lite-js/shared/comment_ok.js", "// let const => sendFile() only in comment\nvar x = 'const';\n", False),
        ("watches/huawei-lite-js/shared/boot.js", "export default { onInit() { P2pClient.ping(); } };\n", True),
        ("watches/huawei-lite-js/shared/timer.js", "setInterval(tick, 100);\n", True),
        ("watches/huawei-lite-js/shared/timer_ok.js", "setInterval(tick, 200);\n", False),
        ("watches/huawei-lite-js/shared/style.css", ".box { margin: 0 -8px; }\n", True),
        ("watches/huawei-lite-js/shared/style_nospace.css", ".box { margin-top:-10px; }\n", True),
        ("watches/huawei-lite-js/shared/page.hml", '<div style="margin-top: -.5px;"></div>\n', True),
        # Xiaomi Vela
        (
            "watches/xiaomi-vela/targets/capsule/manifest.json",
            '{"deviceTypeList":["band"],"permissions":[{"name":"hapjs.permission.DEVICE_INFO"}],"config":{"designWidth":192}}',
            True,
        ),
        (
            "watches/xiaomi-vela/targets/capsule/manifest.json",
            '{"deviceTypeList":["watch"],"permissions":[],"config":{"designWidth":192}}',
            True,
        ),
        (
            "watches/xiaomi-vela/targets/band-pro/manifest.json",
            '{"deviceTypeList":["watch"],"permissions":[{"name":"hapjs.permission.DEVICE_INFO"}],"config":{"designWidth":466}}',
            True,
        ),
        (
            "watches/xiaomi-vela/targets/capsule/manifest.json",
            '{"deviceTypeList":["watch"],"permissions":[{"name":"hapjs.permission.DEVICE_INFO"}],"config":{"designWidth":192}}',
            False,
        ),
        (
            "watches/xiaomi-vela/shared/generated/asset_manifest.json",
            '{"schema_version":"1.0.0","total_icons":22,"assets":[]}',
            False,
        ),
        (
            "watches/xiaomi-vela/targets/band-pro/manifest.tmpl.json",
            '{"deviceTypeList":["watch"],"permissions":[],"config":{"designWidth":466}}',
            True,
        ),
        ("watches/xiaomi-vela/targets/band-pro/haptic.js", "vibrator.start({duration:100});\n", True),
        ("watches/xiaomi-vela/shared/haptic.js", "vibrator.start({duration:100});\n", True),
        (
            "watches/xiaomi-vela/shared/haptic_guarded.js",
            "// if true: process.env.TARGET === 'WATCH'\nvibrator.start({duration:100});\n// endif\n",
            False,
        ),
        ("watches/xiaomi-vela/shared/boot.ux", "<script>export default { onInit() { decodePng('m0.png'); } }</script>\n", True),
        # BLE V2 app_capability
        ("core-rust/ble-v2-cleanroom/src/auth.rs", "let app_capability: u32 = 0xFFFF_FFFF;\n", True),
        ("core-rust/ble-v2-cleanroom/src/auth.rs", "let app_capability =\n    u32::MAX;\n", True),
        # Amazfit Zepp OS
        ("watches/amazfit-zeppos/app.json", '{"runtime":{"apiVersion":{"minVersion":"4.3"}}}', True),
        ("watches/amazfit-zeppos/app.json", '{"runtime":{"apiVersion":{"minVersion":"4.2"}}}', False),
        ("watches/amazfit-zeppos/shared/helper_app.json", '{"runtime":{"apiVersion":{"minVersion":"9.9"}}}', False),
        ("watches/amazfit-zeppos/app-service/bg.js", "mstConnect(addr);\n", True),
        ("watches/amazfit-zeppos/page/nav.js", "pauseDropWristScreenOff(true);\n", True),
        ("watches/amazfit-zeppos/page/nav.js", "pauseDropWristScreenOff(0);\n", True),
        ("watches/amazfit-zeppos/page/nav.js", "pauseDropWristScreenOff({ duration: 0 });\n", False),
        # Garmin Monkey C
        ("watches/garmin-monkeyc/source-standard/MapView.mc", "dc.drawPolyline(pts);\n", True),
        ("watches/garmin-monkeyc/source-standard/Wake.mc", "Attention.backlight(true);\n", True),
        (
            "watches/garmin-monkeyc/source-standard/WakeOk.mc",
            "try { Attention.backlight(true); } catch (e instanceof Attention.BacklightOnTooLongException) {}\n",
            False,
        ),
        ("watches/garmin-monkeyc/source-standard/Sensor.mc", "var g = info.gyro;\n", True),
        ("watches/garmin-monkeyc/source-standard/SensorOk.mc", "if (info has :gyro) { var g = info.gyro; }\n", False),
        ("watches/garmin-monkeyc/source-standard/Venu3Input.mc", "if (key == WatchUi.KEY_MENU) {}\n", True),
    ],
    ids=[
        "hw_480x408", "hw_compat_7", "hw_null_deveco6", "hw_build_profile_6", "hw_compat_6_ok", "hw_suffix_config_ok",
        "hw_sendfile", "hw_es6_destructure", "hw_es5_comment_ok", "hw_ping_oninit",
        "hw_interval_100", "hw_interval_200_ok", "hw_neg_margin_css", "hw_neg_margin_nospace", "hw_neg_margin_hml",
        "vela_band_dtl", "vela_missing_devinfo", "vela_bandpro_dw466", "vela_manifest_ok",
        "vela_asset_manifest_ok", "vela_manifest_tmpl_blocked",
        "vela_bandpro_vib", "vela_shared_unguarded_vib", "vela_shared_guarded_ok", "vela_png_oninit",
        "blev2_0xffff_ffff", "blev2_u32_max",
        "zepp_minver_43", "zepp_minver_42_ok", "zepp_suffix_app_ok", "zepp_mst_appservice", "zepp_pause_true",
        "zepp_pause_int", "zepp_pause_obj_ok",
        "garmin_polyline", "garmin_backlight_no_try", "garmin_backlight_ok",
        "garmin_gyro_unguarded", "garmin_gyro_ok", "garmin_venu3_keymenu",
    ],
)
def test_watch_safety_rules(tmp_path: Path, rel_path: str, content: str, should_fail: bool) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    target = repo / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    if should_fail:
        assert code != 0 and "WatchSafetyTokenScanGate" in report, report
    else:
        assert code == 0, report
