"""Verification tests for .github/workflows/android-build.yml (W2-G0.1 / D-011)."""

from __future__ import annotations

import ast
import importlib.util
import io
import re
import shutil
import struct
import subprocess
import sys
import unicodedata
import zipfile
from pathlib import Path

from conftest import REPO_ROOT, make_clean_repo, run_gate
from test_ios_build_workflow import _extract_heredocs, _extract_run_blocks, _extract_section

WORKFLOW_PATH = REPO_ROOT / ".github/workflows/android-build.yml"
REQUIRED_PATHS = (
    ".github/workflows/android-build.yml",
    "mobile-android/**",
    "adapters/xiaomi-android-xms/**",
    "adapters/huawei-wearengine-android/**",
    "sim-mock/navi-mock-core/KotlinStub/**",
    "core-rust/**",
    "profiles/**",
    "contracts/uwp-nav-v1/**",
    "contracts/uniffi/**",
    "contracts/errors/**",
    "contracts/CONTRACTS_SHA256.txt",
    "scripts/lock_rules.py",
)


def _read_workflow() -> tuple[bytes, str]:
    assert WORKFLOW_PATH.is_file(), f"Missing workflow: {WORKFLOW_PATH}"
    raw = WORKFLOW_PATH.read_bytes()
    assert b"\r\n" not in raw, "Workflow must use LF line endings"
    text = raw.decode("utf-8")
    assert "\t" not in text, "YAML must not contain tab characters"
    return raw, text


def _make_elf64(p_align: int, e_machine: int = 183) -> bytes:
    ehdr = bytearray(64)
    ehdr[0:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<H", ehdr, 18, e_machine)
    struct.pack_into("<Q", ehdr, 32, 64)
    struct.pack_into("<HH", ehdr, 54, 56, 1)
    phdr = bytearray(56)
    struct.pack_into("<I", phdr, 0, 1)  # PT_LOAD
    struct.pack_into("<Q", phdr, 48, p_align)
    return bytes(ehdr + phdr)


def _make_elf32(e_machine: int = 40) -> bytes:
    ehdr = bytearray(52)
    ehdr[0:6] = b"\x7fELF\x01\x01"
    struct.pack_into("<H", ehdr, 18, e_machine)
    return bytes(ehdr)


def _make_zip_bytes(items: dict[str, bytes]) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for k, v in items.items():
            zf.writestr(k, v)
    return buf.getvalue()


def test_embedded_python_heredocs_parse_cleanly() -> None:
    _, text = _read_workflow()
    heredocs = _extract_heredocs(text)
    py_docs = [body for marker, body in heredocs if marker == "PY"]
    shim_docs = [body for marker, body in heredocs if marker == "SHIM"]
    assert len(py_docs) == 2, f"Expected 2 embedded Python heredocs, got {len(py_docs)}"
    for payload in py_docs:
        ast.parse(payload)
    assert len(shim_docs) == 1 and "--manifest-path=" in shim_docs[0]


def test_android_build_workflow_valid_yaml_least_privilege_and_triggers() -> None:
    _, text = _read_workflow()
    for top_key in ("name:", "on:", "permissions:", "concurrency:", "jobs:"):
        assert re.search(rf"^{re.escape(top_key)}", text, re.MULTILINE), f"Missing {top_key}"

    run_blocks = _extract_run_blocks(text)
    assert len(run_blocks) >= 7
    for block in run_blocks:
        assert "${{" not in block, "Never interpolate GitHub expressions inside `run:` blocks"

    runs_on_vals = re.findall(r"^\s+runs-on:\s*(\S+)\s*$", text, re.MULTILINE)
    timeouts = [int(v) for v in re.findall(r"^\s+timeout-minutes:\s*(\d+)\s*$", text, re.MULTILINE)]
    assert len(runs_on_vals) >= 2 and all(v == "ubuntu-latest" for v in runs_on_vals)
    assert len(timeouts) == len(runs_on_vals) and all(1 <= t <= 30 for t in timeouts)
    assert re.search(r"^\s+needs:\s*\[rust-android-aar\]\s*$", text, re.MULTILINE)

    perm_sec = _extract_section(text, r"^permissions:\s*$", stop_indent=0)
    assert re.search(r"^\s+contents:\s*read\s*$", perm_sec, re.MULTILINE)
    assert not re.search(r":\s*write\b|write-all", perm_sec, re.IGNORECASE)

    push_sec = _extract_section(text, r"^  push:\s*$", stop_indent=2)
    pr_sec = _extract_section(text, r"^  pull_request:\s*$", stop_indent=2)
    assert "workflow_dispatch:" in text and "cancel-in-progress:" in text
    for branch in ("main", "lane/mobile-android", "lane/core-rust"):
        assert branch in push_sec, f"Missing push branch: {branch}"
    for req_path in REQUIRED_PATHS:
        assert req_path in push_sec and req_path in pr_sec, f"Missing trigger path: {req_path}"

    if importlib.util.find_spec("yaml") is not None:
        import yaml  # noqa: PLC0415

        doc = yaml.safe_load(text)
        assert isinstance(doc, dict) and doc.get("permissions") == {"contents": "read"}
        triggers = doc.get("on") if "on" in doc else doc.get(True)
        assert isinstance(triggers, dict) and {"workflow_dispatch", "push", "pull_request"} <= set(triggers)
        jobs = doc.get("jobs")
        assert isinstance(jobs, dict) and jobs["android-app-build-and-test"].get("needs") == ["rust-android-aar"]
        for jid, job in jobs.items():
            assert job.get("runs-on") == "ubuntu-latest", f"{jid} must run on ubuntu-latest"
            assert isinstance(job.get("timeout-minutes"), int) and job["timeout-minutes"] <= 30


def test_android_build_toolchain_16kb_flags_and_gradle_tasks() -> None:
    _, text = _read_workflow()
    for token in (
        "scripts/lock_rules.py --verify-contracts",
        "actions/setup-java@v4",
        'java-version: "17"',
        "ANDROID_NDK_LATEST_HOME",
        "aarch64-linux-android",
        "armv7-linux-androideabi",
        "cargo-ndk",
        "cargo ndk --version",
        "kotlin-compiler-2.0.21.zip",
        "0352c0a45bd22f80f6b26e485cd04da8047baa5de54865281fb9f89a4a7bcf2a",
        "jna-5.15.0.jar",
        "a564158d28ab5127fc6a958028ed54279fe0999662c46425b6a3b09a2a52094d",
        "JNA_JAR=",
        'RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"',
        "core-rust/scripts/package_sdk.py",
        "--targets android",
        "--profile release",
        "--jobs 4",
        "--sha-file core-rust/dist/android/CORE_SDK_ANDROID_SHA256.txt",
        "--verify",
        "# target.android_aar=BUILT",
        "actions/upload-artifact@v4",
        "actions/download-artifact@v4",
        "name: navi-core-android-sdk",
        "retention-days: 1",
        "mobile-android/app/build/navi-core/navi-core.aar",
        "mobile-android/app/build/navi-core/host/libnavi_core.so",
        "testPlayStoreDebugUnitTest",
        "testDirectAppGalleryDebugUnitTest",
        "assemblePlayStoreDebug",
        "assembleDirectAppGalleryDebug",
        "--max-workers=4",
    ):
        assert token in text, f"Missing required workflow token: {token}"
    assert not re.search(r"(?<!install )cargo-ndk --version", text)
    assert "continue-on-error" not in text
    assert text.index("Assemble dual-flavor APKs") < text.index("Audit built APKs") < text.index("Run Gradle dual-flavor & adapter unit tests")
    assert "Users/brand" not in text and "OneDrive" not in text
    assert "AGPL" not in text and "GPL" not in text


def test_embedded_aar_and_apk_audit_scripts_execute_on_tmp_repo(tmp_path: Path) -> None:
    _, text = _read_workflow()
    aar_script, apk_script = [body for marker, body in _extract_heredocs(text) if marker == "PY"]
    good_hash = "b" * 64
    classes_jar = _make_zip_bytes({"uniffi/navi_core/NaviCoreKt.class": b"\xca\xfe\xba\xbe"})
    elf_16k, elf_4k, elf_x64 = _make_elf64(16384, 183), _make_elf64(4096, 183), _make_elf64(16384, 62)
    elf_arm32, elf_x86 = _make_elf32(40), _make_elf32(3)

    # 1. AAR: 16 KB AArch64 + ARM32 ELF validation
    aar_repo = tmp_path / "aar_repo"
    (aar_repo / "core-rust/dist/android").mkdir(parents=True)
    aar_file = aar_repo / "core-rust/dist/android/navi-core.aar"
    and_sha = aar_repo / "core-rust/dist/android/CORE_SDK_ANDROID_SHA256.txt"
    root_sha = aar_repo / "core-rust/CORE_SDK_SHA256.txt"
    and_sha.write_text(f"# target.android_aar=BUILT\n{good_hash}  core-rust/dist/android/navi-core.aar\n", encoding="utf-8")
    root_sha.write_text(f"{good_hash}  core-rust/dist/host/libnavi_core.so\n", encoding="utf-8")
    valid_aar = _make_zip_bytes({
        "AndroidManifest.xml": b"<manifest/>", "classes.jar": classes_jar,
        "jni/arm64-v8a/libnavi_core.so": elf_16k, "jni/armeabi-v7a/libnavi_core.so": elf_arm32,
    })
    aar_file.write_bytes(valid_aar)
    assert subprocess.run([sys.executable, "-c", aar_script], cwd=aar_repo, capture_output=True, text=True).returncode == 0
    for arm64_b, arm32_b, err_tok in (
        (elf_4k, elf_arm32, "16384"), (elf_x64, elf_arm32, "183"), (elf_16k, elf_x86, "40"),
    ):
        aar_file.write_bytes(_make_zip_bytes({
            "AndroidManifest.xml": b"<manifest/>", "classes.jar": classes_jar,
            "jni/arm64-v8a/libnavi_core.so": arm64_b, "jni/armeabi-v7a/libnavi_core.so": arm32_b,
        }))
        res = subprocess.run([sys.executable, "-c", aar_script], cwd=aar_repo, capture_output=True, text=True)
        assert res.returncode == 1 and err_tok in res.stderr

    # 2. APK audit: Stage 2A transition + payment/DEX leak + Kotlin comment-bypass resistance
    apk_repo = tmp_path / "apk_repo"
    play_apk = apk_repo / "mobile-android/app/build/outputs/apk/playStore/debug/app-playStore-debug.apk"
    direct_apk = apk_repo / "mobile-android/app/build/outputs/apk/directAppGallery/debug/app-directAppGallery-debug.apk"
    staged_aar = apk_repo / "mobile-android/app/build/navi-core/navi-core.aar"
    gradle_kts = apk_repo / "mobile-android/app/build.gradle.kts"
    for p in (play_apk, direct_apk, staged_aar, gradle_kts):
        p.parent.mkdir(parents=True, exist_ok=True)
    staged_aar.write_bytes(valid_aar)
    gradle_kts.write_text('val u = "https://api.navi.vn"\njava.srcDirs("../../sim-mock/navi-mock-core/KotlinStub")\n', encoding="utf-8")
    play_apk.write_bytes(_make_zip_bytes({"classes.dex": b"dex\n035\x00vn/navi/NaviApp", "resources.arsc": b"Navi PlayStore"}))
    direct_apk.write_bytes(_make_zip_bytes({"classes.dex": b"dex\n035\x00VietQR ok on direct"}))
    assert subprocess.run([sys.executable, "-c", apk_script], cwd=apk_repo, capture_output=True, text=True).returncode == 0

    for payload in (
        b"header VietQR footer", b"navi_pro_direct_vietqr",
        "Thanh toán Chuyển khoản".encode("utf-16le"),
        b"\x00" + "Nhập mã kích hoạt".encode("utf-16le"),
        unicodedata.normalize("NFD", "Nhập mã chuyển khoản").encode("utf-8"),
    ):
        play_apk.write_bytes(_make_zip_bytes({"classes.dex": b"dex\n035", "resources.arsc": payload}))
        leak = subprocess.run([sys.executable, "-c", apk_script], cwd=apk_repo, capture_output=True, text=True)
        assert leak.returncode == 1 and "forbidden payment" in leak.stderr

    play_apk.write_bytes(_make_zip_bytes({"classes.dex": b"Lvn/navi/features/billing/DirectAppGalleryBillingProvider;"}))
    assert subprocess.run([sys.executable, "-c", apk_script], cwd=apk_repo, capture_output=True, text=True).returncode == 1

    # Comment mentioning KotlinStub MUST NOT bypass real-AAR APK lock!
    gradle_kts.write_text('// Removed KotlinStub in W2-A3\n/* /* KotlinStub */ */\nimplementation(files("build/navi-core/navi-core.aar"))\n', encoding="utf-8")
    real_apk = _make_zip_bytes({
        "classes.dex": b"dex\n035\x00uniffi/navi_core/NaviCoreSession",
        "lib/arm64-v8a/libnavi_core.so": elf_16k, "lib/armeabi-v7a/libnavi_core.so": elf_arm32,
    })
    play_apk.write_bytes(real_apk)
    direct_apk.write_bytes(real_apk)
    assert subprocess.run([sys.executable, "-c", apk_script], cwd=apk_repo, capture_output=True, text=True).returncode == 0

    for bad_apk, err_tok in (
        (_make_zip_bytes({"resources.arsc": b"no dex"}), "classes*.dex"),
        (_make_zip_bytes({"classes.dex": b"ok", "lib/arm64-v8a/libnavi_core.so": elf_16k}), "armeabi-v7a"),
        (_make_zip_bytes({"classes.dex": b"ok", "lib/arm64-v8a/libnavi_core.so": elf_4k, "lib/armeabi-v7a/libnavi_core.so": elf_arm32}), "16384"),
        (_make_zip_bytes({"classes.dex": b"ok", "lib/arm64-v8a/libnavi_core.so": elf_16k, "lib/armeabi-v7a/libnavi_core.so": b"not-elf"}), "ELF32"),
        (_make_zip_bytes({"classes.dex": b"vn/navi/core/mock/Stub", "lib/arm64-v8a/libnavi_core.so": elf_16k, "lib/armeabi-v7a/libnavi_core.so": elf_arm32}), "vn/navi/core/mock/"),
    ):
        play_apk.write_bytes(bad_apk)
        res = subprocess.run([sys.executable, "-c", apk_script], cwd=apk_repo, capture_output=True, text=True)
        assert res.returncode == 1 and err_tok in res.stderr


def test_android_build_workflow_respects_gate_local_lane_scope(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    _, _ = _read_workflow()
    repo = make_clean_repo(tmp_path)
    shutil.copy2(WORKFLOW_PATH, repo / ".github/workflows/android-build.yml")
    lock_rules.seal_protected(repo)

    code_ag0, report_ag0 = run_gate(repo, ["--lane=AG-0", "--changed-files=.github/workflows/android-build.yml"])
    assert code_ag0 == 0, report_ag0
    code_ag4, report_ag4 = run_gate(repo, ["--lane=AG-4", "--changed-files=.github/workflows/android-build.yml"])
    assert code_ag4 != 0 and "LaneScopeGate" in report_ag4
