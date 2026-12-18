"""Core governance tests: LockRules, ContractsSeal, DAG, RootHygiene, Caps & LaneScopeGate."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest
from conftest import make_clean_repo, run_gate


def test_clean_sealed_repo_passes_strict(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    assert code == 0, report
    assert len(list((repo / ".audit/runs").iterdir())) == 1


def test_lock_rules_fails_on_missing_tampered_deleted_or_malformed(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    code, report = run_gate(repo)
    assert code != 0 and "protected_checksums.sha256" in report

    lock_rules.seal_protected(repo)
    # Tampering gate_checks.py (critical fix!) must be caught
    (repo / "scripts/gate_checks.py").write_text("# tampered\n", encoding="utf-8")
    code, report = run_gate(repo)
    assert code != 0 and "scripts/gate_checks.py" in report

    # Malformed line & path traversal in checksum manifest must fail
    (repo / ".audit/protected_checksums.sha256").write_text("notahash  ../evil\n", encoding="utf-8")
    code, report = run_gate(repo)
    assert code != 0 and "Malformed checksum" in report


def test_contracts_seal_and_verify_in_strict_mode(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    with pytest.raises(ValueError, match="empty contracts"):
        lock_rules.seal_contracts(repo)

    (repo / "contracts/uwp.json").write_text('{"v":1}\n', encoding="utf-8")
    lock_rules.seal_contracts(repo)
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    assert code == 0, report

    (repo / "contracts/uwp.json").write_text('{"v":2}\n', encoding="utf-8")
    code, report = run_gate(repo)
    assert code != 0 and "ContractsSeal" in report


@pytest.mark.parametrize(
    ("rel_path", "content", "should_pass"),
    [
        ("core-rust/nav-engine/src/ok.rs", "fn a() {}\n" * 400, True),
        ("core-rust/nav-engine/src/big.rs", "fn a() {}\n" * 401, False),
        ("mobile-ios/OkView.swift", "let x = 1\n" * 280, True),
        ("mobile-ios/BigView.swift", "let x = 1\n" * 281, False),
        ("watches/huawei-lite-js/targets/entry-rect/index.hml", "<div/>\n" * 281, False),
        ("watches/huawei-shared-core/scripts/emit.mjs", "var x = 1;\n" * 301, False),
        ("CURRENT_STATE.md", "line\n" * 150, True),
        ("CURRENT_STATE.md", "line\n" * 151, False),
        ("watches/huawei-lite-js/shared/exact.js", "var a='" + ("x" * (49152 - 9)) + "';", True),
        ("watches/huawei-lite-js/shared/huge.js", "var a='" + ("x" * (49153 - 9)) + "';", False),
    ],
    ids=[
        "rust_400_ok", "rust_401_fail", "ios_280_ok", "ios_281_fail",
        "hml_281_fail", "mjs_301_fail", "state_150_ok", "state_151_fail",
        "hw_48kb_exact_ok", "hw_48kb_over_fail",
    ],
)
def test_file_and_doc_caps_boundaries(tmp_path: Path, rel_path: str, content: str, should_pass: bool) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    target = repo / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    assert (code == 0) is should_pass, report


def test_root_hygiene_allows_worktree_git_file_and_venv_but_rejects_junk(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    (repo / ".git").write_text("gitdir: ../navi2/.git/worktrees/wt-core\n", encoding="utf-8")
    (repo / ".venv").mkdir()
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo, ["--lane=AG-0", "--changed-files="])
    assert code == 0, report

    (repo / ".git").write_text("not a gitdir\n", encoding="utf-8")
    code, report = run_gate(repo, ["--lane=AG-0", "--changed-files="])
    assert code != 0 and "RootHygiene" in report

    (repo / ".git").write_text("gitdir: ../navi2/.git/worktrees/wt-core\n", encoding="utf-8")
    (repo / "scratch.log").write_text("oops\n", encoding="utf-8")
    code, report = run_gate(repo, ["--lane=AG-0", "--changed-files="])
    assert code != 0 and "scratch.log" in report


def test_modules_dag_rejects_forbidden_edge_cycle_duplicate_and_bad_json(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    for kind in ("forbidden", "cycle", "duplicate"):
        repo = make_clean_repo(tmp_path / kind)
        mf = repo / "docs/structure/modules.json"
        data = json.loads(mf.read_text(encoding="utf-8"))
        if kind == "forbidden":
            next(m for m in data["modules"] if m["id"] == "M13")["depends_on"].append("M14")
        elif kind == "cycle":
            next(m for m in data["modules"] if m["id"] == "M02")["depends_on"].append("M03")
            next(m for m in data["modules"] if m["id"] == "M03")["depends_on"].append("M02")
        else:
            data["modules"].append(dict(data["modules"][0]))
        mf.write_text(json.dumps(data, indent=2), encoding="utf-8")
        lock_rules.seal_protected(repo)
        code, report = run_gate(repo)
        assert code != 0 and "ModulesDAG" in report

    bad_repo = make_clean_repo(tmp_path / "badjson")
    (bad_repo / "docs/structure/modules.json").write_text("{broken", encoding="utf-8")
    code, report = run_gate(bad_repo)
    assert code != 0 and "ModulesDAG" in report


def test_lane_scope_traversal_dotfiles_nul_file_and_git_mv(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    lock_rules.seal_protected(repo)
    # Path traversal must fail closed
    code, report = run_gate(repo, ["--lane=AG-5", "--changed-files=watches/xiaomi-vela/../../AGENTS.md"])
    assert code != 0 and "LaneScopeGate" in report
    # Dotfiles & NUL-delimited file input must work safely
    nul_list = tmp_path / "changed.nul"
    nul_list.write_bytes(b".gitignore\0.gitattributes\0.github/workflows/ci-gates.yml\0")
    code, report = run_gate(repo, ["--lane=AG-0", f"--changed-files-file={nul_list}"])
    assert code == 0, report

    # Real Git repo: git mv from contracts/ into watches/ must FAIL for AG-5!
    subprocess.run(["git", "init", "-b", "main"], cwd=repo, check=True, capture_output=True)
    subprocess.run(["git", "config", "user.email", "test@navi2.local"], cwd=repo, check=True)
    subprocess.run(["git", "config", "user.name", "Test"], cwd=repo, check=True)
    (repo / "contracts/a.json").write_text("{}\n", encoding="utf-8")
    lock_rules.seal_contracts(repo)
    lock_rules.seal_protected(repo)
    subprocess.run(["git", "add", "."], cwd=repo, check=True)
    subprocess.run(["git", "commit", "-m", "init"], cwd=repo, check=True, capture_output=True)
    subprocess.run(["git", "checkout", "-b", "lane/watches-v1"], cwd=repo, check=True, capture_output=True)
    (repo / "watches/xiaomi-vela").mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "mv", "contracts/a.json", "watches/xiaomi-vela/a.json"], cwd=repo, check=True)
    code, report = run_gate(repo, ["--lane=AG-5"], strict=False)
    assert code != 0 and "contracts/a.json" in report
    # Even AFTER committing git mv, --no-renames must STILL catch source path contracts/a.json!
    subprocess.run(["git", "commit", "-m", "sneaky mv"], cwd=repo, check=True, capture_output=True)
    code_cm, report_cm = run_gate(repo, ["--lane=AG-5"], strict=False)
    assert code_cm != 0 and "contracts/a.json" in report_cm
    # Running with wrong lane (AG-0) on lane/watches-v1 must also fail!
    code_wrong, report_wrong = run_gate(repo, ["--lane=AG-0"], strict=False)
    assert code_wrong != 0 and "Branch requires --lane=AG-5" in report_wrong


def test_sha256_preserves_binary_crlf_bytes(tmp_path: Path) -> None:
    import hashlib  # noqa: PLC0415
    import lock_rules  # noqa: PLC0415

    bin_file = tmp_path / "uwp_0x02.bin"
    payload = b"\xa1\x02\x01\x01\x0d\x0a\x42"
    bin_file.write_bytes(payload)
    assert lock_rules.sha256_file(bin_file) == hashlib.sha256(payload).hexdigest()


def test_audit_runs_pruned_using_modules_json_cap(tmp_path: Path) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    runs_dir = repo / ".audit/runs"
    runs_dir.mkdir(parents=True)
    for idx in range(13):
        (runs_dir / f"20261218T0000{idx:02d}Z_aaaaaa").mkdir()
    assert lock_rules.prune_audit_runs(repo) == 3
    assert len(list(runs_dir.iterdir())) == 10
