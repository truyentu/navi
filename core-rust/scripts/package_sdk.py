"""Honest UniFFI SDK packager for navi2 Shared Rust Core (M08).
Always builds host lib + Swift/Kotlin bindings + C-ABI check; builds XCFramework/AAR only when full toolchains exist.
Never fabricates empty/unusable mobile binaries; seals real digests in `CORE_SDK_SHA256.txt`.
"""

from __future__ import annotations

import argparse
import ctypes
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from sdk_manifest import (  # noqa: E402
    ANDROID_ABIS,
    EXPECTED_BINDING_FILES,
    IOS_TARGETS,
    cargo_target_dir,
    display_path,
    expected_tokens_for_lang,
    normalize_zip_bytes,
    pack_deterministic_zip,
    verify_sha_manifest as _verify_sha_manifest,
    write_sha_manifest,
)

ANDROID_MANIFEST_XML = (
    b'<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="vn.navi.core" />\n'
)


def _run(cmd: list[str], cwd: Path, check: bool = True) -> subprocess.CompletedProcess[str]:
    env = {
        **os.environ,
        "CARGO_PROFILE_DEV_DEBUG": os.environ.get("CARGO_PROFILE_DEV_DEBUG", "0"),
        "CARGO_INCREMENTAL": os.environ.get("CARGO_INCREMENTAL", "0"),
    }
    proc = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, check=False)
    if check and proc.returncode != 0:
        raise RuntimeError(f"Command failed ({proc.returncode}): {' '.join(cmd)}\n{(proc.stderr or proc.stdout).strip()}")
    return proc


def _rustc_host_triple(repo_root: Path) -> str:
    for line in _run(["rustc", "-vV"], cwd=repo_root).stdout.splitlines():
        if line.startswith("host:"):
            return line.split(":", 1)[1].strip()
    return sys.platform


def _installed_rust_targets(repo_root: Path) -> set[str]:
    if shutil.which("rustup") is None:
        return set()
    proc = _run(["rustup", "target", "list", "--installed"], cwd=repo_root, check=False)
    return {ln.strip() for ln in proc.stdout.splitlines() if ln.strip()} if proc.returncode == 0 else set()


def _ios_missing(installed: set[str]) -> list[str]:
    missing: list[str] = []
    if sys.platform != "darwin":
        missing.append("macOS/darwin")
    if shutil.which("xcodebuild") is None:
        missing.append("xcodebuild")
    missing.extend(t for t in IOS_TARGETS if t not in installed)
    return missing


def _android_missing(installed: set[str]) -> list[str]:
    ndk = os.environ.get("ANDROID_NDK_HOME") or os.environ.get("ANDROID_NDK_ROOT")
    jna = os.environ.get("JNA_JAR") or os.environ.get("ANDROID_JNA_JAR")
    missing: list[str] = []
    if shutil.which("cargo-ndk") is None:
        missing.append("cargo-ndk")
    if not ndk or not Path(ndk).is_dir():
        missing.append("ANDROID_NDK_HOME")
    if shutil.which("kotlinc") is None:
        missing.append("kotlinc")
    if shutil.which("java") is None:
        missing.append("JDK(java)")
    if not jna or not Path(jna).is_file():
        missing.append("JNA_JAR")
    missing.extend(t for t, _ in ANDROID_ABIS if t not in installed)
    return missing


def _verify_host_cdylib_abi(cdylib_path: Path, ffi_header: Path) -> None:
    syms = sorted(set(re.findall(r"\b(?:uniffi_navi_core_\w+|ffi_navi_core_\w+)\b", ffi_header.read_text(encoding="utf-8"))))
    if not syms:
        raise RuntimeError(f"No UniFFI C-ABI symbols found in {ffi_header}")
    dll = ctypes.CDLL(str(cdylib_path.resolve()))
    if (missing := [s for s in syms if not hasattr(dll, s)]):
        raise RuntimeError(f"Host cdylib missing {len(missing)} UniFFI C-ABI symbol(s): {missing[:5]}")
    ver_fn = dll.ffi_navi_core_uniffi_contract_version
    ver_fn.restype = ctypes.c_uint32
    if int(ver_fn()) <= 0:
        raise RuntimeError("Host cdylib returned invalid UniFFI contract version <= 0")


def _build_host_and_bindings(repo_root: Path, out_dir: Path, profile: str, jobs: int) -> tuple[list[Path], Path]:
    manifest = repo_root / "core-rust" / "Cargo.toml"
    udl_path = repo_root / "contracts" / "uniffi" / "navi_core.udl"
    target_dir = cargo_target_dir(repo_root)
    rel_flag = ["--release"] if profile == "release" else []
    _run(["cargo", "build", "--manifest-path", str(manifest), "-p", "uniffi-sdk-producer", "-j", str(jobs)] + rel_flag, cwd=repo_root)

    profile_dir = target_dir / profile
    cdylib_name = "navi_core.dll" if sys.platform == "win32" else ("libnavi_core.dylib" if sys.platform == "darwin" else "libnavi_core.so")
    cdylib_src = profile_dir / cdylib_name
    if not cdylib_src.is_file() or cdylib_src.stat().st_size == 0:
        raise RuntimeError(f"Expected host cdylib missing or empty: {cdylib_src.name}")

    host_dir = out_dir / "host"
    host_dir.mkdir(parents=True, exist_ok=True)
    dst_cdylib = host_dir / cdylib_src.name
    shutil.copy2(cdylib_src, dst_cdylib)
    artifacts: list[Path] = [dst_cdylib]
    for static_name in ("libnavi_core.a", "navi_core.lib"):
        static_src = profile_dir / static_name
        if static_src.is_file() and static_src.stat().st_size > 0:
            dst_static = host_dir / static_name
            shutil.copy2(static_src, dst_static)
            artifacts.append(dst_static)
            break

    _run([
        "cargo", "build", "--manifest-path", str(manifest), "-p", "uniffi-sdk-producer",
        "--features", "bindgen-cli", "--bin", "uniffi-bindgen", "-j", str(jobs),
    ], cwd=repo_root)
    bindgen_exe = target_dir / "debug" / ("uniffi-bindgen.exe" if sys.platform == "win32" else "uniffi-bindgen")
    if not bindgen_exe.is_file():
        raise RuntimeError(f"Expected uniffi-bindgen binary missing: {bindgen_exe}")

    for lang, expected_rels in EXPECTED_BINDING_FILES.items():
        lang_dir = out_dir / "bindings" / lang
        lang_dir.mkdir(parents=True, exist_ok=True)
        _run([
            str(bindgen_exe), "generate", "--language", lang, "--crate", "navi_core",
            "--udl", str(udl_path), "--no-format", "--out-dir", str(lang_dir), str(cdylib_src),
        ], cwd=repo_root)
        generated = [lang_dir / rel for rel in expected_rels]
        if (missing_files := [rel for rel, p in zip(expected_rels, generated) if not p.is_file() or p.stat().st_size == 0]):
            raise RuntimeError(f"uniffi-bindgen missing expected {lang} file(s): {missing_files}")
        joined = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in generated)
        if (missing_toks := [tok for tok in expected_tokens_for_lang(lang) if tok not in joined]):
            raise RuntimeError(f"Generated {lang} bindings missing contract symbols: {missing_toks}")
        artifacts.extend(generated)

    _verify_host_cdylib_abi(dst_cdylib, out_dir / "bindings" / "swift" / "navi_coreFFI.h")
    return artifacts, dst_cdylib


def _build_ios_xcframework(repo_root: Path, out_dir: Path, profile: str, jobs: int, installed: set[str]) -> tuple[str, list[Path]]:
    if (missing := _ios_missing(installed)):
        return f"PENDING_CI_MACOS15 (missing: {', '.join(missing)})", []
    manifest, target_dir = repo_root / "core-rust" / "Cargo.toml", cargo_target_dir(repo_root)
    rel_flag = ["--release"] if profile == "release" else []
    for target in IOS_TARGETS:
        _run(["cargo", "build", "--manifest-path", str(manifest), "-p", "uniffi-sdk-producer", "--target", target, "-j", str(jobs)] + rel_flag, cwd=repo_root)
        lib_a = target_dir / target / profile / "libnavi_core.a"
        if not lib_a.is_file() or lib_a.stat().st_size == 0:
            raise RuntimeError(f"Expected iOS static library missing or empty: {lib_a}")

    ios_dir, swift_dir = out_dir / "ios", out_dir / "bindings" / "swift"
    headers_dir = ios_dir / "headers"
    if headers_dir.exists():
        shutil.rmtree(headers_dir)
    headers_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(swift_dir / "navi_coreFFI.h", headers_dir / "navi_coreFFI.h")
    shutil.copy2(swift_dir / "navi_coreFFI.modulemap", headers_dir / "module.modulemap")

    xcfw_path = ios_dir / "NaviCore.xcframework"
    if xcfw_path.exists():
        shutil.rmtree(xcfw_path)
    xc_cmd = ["xcodebuild", "-create-xcframework"]
    for target in IOS_TARGETS:
        xc_cmd.extend(["-library", str(target_dir / target / profile / "libnavi_core.a"), "-headers", str(headers_dir)])
    _run(xc_cmd + ["-output", str(xcfw_path)], cwd=repo_root)

    zip_path = ios_dir / "NaviCore.xcframework.zip"
    entries = [(p, p.relative_to(ios_dir).as_posix()) for p in sorted(xcfw_path.rglob("*")) if p.is_file()]
    if not (xcfw_path / "Info.plist").is_file() or sum(1 for p, _ in entries if p.suffix == ".a" and p.stat().st_size > 0) < len(IOS_TARGETS):
        raise RuntimeError(f"xcodebuild produced incomplete NaviCore.xcframework at {xcfw_path}")
    pack_deterministic_zip(zip_path, entries)
    return "BUILT", [zip_path]


def _build_android_aar(repo_root: Path, out_dir: Path, profile: str, jobs: int, installed: set[str]) -> tuple[str, list[Path]]:
    if (missing := _android_missing(installed)):
        return f"PENDING_ANDROID_NDK (missing: {', '.join(missing)})", []
    manifest, android_dir = repo_root / "core-rust" / "Cargo.toml", out_dir / "android"
    jni_dir = android_dir / "jni"
    if jni_dir.exists():
        shutil.rmtree(jni_dir)
    jni_dir.mkdir(parents=True, exist_ok=True)

    cmd = ["cargo", "ndk", "-o", str(jni_dir)] + [x for _, abi in ANDROID_ABIS for x in ("-t", abi)]
    cmd += ["build", "--manifest-path", str(manifest), "-p", "uniffi-sdk-producer", "-j", str(jobs)] + (["--release"] if profile == "release" else [])
    _run(cmd, cwd=repo_root)

    expected_sos = [jni_dir / abi / "libnavi_core.so" for _, abi in ANDROID_ABIS]
    if (bad := [p for p in expected_sos if not p.is_file() or p.stat().st_size == 0]):
        raise RuntimeError(f"cargo-ndk missing or empty Android .so: {[p.as_posix() for p in bad]}")

    kt_src = out_dir / "bindings" / "kotlin" / EXPECTED_BINDING_FILES["kotlin"][0]
    jna_jar = os.environ.get("JNA_JAR") or os.environ.get("ANDROID_JNA_JAR") or ""
    with tempfile.TemporaryDirectory(prefix="navi_aar_jar_") as tmp_dir:
        raw_classes_jar = Path(tmp_dir) / "classes.jar"
        _run(["kotlinc", "-cp", jna_jar, "-jvm-target", "11", str(kt_src), "-d", str(raw_classes_jar)], cwd=repo_root)
        if not raw_classes_jar.is_file() or raw_classes_jar.stat().st_size == 0:
            raise RuntimeError(f"kotlinc failed to produce non-empty classes.jar: {raw_classes_jar}")
        classes_jar_bytes = normalize_zip_bytes(raw_classes_jar, require_suffix=".class")

    aar_path = android_dir / "navi-core.aar"
    so_entries = [(so, f"jni/{so.relative_to(jni_dir).as_posix()}") for so in sorted(expected_sos)]
    mem_entries = [
        ("AndroidManifest.xml", ANDROID_MANIFEST_XML),
        ("classes.jar", classes_jar_bytes),
    ]
    pack_deterministic_zip(aar_path, so_entries, mem_entries)
    return "BUILT", [aar_path]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Package navi2 UniFFI Core SDK honestly.")
    parser.add_argument("--profile", choices=("release", "debug"), default="release")
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--sha-file", type=Path, default=None)
    parser.add_argument("--targets", choices=("auto", "host", "ios", "android", "all"), default="auto")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    out_dir = (args.out_dir or (repo_root / "core-rust" / "dist")).resolve()
    sha_file = (args.sha_file or (repo_root / "core-rust" / "CORE_SDK_SHA256.txt")).resolve()
    if args.verify:
        return _verify_sha_manifest(repo_root, sha_file)
    if not out_dir.is_relative_to(repo_root):
        raise RuntimeError(f"--out-dir must reside inside repo root for reproducible checksums: {out_dir}")

    installed = _installed_rust_targets(repo_root)
    if args.targets in ("ios", "all") and (m := _ios_missing(installed)):
        raise RuntimeError(f"iOS XCFramework build required but unavailable: PENDING_CI_MACOS15 (missing: {', '.join(m)})")
    if args.targets in ("android", "all") and (m := _android_missing(installed)):
        raise RuntimeError(f"Android AAR build required but unavailable: PENDING_ANDROID_NDK (missing: {', '.join(m)})")

    host_triple, jobs = _rustc_host_triple(repo_root), max(1, args.jobs)
    artifacts, _ = _build_host_and_bindings(repo_root, out_dir, args.profile, jobs)
    ios_status, ios_files = ("SKIPPED (--targets=host)", [])
    android_status, android_files = ("SKIPPED (--targets=host)", [])
    if args.targets in ("auto", "ios", "all"):
        ios_status, ios_files = _build_ios_xcframework(repo_root, out_dir, args.profile, jobs, installed)
    if args.targets in ("auto", "android", "all"):
        android_status, android_files = _build_android_aar(repo_root, out_dir, args.profile, jobs, installed)

    write_sha_manifest(repo_root, sha_file, host_triple, args.profile, ios_status, android_status, artifacts + ios_files + android_files)
    print(f"[OK] Host + Swift/Kotlin bindings + C-ABI verified & sealed to {display_path(repo_root, sha_file)}")
    print(f"     iOS XCFramework : {ios_status}\n     Android AAR     : {android_status}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
