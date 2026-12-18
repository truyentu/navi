"""Verification tests for .github/workflows/ios-build.yml (M1-G1.1 / D-006)."""

from __future__ import annotations

import ast
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import textwrap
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
    lines = text.splitlines()
    blocks: list[str] = []
    idx = 0
    while idx < len(lines):
        m = re.match(r"^(\s*)run:\s*(.*)$", lines[idx])
        if not m:
            idx += 1
            continue
        base_indent = len(m.group(1))
        tail = m.group(2).strip()
        if tail in {"|", "|-", "|+", ">", ">-", ">+"}:
            buf: list[str] = []
            idx += 1
            while idx < len(lines):
                line = lines[idx]
                if line.strip() == "":
                    buf.append("")
                    idx += 1
                    continue
                cur_indent = len(line) - len(line.lstrip(" "))
                if cur_indent <= base_indent:
                    break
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
        lines = block.splitlines()
        idx = 0
        while idx < len(lines):
            m = re.search(r"<<'([A-Z0-9_]+)'\s*$", lines[idx])
            if not m:
                idx += 1
                continue
            marker = m.group(1)
            body: list[str] = []
            idx += 1
            closed = False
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
                if nxt.strip() == "":
                    buf.append(nxt)
                    continue
                if len(nxt) - len(nxt.lstrip(" ")) <= stop_indent:
                    break
                buf.append(nxt)
            return "\n".join(buf)
    raise AssertionError(f"Section not found: {start_re}")


def test_embedded_heredocs_and_python_snippets_parse_cleanly() -> None:
    _, text = _read_workflow()
    heredocs = _extract_heredocs(text)
    py_docs = [body for marker, body in heredocs if marker == "PY"]
    swift_docs = [body for marker, body in heredocs if marker == "SWIFT"]
    assert len(py_docs) == 3, f"Expected 3 embedded Python heredocs, got {len(py_docs)}"
    for payload in py_docs:
        ast.parse(payload)
    assert len(swift_docs) == 1 and "import Foundation" in swift_docs[0]


def test_ios_build_workflow_valid_yaml_least_privilege_and_triggers() -> None:
    _, text = _read_workflow()
    for top_key in ("name:", "on:", "permissions:", "concurrency:", "jobs:"):
        assert re.search(rf"^{re.escape(top_key)}", text, re.MULTILINE), f"Missing {top_key}"

    run_blocks = _extract_run_blocks(text)
    assert len(run_blocks) >= 5
    for block in run_blocks:
        assert "${{" not in block, "Never interpolate GitHub expressions inside `run:` blocks"

    # Stdlib-enforced checks (always run on ubuntu-latest without PyYAML)
    runs_on_vals = re.findall(r"^\s+runs-on:\s*(\S+)\s*$", text, re.MULTILINE)
    timeouts = [int(v) for v in re.findall(r"^\s+timeout-minutes:\s*(\d+)\s*$", text, re.MULTILINE)]
    assert len(runs_on_vals) >= 2 and all(v == "macos-15" for v in runs_on_vals)
    assert len(timeouts) == len(runs_on_vals) and all(1 <= t <= 30 for t in timeouts)

    perm_sec = _extract_section(text, r"^permissions:\s*$", stop_indent=0)
    assert re.search(r"^\s+contents:\s*read\s*$", perm_sec, re.MULTILINE)
    assert not re.search(r":\s*write\b|write-all", perm_sec, re.IGNORECASE)

    push_sec = _extract_section(text, r"^  push:\s*$", stop_indent=2)
    pr_sec = _extract_section(text, r"^  pull_request:\s*$", stop_indent=2)
    assert "workflow_dispatch:" in text and "cancel-in-progress:" in text
    for branch in ("main", "lane/mobile-ios", "lane/core-rust"):
        assert branch in push_sec, f"Missing push branch: {branch}"
    for req_path in REQUIRED_PATHS:
        assert req_path in push_sec, f"Missing push path: {req_path}"
        assert req_path in pr_sec, f"Missing pull_request path: {req_path}"

    if importlib.util.find_spec("yaml") is not None:
        import yaml  # noqa: PLC0415

        doc = yaml.safe_load(text)
        assert isinstance(doc, dict) and doc.get("permissions") == {"contents": "read"}
        triggers = doc.get("on") if "on" in doc else doc.get(True)
        assert isinstance(triggers, dict) and {"workflow_dispatch", "push", "pull_request"} <= set(triggers)
        jobs = doc.get("jobs")
        assert isinstance(jobs, dict) and len(jobs) >= 2
        for jid, job in jobs.items():
            assert job.get("runs-on") == "macos-15", f"{jid} must run on macos-15"
            assert isinstance(job.get("timeout-minutes"), int) and job["timeout-minutes"] <= 30


def test_ios_build_swiftc_xcode_rust_contracts_and_hygiene() -> None:
    _, text = _read_workflow()

    # SwiftStub real iOS Simulator SDK library link + runtime smoke (avoids multi-file -emit-object -o trap)
    assert "scripts/lock_rules.py --verify-contracts" in text
    assert "-emit-library -o" in text and "-emit-object -o" not in text
    assert "arm64-apple-ios17.0-simulator" in text
    assert "contracts/uwp-nav-v1/fixtures/valid" in text and "0xFFFFFFFF" in text

    # Apple Silicon Simulator ad-hoc local signing + dynamic simulator lookup + depth-aware discovery
    assert '["xcrun", "simctl", "list", "devices", "available", "-j"]' in text
    assert "CODE_SIGN_IDENTITY=-" in text and "CODE_SIGNING_REQUIRED=NO" in text
    assert "CODE_SIGNING_ALLOWED=NO" not in text
    assert "Package.swift" in text and ".xcodeproj" in text and ".xcworkspace" in text

    # Rust iOS cross-compile without hardcoding package name
    assert "xcodebuild -create-xcframework" in text
    assert "aarch64-apple-ios" in text and "aarch64-apple-ios-sim" in text
    assert "--workspace --lib --target aarch64-apple-ios" in text
    assert "core-rust/uniffi-sdk-producer/Cargo.toml --lib --release" in text
    assert "if [ -d core-rust ]; then" in text and "CARGO_BUILD_JOBS=4" in text

    assert "Users/brand" not in text and "OneDrive" not in text
    assert "AGPL" not in text and "GPL" not in text


def test_embedded_fail_closed_scripts_execute_on_tmp_repo(tmp_path: Path) -> None:
    _, text = _read_workflow()
    py_docs = [body for marker, body in _extract_heredocs(text) if marker == "PY"]
    mobile_script, sha_script = py_docs[1], py_docs[2]

    env = {**os.environ, "SIM_UDID": "00000000-0000-0000-0000-000000000001", "RUNNER_TEMP": str(tmp_path)}
    empty_repo = tmp_path / "empty_repo"
    empty_repo.mkdir()
    ok = subprocess.run([sys.executable, "-c", mobile_script], cwd=empty_repo, env=env, capture_output=True, text=True)
    assert ok.returncode == 0 and "Wave 1 pending AG-3" in ok.stdout

    orphan_ios = tmp_path / "orphan_ios"
    (orphan_ios / "adapters/xiaomi-ios-blev2").mkdir(parents=True)
    (orphan_ios / "adapters/xiaomi-ios-blev2/Ble.swift").write_text("import Foundation\n", encoding="utf-8")
    fail_ios = subprocess.run([sys.executable, "-c", mobile_script], cwd=orphan_ios, env=env, capture_output=True, text=True)
    assert fail_ios.returncode == 1 and "fail-closed" in fail_ios.stderr

    sha_repo = tmp_path / "sha_repo"
    (sha_repo / "core-rust").mkdir(parents=True)
    sha_file = sha_repo / "core-rust/CORE_SDK_SHA256.txt"
    good_hash = "a" * 64
    sha_file.write_text(f"{good_hash}  NaviCore.xcframework.zip\n", encoding="utf-8")
    assert subprocess.run([sys.executable, "-c", sha_script], cwd=sha_repo, capture_output=True, text=True).returncode == 0

    for bad_content in (
        "# comments only\n",
        f"{good_hash}  ../escape.zip\n",
        f"{good_hash}  /abs/path.zip\n",
        f"{good_hash}  dup.zip\n{good_hash}  dup.zip\n",
    ):
        sha_file.write_text(bad_content, encoding="utf-8")
        res = subprocess.run([sys.executable, "-c", sha_script], cwd=sha_repo, capture_output=True, text=True)
        assert res.returncode == 1, f"Expected fail-closed for: {bad_content!r}"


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
