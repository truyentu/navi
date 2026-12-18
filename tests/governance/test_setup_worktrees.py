"""Governance tests for scripts/setup_worktrees.ps1 (DryRun, fail-closed & 5-lane bootstrap)."""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

from conftest import REPO_ROOT, make_clean_repo, run_gate

SCRIPT_PATH = REPO_ROOT / "scripts" / "setup_worktrees.ps1"
EXPECTED_LANES = [
    ("AG-1", "wt-backend", "lane/backend", "shared_status/LANE_BACKEND.md"),
    ("AG-2", "wt-core", "lane/core-rust", "shared_status/LANE_CORE.md"),
    ("AG-3", "wt-ios", "lane/mobile-ios", "shared_status/LANE_IOS.md"),
    ("AG-4", "wt-android", "lane/mobile-android", "shared_status/LANE_ANDROID.md"),
    ("AG-5", "wt-watches", "lane/watches-v1", "shared_status/LANE_WATCHES.md"),
]


def _git(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args], cwd=repo, capture_output=True, text=True, encoding="utf-8", check=False
    )


def _run_ps1(
    repo: Path | str,
    parent: Path | str,
    dry_run: bool = False,
    base_ref: str = "contracts-v1.0.0",
) -> subprocess.CompletedProcess[str]:
    pwsh = shutil.which("pwsh")
    assert pwsh is not None, "PowerShell 7 (pwsh) must be installed to test setup_worktrees.ps1"
    cmd = [pwsh, "-NoProfile", "-File", str(SCRIPT_PATH), "-RepoRoot", str(repo), "-WorktreeParent", str(parent), "-BaseRef", base_ref]
    if dry_run:
        cmd.append("-DryRun")
    return subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", check=False)


def _make_git_repo(tmp_path: Path, tag: bool = True, seal_real_scripts: bool = False) -> tuple[Path, Path]:
    repo = make_clean_repo(tmp_path)
    if seal_real_scripts:
        for name in ("gate_local.py", "gate_checks.py", "gate_watch_safety.py", "lock_rules.py"):
            shutil.copy2(REPO_ROOT / "scripts" / name, repo / "scripts" / name)
        (repo / "contracts" / "dummy.json").write_text('{"ok": true}\n', encoding="utf-8", newline="\n")
        import lock_rules  # noqa: PLC0415

        lock_rules.seal_contracts(repo)
        lock_rules.seal_protected(repo)
    assert _git(repo, "init", "-b", "main").returncode == 0
    for k, v in (("user.name", "Test AG-0"), ("user.email", "ag0@navi2.local"), ("commit.gpgsign", "false"), ("tag.gpgsign", "false")):
        assert _git(repo, "config", k, v).returncode == 0
    assert _git(repo, "add", "-A").returncode == 0
    assert _git(repo, "commit", "-m", "chore: seed M0").returncode == 0
    if tag:
        assert _git(repo, "tag", "-a", "contracts-v1.0.0", "-m", "Freeze contracts v1.0.0").returncode == 0
    return repo, tmp_path


def test_setup_worktrees_script_exists_and_under_120_lines() -> None:
    assert SCRIPT_PATH.is_file(), "scripts/setup_worktrees.ps1 must exist"
    lines = SCRIPT_PATH.read_text(encoding="utf-8").splitlines()
    assert len(lines) <= 120, f"setup_worktrees.ps1 exceeds 120-line cap: {len(lines)} lines"


def test_dry_run_plans_five_lanes_and_resolves_relative_pwd(tmp_path: Path) -> None:
    repo, parent = _make_git_repo(tmp_path, tag=False)
    (repo / "CURRENT_STATE.md").write_text("# dirty\n", encoding="utf-8", newline="\n")

    proc = _run_ps1(repo, parent, dry_run=True)
    assert proc.returncode == 0, f"DryRun failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
    for _, wt_name, branch, status_rel in EXPECTED_LANES:
        assert wt_name in proc.stdout and branch in proc.stdout and status_rel in proc.stdout
        assert not (parent / wt_name).exists() and not (repo / status_rel).exists()
    assert _git(repo, "branch", "--list", "lane/*").stdout.strip() == ""

    pwsh = shutil.which("pwsh")
    assert pwsh is not None
    rel_cmd = f'Set-Location -LiteralPath "{repo}"; & "{SCRIPT_PATH}" -DryRun -RepoRoot "." -WorktreeParent ".."'
    p_rel = subprocess.run([pwsh, "-NoProfile", "-Command", rel_cmd], capture_output=True, text=True, encoding="utf-8", check=False)
    assert p_rel.returncode == 0, f"Relative Set-Location DryRun failed:\n{p_rel.stdout}\n{p_rel.stderr}"
    assert str(parent / "wt-backend") in p_rel.stdout


def test_live_mode_fails_closed_when_dirty_missing_tag_wrong_branch_or_bad_ref(tmp_path: Path) -> None:
    repo, parent = _make_git_repo(tmp_path, tag=False)
    p_bad_ref = _run_ps1(repo, parent, dry_run=True, base_ref="--help")
    assert p_bad_ref.returncode == 1 and "[FAIL]" in p_bad_ref.stderr and "Invalid BaseRef" in p_bad_ref.stderr

    p_no_tag = _run_ps1(repo, parent, dry_run=False)
    assert p_no_tag.returncode == 1 and "[FAIL]" in p_no_tag.stderr and "BaseRef" in p_no_tag.stderr

    assert _git(repo, "tag", "-a", "contracts-v1.0.0", "-m", "tag").returncode == 0
    (repo / "CURRENT_STATE.md").write_text("# dirty\n", encoding="utf-8", newline="\n")
    p_dirty = _run_ps1(repo, parent, dry_run=False)
    assert p_dirty.returncode == 1 and "[FAIL]" in p_dirty.stderr and "clean" in p_dirty.stderr.lower()

    assert _git(repo, "checkout", "--", "CURRENT_STATE.md").returncode == 0
    assert _git(repo, "checkout", "-b", "feature/not-main").returncode == 0
    p_branch = _run_ps1(repo, parent, dry_run=False)
    assert p_branch.returncode == 1 and "[FAIL]" in p_branch.stderr and "main" in p_branch.stderr
    for _, wt_name, _, _ in EXPECTED_LANES:
        assert not (parent / wt_name).exists()


def test_live_mode_creates_five_worktrees_and_seeds_pass_full_9_of_9_gate(tmp_path: Path) -> None:
    repo, parent = _make_git_repo(tmp_path, tag=True, seal_real_scripts=True)
    tag_sha = _git(repo, "rev-parse", "contracts-v1.0.0^{commit}").stdout.strip()

    proc = _run_ps1(repo, parent, dry_run=False)
    assert proc.returncode == 0, f"Live setup failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"

    for lane_id, wt_name, branch, status_rel in EXPECTED_LANES:
        wt_dir = parent / wt_name
        assert wt_dir.is_dir() and not (repo / status_rel).exists()
        assert _git(wt_dir, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip() == branch
        assert _git(wt_dir, "rev-parse", "HEAD").stdout.strip() == tag_sha

        seed_file = wt_dir / status_rel
        raw = seed_file.read_bytes()
        assert not raw.startswith(b"\xef\xbb\xbf") and b"\r\n" not in raw
        text = raw.decode("utf-8")
        assert len(text.splitlines()) <= 100
        for token in (branch, f"--lane={lane_id}", "Completed Units", "In Progress / Blockers", "Contract Change Requests", "Out-of-Scope Debt Spotted"):
            assert token in text

        code, report = run_gate(wt_dir, [f"--lane={lane_id}"], strict=True)
        assert code == 0 and "[PASS] ContractsSeal" in report, f"gate_local failed in {wt_name}:\n{report}"

    # Reject running setup_worktrees.ps1 from a linked worktree as RepoRoot
    p_linked = _run_ps1(parent / "wt-backend", tmp_path, dry_run=True)
    assert p_linked.returncode == 1 and "primary git repository root" in p_linked.stderr


def test_fails_closed_on_collisions_nesting_stale_worktree_and_df_ref(tmp_path: Path) -> None:
    non_git = tmp_path / "not_a_repo"
    non_git.mkdir()
    assert _run_ps1(non_git, tmp_path, dry_run=True).returncode == 1

    repo, parent = _make_git_repo(tmp_path, tag=True)
    assert _run_ps1(repo, repo, dry_run=True).returncode == 1
    assert _run_ps1(repo, repo / "docs", dry_run=True).returncode == 1

    # Directory collision
    collision = parent / "wt-backend"
    collision.mkdir()
    sentinel = collision / "keep.txt"
    sentinel.write_text("preserve", encoding="utf-8")
    assert _run_ps1(repo, parent, dry_run=True).returncode == 1
    assert _run_ps1(repo, parent, dry_run=False).returncode == 1
    assert sentinel.read_text(encoding="utf-8") == "preserve"
    shutil.rmtree(collision)

    # Stale registered worktree (directory deleted manually without git worktree prune)
    stale_wt = parent / "wt-core"
    assert _git(repo, "worktree", "add", str(stale_wt), "-b", "tmp/stale", "contracts-v1.0.0").returncode == 0
    shutil.rmtree(stale_wt)
    p_stale_dry = _run_ps1(repo, parent, dry_run=True)
    p_stale_live = _run_ps1(repo, parent, dry_run=False)
    assert p_stale_dry.returncode == 1 and "already registered" in p_stale_dry.stderr
    assert p_stale_live.returncode == 1 and not (parent / "wt-backend").exists()
    assert _git(repo, "worktree", "prune").returncode == 0
    assert _git(repo, "branch", "-D", "tmp/stale").returncode == 0

    # D/F ref conflict (lane/core-rust/wip blocks creating lane/core-rust) in both DryRun and live
    assert _git(repo, "branch", "lane/core-rust/wip", "contracts-v1.0.0").returncode == 0
    assert _run_ps1(repo, parent, dry_run=True).returncode == 1
    assert _run_ps1(repo, parent, dry_run=False).returncode == 1
    assert not (parent / "wt-backend").exists()
