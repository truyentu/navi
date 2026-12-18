"""Manifest sealing, strict verification, and deterministic ZIP helpers for M08 SDK."""

from __future__ import annotations

import hashlib
import io
import os
import re
import zipfile
from pathlib import Path

IOS_TARGETS = ("aarch64-apple-ios", "aarch64-apple-ios-sim")
ANDROID_ABIS = (("aarch64-linux-android", "arm64-v8a"), ("armv7-linux-androideabi", "armeabi-v7a"))
EXPECTED_BINDING_FILES = {
    "swift": ("navi_core.swift", "navi_coreFFI.h", "navi_coreFFI.modulemap"),
    "kotlin": ("uniffi/navi_core/navi_core.kt",),
}
COMMON_CONTRACT_TOKENS = (
    "NaviCoreSession", "encodeUwpFrame", "decodeUwpFrame", "parseShareLink", "normalizeVnQuery",
    "setDeviceToken", "loadDeviceProfile", "mountOfflinePack", "planRoute", "startTrip", "stopTrip",
    "startFreeRide", "getTripSnapshot", "pushSensorSample", "pushIncomingCall", "setHapticSettings",
    "addPersonalPin", "checkRouteRegulations", "handleWatchBytes", "pollNextTxFrame", "ackTxFrame",
    "packVectorFrame", "packMicroBitmap", "bleV2StartAuth", "bleV2VerifyStep2Candidates",
    "bleV2BuildStep3", "bleV2EncryptFrame", "bleV2DecryptFrame", "bleV2ShouldYieldIdle",
)
NAVI_ERROR_VARIANTS = (
    "RouteNoPath", "NetServerError", "NetRateLimited", "NetTimeout", "NetTlsOrHttpError",
    "BleAuthKeyRejected", "BleAuthKeyMasked", "BleSessionHeldByCompanion", "BleQueueFull",
    "BleInstallPrepareTimeout", "WatchAppOutdated", "WatchMapRenderError", "InvalidUwpFrame",
    "InvalidDeviceProfile", "InvalidBleInput", "OfflinePackCorrupt", "AuthSessionExpired",
)
DETERMINISTIC_ZIP_TIME = (2026, 1, 1, 0, 0, 0)
_UDL_HDR_RE = re.compile(r"^#\s*udl_contract=contracts/uniffi/navi_core\.udl\s+sha256=([0-9a-f]{64})$")
_TARGET_HDR_RE = re.compile(r"^#\s*target\.([a-z0-9_]+)=(.+)$")
_WIN_DRIVE_RE = re.compile(r"^[A-Za-z]:")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def display_path(repo_root: Path, path: Path) -> str:
    try:
        return path.resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        return str(path)


def cargo_target_dir(repo_root: Path) -> Path:
    raw = os.environ.get("CARGO_TARGET_DIR", "").strip()
    if not raw:
        return (repo_root / "core-rust" / "target").resolve()
    p = Path(raw)
    return (p if p.is_absolute() else (repo_root / p)).resolve()


def expected_tokens_for_lang(lang: str) -> list[str]:
    if lang == "kotlin":
        kt_errs = [v[:-5] + "Exception" if v.endswith("Error") else v for v in NAVI_ERROR_VARIANTS]
        return list(COMMON_CONTRACT_TOKENS) + ["NaviException"] + kt_errs
    return list(COMMON_CONTRACT_TOKENS) + ["NaviError"] + list(NAVI_ERROR_VARIANTS)


def _deterministic_zip_info(arcname: str) -> zipfile.ZipInfo:
    info = zipfile.ZipInfo(filename=arcname, date_time=DETERMINISTIC_ZIP_TIME)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 3
    mode = 0o100755 if arcname.endswith((".so", ".dylib")) else 0o100644
    info.external_attr = mode << 16
    return info


def normalize_zip_bytes(src_zip: Path, require_suffix: str | None = None) -> bytes:
    """Repacks a generated JAR/ZIP with deterministic timestamps, permissions, and entry order."""
    out_buf = io.BytesIO()
    matched = False
    with zipfile.ZipFile(src_zip, "r") as zin, zipfile.ZipFile(out_buf, "w", compression=zipfile.ZIP_DEFLATED) as zout:
        for name in sorted(zin.namelist()):
            if name.endswith("/"):
                continue
            data = zin.read(name)
            if require_suffix and name.endswith(require_suffix) and len(data) > 0:
                matched = True
            zout.writestr(_deterministic_zip_info(name), data)
    if require_suffix and not matched:
        raise RuntimeError(f"Archive {src_zip.name} missing non-empty '{require_suffix}' entry")
    return out_buf.getvalue()


def pack_deterministic_zip(
    zip_path: Path,
    file_entries: list[tuple[Path, str]],
    mem_entries: list[tuple[str, bytes]] | None = None,
) -> None:
    """Creates a reproducible ZIP/AAR archive sorted by POSIX arcname with fixed ZipInfo metadata."""
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    combined: dict[str, bytes] = {}
    for arcname, data in (mem_entries or []):
        combined[arcname] = data
    for src, arcname in file_entries:
        combined[arcname] = src.read_bytes()
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for arcname in sorted(combined):
            zf.writestr(_deterministic_zip_info(arcname), combined[arcname])


def write_sha_manifest(
    repo_root: Path, sha_file: Path, host_triple: str, profile: str,
    ios_status: str, android_status: str, artifacts: list[Path],
) -> None:
    root_res = repo_root.resolve()
    udl_path = (root_res / "contracts" / "uniffi" / "navi_core.udl").resolve()
    entries = [udl_path] + sorted({p.resolve() for p in artifacts if p.resolve() != udl_path})
    lines = [
        "# navi2 Shared Rust Core SDK (M08) — Honest SHA-256 Checksum Manifest",
        f"# host_triple={host_triple} profile={profile} uniffi=0.33.0",
        f"# udl_contract=contracts/uniffi/navi_core.udl sha256={sha256_file(udl_path)}",
        "# target.host=BUILT",
        "# target.bindings_swift=BUILT",
        "# target.bindings_kotlin=BUILT",
        f"# target.ios_xcframework={ios_status}",
        f"# target.android_aar={android_status}",
    ] + [f"{sha256_file(p)}  {p.relative_to(root_res).as_posix()}" for p in entries]
    sha_file.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def _is_canonical_posix_rel(rel: str) -> bool:
    if not rel or "\\" in rel or rel.startswith("/") or "//" in rel or _WIN_DRIVE_RE.match(rel):
        return False
    parts = rel.split("/")
    return all(part not in ("", ".", "..") for part in parts)


def _verify_built_aar(aar_path: Path) -> bool:
    try:
        with zipfile.ZipFile(aar_path, "r") as zf:
            names = set(zf.namelist())
            if any(n.endswith(".kt") for n in names):
                return False
            req = {"AndroidManifest.xml", "classes.jar"} | {f"jni/{abi}/libnavi_core.so" for _, abi in ANDROID_ABIS}
            if not req.issubset(names) or any(zf.getinfo(r).file_size == 0 for r in req):
                return False
            with zipfile.ZipFile(io.BytesIO(zf.read("classes.jar")), "r") as jar:
                return any(info.filename.endswith(".class") and info.file_size > 0 for info in jar.infolist())
    except (OSError, zipfile.BadZipFile):
        return False


def _verify_built_xcfw(zip_path: Path) -> bool:
    try:
        with zipfile.ZipFile(zip_path, "r") as zf:
            infos = {i.filename: i.file_size for i in zf.infolist()}
            if infos.get("NaviCore.xcframework/Info.plist", 0) == 0:
                return False
            libs = [k for k, sz in infos.items() if k.startswith("NaviCore.xcframework/") and k.endswith(".a") and sz > 0]
            return len(libs) >= len(IOS_TARGETS)
    except (OSError, zipfile.BadZipFile):
        return False


def verify_sha_manifest(repo_root: Path, sha_file: Path) -> int:
    if not sha_file.is_file():
        print(f"[FAIL] Missing checksum file: {sha_file}")
        return 1
    seen_paths: set[str] = set()
    target_statuses: dict[str, str] = {}
    root_res, header_udl_sha, actual_udl_sha = repo_root.resolve(), None, None

    for lineno, line in enumerate(sha_file.read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        if line.startswith("#"):
            if (m := _UDL_HDR_RE.match(line.strip())):
                if header_udl_sha is not None:
                    print(f"[FAIL] Duplicate udl_contract header on line {lineno}")
                    return 1
                header_udl_sha = m.group(1)
            elif (tm := _TARGET_HDR_RE.match(line.strip())):
                tkey = tm.group(1)
                if tkey in target_statuses:
                    print(f"[FAIL] Duplicate target.{tkey} header on line {lineno}")
                    return 1
                target_statuses[tkey] = tm.group(2).strip()
            continue
        if "  " not in line:
            print(f"[FAIL] Malformed checksum line {lineno}: {line}")
            return 1
        digest, rel = line.split("  ", 1)
        if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest) or not _is_canonical_posix_rel(rel):
            print(f"[FAIL] Invalid digest or non-canonical/non-POSIX path on line {lineno}: {rel}")
            return 1
        target = (root_res / rel).resolve()
        if not target.is_relative_to(root_res):
            print(f"[FAIL] Escaping path on line {lineno}: {rel}")
            return 1
        canon = target.relative_to(root_res).as_posix()
        if canon != rel or canon in seen_paths:
            print(f"[FAIL] Duplicate or non-canonical path on line {lineno}: {rel}")
            return 1
        if not target.is_file() or target.stat().st_size == 0 or sha256_file(target) != digest:
            print(f"[FAIL] Missing, empty, or SHA-256 mismatch for sealed artifact: {rel}")
            return 1
        seen_paths.add(canon)
        if canon == "contracts/uniffi/navi_core.udl":
            actual_udl_sha = digest

    if not header_udl_sha or not actual_udl_sha or header_udl_sha != actual_udl_sha:
        print("[FAIL] Missing or mismatched # udl_contract sha256 header vs sealed UDL digest")
        return 1
    req_checks = (
        any("/host/" in p and p.endswith((".dll", ".dylib", ".so")) for p in seen_paths),
        any(p.endswith("/swift/navi_core.swift") for p in seen_paths),
        any(p.endswith("/swift/navi_coreFFI.h") for p in seen_paths),
        any(p.endswith("/swift/navi_coreFFI.modulemap") for p in seen_paths),
        any(p.endswith("/uniffi/navi_core/navi_core.kt") for p in seen_paths),
        target_statuses.get("host") == "BUILT",
        target_statuses.get("bindings_swift") == "BUILT",
        target_statuses.get("bindings_kotlin") == "BUILT",
        "ios_xcframework" in target_statuses and "android_aar" in target_statuses,
    )
    if not all(req_checks):
        print("[FAIL] Manifest incomplete (requires host cdylib, Swift .swift/.h/.modulemap, Kotlin .kt, and target headers)")
        return 1
    ios_zips = [p for p in seen_paths if p.endswith("/NaviCore.xcframework.zip")]
    aar_files = [p for p in seen_paths if p.endswith("/navi-core.aar")]
    if target_statuses["ios_xcframework"] == "BUILT":
        if len(ios_zips) != 1 or not _verify_built_xcfw(root_res / ios_zips[0]):
            print("[FAIL] target.ios_xcframework=BUILT requires a valid sealed NaviCore.xcframework.zip")
            return 1
    elif ios_zips:
        print("[FAIL] Sealed NaviCore.xcframework.zip present while target.ios_xcframework != BUILT")
        return 1
    if target_statuses["android_aar"] == "BUILT":
        if len(aar_files) != 1 or not _verify_built_aar(root_res / aar_files[0]):
            print("[FAIL] target.android_aar=BUILT requires a valid sealed navi-core.aar with classes.jar + 2 ABI .so")
            return 1
    elif aar_files:
        print("[FAIL] Sealed navi-core.aar present while target.android_aar != BUILT")
        return 1
    print(f"[PASS] Verified {len(seen_paths)} sealed SDK file(s) in {display_path(repo_root, sha_file)}")
    return 0
