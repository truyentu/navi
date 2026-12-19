"""Verification tests for .github/workflows/ios-build.yml (M1-G1.1 -> W2-G0.1)."""

from __future__ import annotations

import ast
import importlib.util
import io
import os
import re
import shutil
import subprocess
import sys
import textwrap
import zipfile
from pathlib import Path

from conftest import REPO_ROOT, make_clean_repo, run_gate

WORKFLOW_PATH = REPO_ROOT / ".github/workflows/ios-build.yml"
REQUIRED_PATHS = (
    ".github/workflows/ios-build.yml",
    "mobile-ios/**",
    "adapters/xiaomi-ios-blev2/**",
    "adapters/huawei-wearengine-ios/**",
    "sim-mock/navi-mock-core/SwiftStub/**",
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


def _extract_run_blocks(text: str) -> list[str]:
    lines, blocks, idx = text.splitlines(), [], 0
    while idx < len(lines):
        m = re.match(r"^(\s*)run:\s*(.*)$", lines[idx])
        if not m:
            idx += 1
            continue
        base_indent, tail = len(m.group(1)), m.group(2).strip()
        if tail in {"|", "|-", "|+", ">", ">-", ">+"}:
            buf: list[str] = []
            idx += 1
            while idx < len(lines):
                line = lines[idx]
                if line.strip() == "":
                    buf.append("")
                elif len(line) - len(line.lstrip(" ")) <= base_indent:
                    break
                else:
                    buf.append(line)
                idx += 1
            blocks.append(textwrap.dedent("\n".join(buf)))
        else:
            blocks.append(tail)
            idx += 1
    return blocks


def _extract_heredocs(text: str) -> list[tuple[str, str]]:
    found: list[tuple[str, str]] = []
    for block in _extract_run_blocks(text):
        lines, idx = block.splitlines(), 0
        while idx < len(lines):
            m = re.search(r"<<'([A-Z0-9_]+)'\s*$", lines[idx])
            if not m:
                idx += 1
                continue
            marker, body, closed, idx = m.group(1), [], False, idx + 1
            while idx < len(lines):
                if lines[idx] == marker:
                    closed = True
                    idx += 1
                    break
                body.append(lines[idx])
                idx += 1
            assert closed, f"Heredoc <<'{marker}' was not closed at column 0"
            found.append((marker, "\n".join(body)))
    return found


def _extract_section(text: str, start_re: str, stop_indent: int) -> str:
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if re.match(start_re, line):
            buf = [line]
            for nxt in lines[i + 1 :]:
                if nxt.strip() != "" and len(nxt) - len(nxt.lstrip(" ")) <= stop_indent:
                    break
                buf.append(nxt)
            return "\n".join(buf)
    raise AssertionError(f"Section not found: {start_re}")


def _make_zip_bytes(items: dict[str, bytes], symlink_name: str | None = None) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for name, payload in items.items():
            info = zipfile.ZipInfo(name)
            if name == symlink_name:
                info.external_attr = 0o120777 << 16
            zf.writestr(info, payload)
    return buf.getvalue()


def test_embedded_heredocs_and_python_snippets_parse_cleanly() -> None:
    _, text = _read_workflow()
    heredocs = _extract_heredocs(text)
    py_docs = [body for marker, body in heredocs if marker == "PY"]
    swift_docs = [body for marker, body in heredocs if marker == "SWIFT"]
    assert len(py_docs) == 5, f"Expected 5 embedded Python heredocs, got {len(py_docs)}"
    for payload in py_docs:
        ast.parse(payload)
    assert len(swift_docs) == 1 and "import Foundation" in swift_docs[0]


def test_ios_build_workflow_valid_yaml_least_privilege_and_triggers() -> None:
    _, text = _read_workflow()
    for top_key in ("name:", "on:", "permissions:", "concurrency:", "jobs:"):
        assert re.search(rf"^{re.escape(top_key)}", text, re.MULTILINE), f"Missing {top_key}"

    run_blocks = _extract_run_blocks(text)
    assert len(run_blocks) >= 8
    for block in run_blocks:
        assert "${{" not in block, "Never interpolate GitHub expressions inside `run:` blocks"

    runs_on_vals = re.findall(r"^\s+runs-on:\s*(\S+)\s*$", text, re.MULTILINE)
    timeouts = [int(v) for v in re.findall(r"^\s+timeout-minutes:\s*(\d+)\s*$", text, re.MULTILINE)]
    assert len(runs_on_vals) >= 2 and all(v == "macos-15" for v in runs_on_vals)
    assert len(timeouts) == len(runs_on_vals) and all(1 <= t <= 30 for t in timeouts)
    assert re.search(r"^\s+needs:\s*\[rust-ios-xcframework\]\s*$", text, re.MULTILINE)

    perm_sec = _extract_section(text, r"^permissions:\s*$", stop_indent=0)
    assert re.search(r"^\s+contents:\s*read\s*$", perm_sec, re.MULTILINE)
    assert not re.search(r":\s*write\b|write-all", perm_sec, re.IGNORECASE)

    push_sec = _extract_section(text, r"^  push:\s*$", stop_indent=2)
    pr_sec = _extract_section(text, r"^  pull_request:\s*$", stop_indent=2)
    assert "workflow_dispatch:" in text and "cancel-in-progress:" in text
    for branch in ("main", "lane/mobile-ios", "lane/core-rust"):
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
        assert isinstance(jobs, dict) and jobs["ios-app-build-and-test"].get("needs") == ["rust-ios-xcframework"]
        for jid, job in jobs.items():
            assert job.get("runs-on") == "macos-15", f"{jid} must run on macos-15"
            assert isinstance(job.get("timeout-minutes"), int) and job["timeout-minutes"] <= 30


def test_ios_build_wave2_xcframework_packaging_and_hygiene() -> None:
    _, text = _read_workflow()
    for token in (
        "scripts/lock_rules.py --verify-contracts",
        "cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4",
        "core-rust/scripts/package_sdk.py",
        "--targets ios",
        "--profile release",
        "--jobs 4",
        "--sha-file core-rust/dist/ios/CORE_SDK_IOS_SHA256.txt",
        "--verify",
        "# target.ios_xcframework=BUILT",
        "actions/upload-artifact@v4",
        "actions/download-artifact@v4",
        "name: navi-core-ios-sdk",
        "retention-days: 1",
        "mobile-ios/build/NaviCore",
        "Sources/NaviCore/navi_core.swift",
        "xcodebuild -create-xcframework",
        "aarch64-apple-ios",
        "aarch64-apple-ios-sim",
        "CARGO_BUILD_JOBS=4",
        "-emit-library -o",
        "arm64-apple-ios17.0-simulator",
        '["xcrun", "simctl", "list", "devices", "available", "-j"]',
        "CODE_SIGN_IDENTITY=-",
        "CODE_SIGNING_REQUIRED=NO",
    ):
        assert token in text, f"Missing required workflow token: {token}"
    assert "-emit-object -o" not in text and "CODE_SIGNING_ALLOWED=NO" not in text
    assert "Users/brand" not in text and "OneDrive" not in text
    assert "AGPL" not in text and "GPL" not in text


def test_embedded_fail_closed_scripts_execute_on_tmp_repo(tmp_path: Path) -> None:
    _, text = _read_workflow()
    py_docs = [body for marker, body in _extract_heredocs(text) if marker == "PY"]
    sha_script, stage_script, stub_script, mobile_script = py_docs[0], py_docs[1], py_docs[3], py_docs[4]
    h = "a" * 64

    # 1. Manifest & BUILT status validation (preserves all Wave 1 negative checks)
    sha_repo = tmp_path / "sha_repo"
    (sha_repo / "core-rust/dist/ios").mkdir(parents=True)
    ios_sha, root_sha = sha_repo / "core-rust/dist/ios/CORE_SDK_IOS_SHA256.txt", sha_repo / "core-rust/CORE_SDK_SHA256.txt"
    ios_sha.write_text(f"# target.ios_xcframework=BUILT\n{h}  core-rust/dist/ios/NaviCore.xcframework.zip\n", encoding="utf-8")
    root_sha.write_text(f"{h}  core-rust/dist/host/navi_core.dll\n", encoding="utf-8")
    assert subprocess.run([sys.executable, "-c", sha_script], cwd=sha_repo, capture_output=True, text=True).returncode == 0
    for bad in (
        f"# target.ios_xcframework=PENDING_CI_MACOS15\n{h}  core-rust/dist/host/lib.dylib\n",
        "# target.ios_xcframework=BUILT\n# comments only\n",
        f"# target.ios_xcframework=BUILT\n{h}  ../escape.zip\n",
        f"# target.ios_xcframework=BUILT\n{h}  /abs/path.zip\n",
        f"# target.ios_xcframework=BUILT\n{h}  dup.zip\n{h}  dup.zip\n",
    ):
        ios_sha.write_text(bad, encoding="utf-8")
        assert subprocess.run([sys.executable, "-c", sha_script], cwd=sha_repo, capture_output=True, text=True).returncode == 1

    # 2. Safe XCFramework staging (happy path + zip-slip + symlink + outside prefix + missing headers)
    stage_repo = tmp_path / "stage_repo"
    (stage_repo / "core-rust/dist/ios").mkdir(parents=True)
    (stage_repo / "core-rust/dist/bindings/swift").mkdir(parents=True)
    (stage_repo / "core-rust/dist/ios/CORE_SDK_IOS_SHA256.txt").write_text("# target.ios_xcframework=BUILT\n", encoding="utf-8")
    (stage_repo / "core-rust/dist/bindings/swift/navi_core.swift").write_text("public final class NaviCoreSession {}\n", encoding="utf-8")
    good_entries = {
        "NaviCore.xcframework/Info.plist": b"<plist/>",
        "NaviCore.xcframework/ios-arm64/libnavi_core.a": b"!<arch>\nDEV",
        "NaviCore.xcframework/ios-arm64/Headers/module.modulemap": b"module navi_coreFFI {}",
        "NaviCore.xcframework/ios-arm64/Headers/navi_coreFFI.h": b"void f(void);",
        "NaviCore.xcframework/ios-arm64-simulator/libnavi_core.a": b"!<arch>\nSIM",
        "NaviCore.xcframework/ios-arm64-simulator/Headers/module.modulemap": b"module navi_coreFFI {}",
        "NaviCore.xcframework/ios-arm64-simulator/Headers/navi_coreFFI.h": b"void f(void);",
    }
    (stage_repo / "core-rust/dist/ios/NaviCore.xcframework.zip").write_bytes(_make_zip_bytes(good_entries))
    ok_stage = subprocess.run([sys.executable, "-c", stage_script], cwd=stage_repo, capture_output=True, text=True)
    assert ok_stage.returncode == 0, ok_stage.stderr
    assert (stage_repo / "mobile-ios/build/NaviCore/Sources/NaviCore/navi_core.swift").is_file()

    no_hdr = {k: v for k, v in good_entries.items() if k != "NaviCore.xcframework/ios-arm64/Headers/module.modulemap"}
    for bad_zip in (
        _make_zip_bytes({"../evil.txt": b"boom"}),
        _make_zip_bytes({"Sources/NaviCore/evil.swift": b"boom"}),
        _make_zip_bytes({"NaviCore.xcframework/link": b"/etc/passwd"}, symlink_name="NaviCore.xcframework/link"),
        _make_zip_bytes({"NaviCore.xcframework/Info.plist": b"<plist/>", "NaviCore.xcframework/ios-arm64/libnavi_core.a": b"ONE"}),
        _make_zip_bytes(no_hdr),
    ):
        (stage_repo / "core-rust/dist/ios/NaviCore.xcframework.zip").write_bytes(bad_zip)
        assert subprocess.run([sys.executable, "-c", stage_script], cwd=stage_repo, capture_output=True, text=True).returncode == 1

    # 3. Mobile auto-discovery + comment-bypass resistance (Swift // and nested /* */)
    env = {**os.environ, "SIM_UDID": "00000000-0000-0000-0000-000000000001", "RUNNER_TEMP": str(tmp_path)}
    staged_only = tmp_path / "staged_only"
    (staged_only / "mobile-ios/build/NaviCore/Sources/NaviCore").mkdir(parents=True)
    (staged_only / "mobile-ios/build/NaviCore/Sources/NaviCore/navi_core.swift").write_text("// gen\n", encoding="utf-8")
    assert subprocess.run([sys.executable, "-c", mobile_script], cwd=staged_only, env=env, capture_output=True, text=True).returncode == 0

    orphan = tmp_path / "orphan_ios"
    (orphan / "adapters/xiaomi-ios-blev2").mkdir(parents=True)
    (orphan / "adapters/xiaomi-ios-blev2/Ble.swift").write_text("import Foundation\n", encoding="utf-8")
    assert subprocess.run([sys.executable, "-c", mobile_script], cwd=orphan, env=env, capture_output=True, text=True).returncode == 1

    pkg_repo = tmp_path / "pkg_repo"
    (pkg_repo / "mobile-ios").mkdir(parents=True)
    pkg_file = pkg_repo / "mobile-ios/Package.swift"
    pkg_file.write_text('let u = "https://api.navi.vn"\n.target(name: "NaviCoreStub") // keep\n', encoding="utf-8")
    assert subprocess.run([sys.executable, "-c", stub_script], cwd=pkg_repo, capture_output=True, text=True).stdout.strip() == "yes"
    for bad_pkg_src, err_tok in (
        ('// Removed NaviCoreStub in W2-I2\n/* /* NaviCoreStub */ */\nlet p = Package(name: "NaviApp")\n', "NaviCore.xcframework"),
        ('// build/NaviCore/NaviCore.xcframework\nlet p = Package(name: "NaviApp")\n', "NaviCore.xcframework"),
        ('.binaryTarget(name: "NaviCoreFFI", path: "build/NaviCore/NaviCore.xcframework")\n', "Sources/NaviCore"),
    ):
        pkg_file.write_text(bad_pkg_src, encoding="utf-8")
        assert subprocess.run([sys.executable, "-c", stub_script], cwd=pkg_repo, capture_output=True, text=True).stdout.strip() == "no"
        res = subprocess.run([sys.executable, "-c", mobile_script], cwd=pkg_repo, env=env, capture_output=True, text=True)
        assert res.returncode == 1 and err_tok in res.stderr


def test_ios_build_workflow_respects_gate_local_lane_scope(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    _, _ = _read_workflow()
    repo = make_clean_repo(tmp_path)
    shutil.copy2(WORKFLOW_PATH, repo / ".github/workflows/ios-build.yml")
    lock_rules.seal_protected(repo)

    code_ag0, report_ag0 = run_gate(repo, ["--lane=AG-0", "--changed-files=.github/workflows/ios-build.yml"])
    assert code_ag0 == 0, report_ag0
    code_ag3, report_ag3 = run_gate(repo, ["--lane=AG-3", "--changed-files=.github/workflows/ios-build.yml"])
    assert code_ag3 != 0 and "LaneScopeGate" in report_ag3
