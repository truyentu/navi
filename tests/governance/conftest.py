"""Shared fixtures & helpers for navi2 governance gate tests."""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))


def make_clean_repo(tmp_path: Path) -> Path:
    repo = tmp_path / "repo"
    for sub in ("docs/structure", "docs/roadmap/M0_wave0", "scripts", "contracts", "shared_status", ".github/workflows"):
        (repo / sub).mkdir(parents=True, exist_ok=True)
    shutil.copy2(REPO_ROOT / "docs/structure/modules.json", repo / "docs/structure/modules.json")
    (repo / "AGENTS.md").write_text("# AGENTS\nRule 1\n", encoding="utf-8", newline="\n")
    (repo / "CURRENT_STATE.md").write_text("# CURRENT_STATE\nOK\n", encoding="utf-8", newline="\n")
    (repo / "DEBT.md").write_text("# DEBT\nNone\n", encoding="utf-8", newline="\n")
    (repo / ".gitattributes").write_text("* text=auto eol=lf\n", encoding="utf-8", newline="\n")
    (repo / "docs/roadmap/M0_wave0/ACCEPTANCE.md").write_text("# ACCEPTANCE\nOK\n", encoding="utf-8", newline="\n")
    (repo / ".github/workflows/ci-gates.yml").write_text("name: ci\n", encoding="utf-8", newline="\n")
    for script in ("gate_local.py", "gate_checks.py", "gate_watch_safety.py", "lock_rules.py"):
        (repo / "scripts" / script).write_text("# stub\n", encoding="utf-8", newline="\n")
    return repo


def run_gate(repo: Path, extra_args: list[str] | None = None, strict: bool = True) -> tuple[int, str]:
    import gate_local  # noqa: PLC0415

    mode = ["--strict"] if strict else ["--check-hygiene"]
    args = mode + ["--root", str(repo)] + (extra_args if extra_args is not None else ["--lane=AG-0"])
    return gate_local.run_cli(args)
