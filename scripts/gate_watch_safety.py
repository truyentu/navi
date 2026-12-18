"""WatchSafetyTokenScanGate: static crash/OOM/SDK-trap scanner for all 4 watch ecosystems."""

from __future__ import annotations

import json
import re
from pathlib import Path

JS_COMMENT_OR_STR_RE = re.compile(
    r"//[^\n]*|/\*[\s\S]*?\*/|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\""
)
ES6_SYNTAX_RE = re.compile(
    r"\b(?:let|const|class|async|await)\b|=>|`|\bfor\s*\([^)]*\bof\b"
)
NEG_MARGIN_RE = re.compile(r"margin(?:-[a-z]+)?\s*:\s*[^;{}]*?(?<=[\s:])-\d*\.?\d", re.IGNORECASE)
ON_INIT_RE = re.compile(r"\bonInit\s*(?::\s*function\s*)?\([^)]*\)\s*\{([^}]{0,1200})\}", re.DOTALL)
BAD_CAP_RE = re.compile(
    r"app_capability[\s\S]{0,80}(?:0x[fF]{4}_?[fF]{4}|u32::MAX|!\s*0u32|\b4294967295\b)"
)


def _strip_js_comments_and_strings(text: str) -> str:
    def _repl(match: re.Match[str]) -> str:
        tok = match.group(0)
        return "''" if tok[0] in {"'", '"'} else " "

    return JS_COMMENT_OR_STR_RE.sub(_repl, text)


def _parse_int_like(val: object) -> int | None:
    if isinstance(val, int) and not isinstance(val, bool):
        return val
    if isinstance(val, str) and val.strip().isdigit():
        return int(val.strip())
    return None


def _scan_huawei_lite(rel: str, text: str) -> list[str]:
    errs: list[str] = []
    low = rel.lower()
    name = Path(rel).name.lower()
    if name in {"config.json", "build-profile.json5", "app.json5"}:
        if "480*408" in text:
            errs.append(f"[WatchSafetyTokenScanGate] {rel} uses forbidden screenWindow '480*408' (must be '408*480')")
        if "compileSdkVersion" in text or "60101024" in text:
            errs.append(f"[WatchSafetyTokenScanGate] {rel} contains DevEco 6.x apiVersion token (Error 40/47)")
        if name == "config.json":
            try:
                data = json.loads(text)
            except json.JSONDecodeError:
                return errs + [f"[WatchSafetyTokenScanGate] {rel} is invalid JSON"]
            if not isinstance(data, dict):
                return errs + [f"[WatchSafetyTokenScanGate] {rel} root JSON must be an object"]
            app_obj = data.get("app") if isinstance(data.get("app"), dict) else {}
            api = app_obj.get("apiVersion") if isinstance(app_obj.get("apiVersion"), dict) else data.get("apiVersion")
            if isinstance(api, dict):
                for key in ("compatible", "target"):
                    num = _parse_int_like(api.get(key))
                    if num is not None and num > 6:
                        errs.append(f"[WatchSafetyTokenScanGate] {rel} apiVersion.{key}={num} > 6")
    elif low.endswith(".js"):
        code = _strip_js_comments_and_strings(text)
        if re.search(r"\bsendFile\s*\(", code):
            errs.append(f"[WatchSafetyTokenScanGate] {rel} calls forbidden sendFile() on Huawei Lite")
        if ES6_SYNTAX_RE.search(code):
            errs.append(f"[WatchSafetyTokenScanGate] {rel} uses ES6 syntax forbidden in JerryScript ES5.1")
        for m in ON_INIT_RE.finditer(code):
            if re.search(r"P2pClient\.ping\s*\(", m.group(1)):
                errs.append(f"[WatchSafetyTokenScanGate] {rel} calls synchronous P2pClient.ping() in onInit")
        for m in re.finditer(r"\bsetInterval\s*\([^,]+,\s*(\d+)\s*\)", code):
            if int(m.group(1)) < 200:
                errs.append(f"[WatchSafetyTokenScanGate] {rel} uses setInterval < 200ms ({m.group(1)}ms)")
    elif low.endswith((".css", ".hml")) and NEG_MARGIN_RE.search(text):
        errs.append(f"[WatchSafetyTokenScanGate] {rel} uses negative CSS margin unsupported on Huawei Lite")
    return errs


def _scan_xiaomi_vela(rel: str, text: str) -> list[str]:
    errs: list[str] = []
    low = rel.lower()
    is_tight_target = any(seg in low for seg in ("/capsule/", "/bandpro/", "/band-pro/"))
    if Path(rel).name.lower() in {"manifest.json", "manifest.tmpl.json"}:
        try:
            data = json.loads(text)
        except json.JSONDecodeError:
            return [f"[WatchSafetyTokenScanGate] {rel} is invalid JSON"]
        if not isinstance(data, dict):
            return [f"[WatchSafetyTokenScanGate] {rel} root JSON must be an object"]
        dtl = data.get("deviceTypeList")
        if dtl != ["watch"]:
            errs.append(f"[WatchSafetyTokenScanGate] {rel} deviceTypeList must be ['watch'], got {dtl!r}")
        perms = data.get("permissions")
        has_dev_info = isinstance(perms, list) and any(
            isinstance(p, dict) and p.get("name") == "hapjs.permission.DEVICE_INFO" for p in perms
        )
        if not has_dev_info:
            errs.append(f"[WatchSafetyTokenScanGate] {rel} missing required hapjs.permission.DEVICE_INFO")
        cfg_obj = data.get("config") if isinstance(data.get("config"), dict) else {}
        if is_tight_target and _parse_int_like(cfg_obj.get("designWidth")) == 466:
            errs.append(f"[WatchSafetyTokenScanGate] {rel} forbids designWidth 466 on capsule/bandpro")
    elif low.endswith((".js", ".ux")):
        has_watch_guard = bool(re.search(r"(?://|<!--)\s*if\s+true:\s*[^\n]*TARGET\s*===\s*['\"]WATCH['\"]", text))
        if (is_tight_target or ("/shared/" in low and not has_watch_guard)) and re.search(
            r"@system\.bluetooth\.ble|vibrator\.start\s*\(", text
        ):
            errs.append(f"[WatchSafetyTokenScanGate] {rel} uses Watch S5-only API without WATCH target guard")
        for m in ON_INIT_RE.finditer(text):
            if re.search(r"decodePng|decodeImage|\.png\b", m.group(1), re.IGNORECASE):
                errs.append(f"[WatchSafetyTokenScanGate] {rel} decodes PNG inside onInit (Vela Safe-Boot violation)")
    return errs


def _scan_amazfit_zeppos(rel: str, text: str) -> list[str]:
    errs: list[str] = []
    low = rel.lower()
    if Path(rel).name.lower() == "app.json":
        try:
            data = json.loads(text)
        except json.JSONDecodeError:
            return [f"[WatchSafetyTokenScanGate] {rel} is invalid JSON"]
        if isinstance(data, dict):
            runtime = data.get("runtime") if isinstance(data.get("runtime"), dict) else {}
            api = runtime.get("apiVersion") if isinstance(runtime.get("apiVersion"), dict) else {}
            min_ver = str(api.get("minVersion", ""))
            if re.match(r"^\d+\.\d+", min_ver):
                major, minor = (int(x) for x in min_ver.split(".")[:2])
                if (major, minor) > (4, 2):
                    errs.append(f"[WatchSafetyTokenScanGate] {rel} minVersion {min_ver} > 4.2")
    elif low.endswith(".js"):
        code = _strip_js_comments_and_strings(text)
        is_app_svc = any(seg in low for seg in ("/app-service/", "/app_service/", "app-service.js"))
        if is_app_svc and re.search(r"\bmst(?:Connect|StartScan|BuildProfile|WriteCharacteristic|ReadCharacteristic)\b", code):
            errs.append(f"[WatchSafetyTokenScanGate] {rel} uses mst* BLE API forbidden in Zepp AppService")
        if re.search(r"\bpauseDropWristScreenOff\s*\((?!\s*\{)", code):
            errs.append(f"[WatchSafetyTokenScanGate] {rel} pauseDropWristScreenOff() must receive object {{duration:...}}")
    return errs


def _scan_garmin_monkeyc(rel: str, text: str) -> list[str]:
    errs: list[str] = []
    if not rel.lower().endswith(".mc"):
        return errs
    code = _strip_js_comments_and_strings(text)
    if re.search(r"\bdrawPolyline\b", code):
        errs.append(f"[WatchSafetyTokenScanGate] {rel} uses non-existent dc.drawPolyline")
    if re.search(r"Attention\.backlight\s*\(", code) and not (
        "BacklightOnTooLongException" in code and re.search(r"\btry\b", code)
    ):
        errs.append(f"[WatchSafetyTokenScanGate] {rel} Attention.backlight() missing try/catch BacklightOnTooLongException")
    if re.search(r"\.gyro\b", code) and not re.search(r"\bhas\s*:gyro\b", code):
        errs.append(f"[WatchSafetyTokenScanGate] {rel} accesses .gyro without `has :gyro` guard (FR 165 lacks gyro)")
    if "venu3" in rel.lower() and re.search(r"\bKEY_MENU\b|\bKEY_MODE\b", code):
        errs.append(f"[WatchSafetyTokenScanGate] {rel} hard-maps locked Venu 3 middle button (CIQQA-3734)")
    return errs


def check_watch_safety_tokens(files: list[tuple[str, Path]]) -> list[str]:
    errors: list[str] = []
    for rel, path in files:
        if not rel.startswith(("watches/", "core-rust/ble-v2-cleanroom/", "adapters/xiaomi-")):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if rel.startswith("watches/huawei-lite-js/"):
            errors.extend(_scan_huawei_lite(rel, text))
        elif rel.startswith("watches/xiaomi-vela/"):
            errors.extend(_scan_xiaomi_vela(rel, text))
        elif rel.startswith(("core-rust/ble-v2-cleanroom/", "adapters/xiaomi-")):
            if BAD_CAP_RE.search(text):
                errors.append(f"[WatchSafetyTokenScanGate] {rel} sets app_capability to all-ones (Xiaomi SmartHub bug)")
        elif rel.startswith("watches/amazfit-zeppos/"):
            errors.extend(_scan_amazfit_zeppos(rel, text))
        elif rel.startswith("watches/garmin-monkeyc/"):
            errors.extend(_scan_garmin_monkeyc(rel, text))
    return errors
