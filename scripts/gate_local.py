"""Fail-closed local & CI governance gate for navi2 (6-Lane Parallel Worktree)."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import gate_checks  # noqa: E402
import gate_watch_safety  # noqa: E402
import lock_rules  # noqa: E402

BRANCH_LANE_PREFIXES = (
    ("lane/backend", "AG-1"),
    ("lane/core-rust", "AG-2"),
    ("lane/mobile-ios", "AG-3"),
    ("lane/mobile-android", "AG-4"),
    ("lane/watches-v1", "AG-5"),
    ("lane/watches-xiaomi", "AG-5"),
    ("lane/watches-huawei", "AG-5"),
)


def _infer_branch_lane(repo_root: Path) -> tuple[str | None, list[str]]:
    if not (repo_root / ".git").exists():
        return None, []
    proc = subprocess.run(
        ["git", "rev-parse", "--abbrev-ref", "HEAD"],
        cwd=repo_root, capture_output=True, text=True, check=False,
    )
    if proc.returncode != 0:
        return None, []
    branch = proc.stdout.strip()
    if branch in {"main", "HEAD"}:
        return None, []
    for prefix, lane in BRANCH_LANE_PREFIXES:
        if branch == prefix or branch.startswith(prefix + "/"):
            return lane, []
    if branch.startswith("lane/"):
        return None, [f"[LaneScopeGate] Unregistered lane branch (fail-closed): {branch}"]
    return None, []


def _parse_porcelain_z(raw: bytes) -> list[str]:
    tokens = raw.decode("utf-8", errors="surrogateescape").split("\0")
    paths: list[str] = []
    idx = 0
    while idx < len(tokens):
        entry = tokens[idx]
        if len(entry) >= 4:
            status = entry[:2]
            paths.append(entry[3:])
            if ("R" in status or "C" in status) and idx + 1 < len(tokens):
                paths.append(tokens[idx + 1])
                idx += 1
        idx += 1
    return paths


def _discover_git_changed_files(repo_root: Path, branch_lane: str | None) -> tuple[list[str], list[str]]:
    if not (repo_root / ".git").exists():
        return [], []
    proc = subprocess.run(
        ["git", "-c", "core.quotepath=false", "status", "--porcelain=v1", "-uall", "-z"],
        cwd=repo_root, capture_output=True, check=False,
    )
    if proc.returncode != 0:
        return [], [f"[LaneScopeGate] git status failed (exit {proc.returncode}) — fail-closed."]
    changed = _parse_porcelain_z(proc.stdout)
    if branch_lane is not None:
        diff_ok = False
        for base_ref in ("main", "origin/main"):
            diff_proc = subprocess.run(
                ["git", "-c", "core.quotepath=false", "diff", "--no-renames", "--name-only", "-z", f"{base_ref}...HEAD"],
                cwd=repo_root, capture_output=True, check=False,
            )
            if diff_proc.returncode == 0:
                changed.extend(p for p in diff_proc.stdout.decode("utf-8", errors="surrogateescape").split("\0") if p)
                diff_ok = True
                break
        if not diff_ok:
            return [], ["[LaneScopeGate] Failed to diff lane branch against main/origin/main — fail-closed."]
    return sorted(set(changed)), []


def _load_changed_files_file(path: Path) -> list[str]:
    raw = path.read_bytes()
    sep = b"\0" if b"\0" in raw else b"\n"
    return [part.decode("utf-8", errors="surrogateescape").strip() for part in raw.split(sep) if part.strip()]


def _write_audit_run(repo_root: Path, payload: dict, keep: int) -> Path:
    stamp = f"{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S_%fZ')}_{uuid.uuid4().hex[:6]}"
    run_dir = repo_root / ".audit" / "runs" / stamp
    run_dir.mkdir(parents=True, exist_ok=True)
    report_file = run_dir / "report.json"
    report_file.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    lock_rules.prune_audit_runs(repo_root, keep=keep)
    return report_file


def _resolve_inputs(args: argparse.Namespace, repo_root: Path) -> tuple[list[str], list[str]]:
    branch_lane, errs = _infer_branch_lane(repo_root)
    if branch_lane and args.lane != branch_lane:
        errs.append(f"[LaneScopeGate] Branch requires --lane={branch_lane}, got --lane={args.lane}")
    if args.changed_files_file is not None:
        return _load_changed_files_file(Path(args.changed_files_file)), errs
    if args.changed_files is not None:
        return [p.strip() for p in args.changed_files.split(",") if p.strip()], errs
    changed, git_errs = _discover_git_changed_files(repo_root, branch_lane)
    return changed, errs + git_errs


def run_cli(argv: list[str] | None = None) -> tuple[int, str]:
    parser = argparse.ArgumentParser(description="Run navi2 fail-closed governance gates.")
    parser.add_argument("--root", default=str(Path(__file__).resolve().parents[1]))
    parser.add_argument("--strict", action="store_true", help="Fail closed including SHA-256 governance & contract seals.")
    parser.add_argument("--check-hygiene", action="store_true", help="Run hygiene/caps/isolation checks without SHA-256 seal.")
    parser.add_argument("--lane", default="AG-0", help="Active lane ID (AG-0..AG-5).")
    parser.add_argument("--changed-files", default=None, help="Explicit comma-separated relative paths for LaneScopeGate.")
    parser.add_argument("--changed-files-file", default=None, help="Path to NUL/newline-delimited changed file list.")
    args = parser.parse_args(argv)
    if not args.strict and not args.check_hygiene:
        args.strict = True

    repo_root = Path(args.root).resolve()
    try:
        cfg = lock_rules.load_modules_config(repo_root)
    except Exception as exc:
        msg = f"[ModulesDAG] Failed to parse docs/structure/modules.json: {exc}"
        _write_audit_run(repo_root, {"status": "FAIL", "error": msg}, keep=10)
        return 1, f"=== navi2 gate_local (FAIL-CLOSED) ===\n  [FAIL] ModulesDAG\n    - {msg}\nRESULT: FAIL (1 violation(s))"

    changed_files, scope_pre_errs = _resolve_inputs(args, repo_root)
    files, walk_errs = gate_checks.iter_repo_files(repo_root)
    checks: dict[str, list[str]] = {}
    if args.strict:
        checks["LockRules"] = lock_rules.verify_protected(repo_root)
        if (repo_root / lock_rules.CONTRACTS_SUM_REL).exists() or lock_rules._contract_files(repo_root):
            checks["ContractsSeal"] = lock_rules.verify_contracts(repo_root)
    checks["ModulesDAG"] = gate_checks.check_modules_dag(cfg)
    checks["RootHygiene"] = gate_checks.check_root_hygiene(repo_root) + walk_errs
    checks["FileAndDocCaps"] = gate_checks.check_file_and_doc_caps(files, cfg)
    checks["LaneScopeGate"] = scope_pre_errs + gate_checks.check_lane_scope(cfg, args.lane, changed_files)
    checks["CrossVendorIsolationGate"] = gate_checks.check_cross_vendor_isolation(files)
    checks["WatchSafetyTokenScanGate"] = gate_watch_safety.check_watch_safety_tokens(files)
    checks["StoreComplianceGate"] = gate_checks.check_store_compliance(files)

    all_errors = [err for errs in checks.values() for err in errs]
    passed = not all_errors
    keep = int(cfg["caps"]["unit_pr"]["audit_history_keep"])
    _write_audit_run(
        repo_root,
        {"status": "PASS" if passed else "FAIL", "strict": args.strict, "lane": args.lane, "error_count": len(all_errors), "checks": checks},
        keep=keep,
    )
    lines = [f"=== navi2 gate_local ({'STRICT' if args.strict else 'HYGIENE'}, lane={args.lane}) ==="]
    for name, errs in checks.items():
        lines.append(f"  [{'PASS' if not errs else 'FAIL'}] {name}")
        lines.extend(f"    - {err}" for err in errs)
    lines.append(f"RESULT: {'PASS' if passed else 'FAIL'} ({len(all_errors)} violation(s))")
    return (0 if passed else 1), "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    code, report = run_cli(argv)
    print(report)
    return code


if __name__ == "__main__":
    sys.exit(main())
