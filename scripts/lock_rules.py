"""SHA-256 governance & contracts sealing, strict verification, and audit pruning."""

from __future__ import annotations

import argparse
import hashlib
import json
import posixpath
import re
import shutil
import sys
from pathlib import Path

PROTECTED_SUM_REL = Path(".audit/protected_checksums.sha256")
CONTRACTS_SUM_REL = Path("contracts/CONTRACTS_SHA256.txt")
MODULES_JSON_REL = Path("docs/structure/modules.json")
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
BINARY_EXTS = {".bin", ".png", ".jpg", ".rpk", ".hap", ".app", ".zab", ".iq"}


def sha256_file(path: Path) -> str:
    data = path.read_bytes()
    is_bin = path.suffix.lower() in BINARY_EXTS or b"\x00" in data[:8192]
    return hashlib.sha256(data if is_bin else data.replace(b"\r\n", b"\n")).hexdigest()


def load_modules_config(repo_root: Path) -> dict:
    return json.loads((repo_root / MODULES_JSON_REL).read_text(encoding="utf-8"))


def _parse_checksums(path: Path, tag: str) -> tuple[dict[str, str], list[str]]:
    entries, errors = {}, []
    for idx, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2 or not HEX64_RE.match(parts[0].lower()):
            errors.append(f"[{tag}] Malformed checksum line {idx} in {path.name}")
            continue
        raw_p = parts[1].replace("\\", "/").strip()
        bad_raw = not raw_p or raw_p.startswith("/") or bool(re.match(r"^[A-Za-z]:", raw_p)) or ".." in raw_p.split("/")
        norm = "" if bad_raw else posixpath.normpath(raw_p)
        if not norm or norm in {".", ".."} or norm.startswith("../") or norm in entries:
            errors.append(f"[{tag}] Unsafe or duplicate path on line {idx}: {parts[1]}")
            continue
        entries[norm] = parts[0].lower()
    return entries, errors


def _write_manifest(out_path: Path, header: str, root: Path, rels: list[str]) -> Path:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    lines = [header] + [f"{sha256_file(root / r)}  {r}" for r in rels]
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    return out_path


def _verify_entries(root: Path, recorded: dict[str, str], tag: str) -> list[str]:
    errs: list[str] = []
    for rel, expected in sorted(recorded.items()):
        target = root / rel
        if not target.is_file():
            errs.append(f"[{tag}] Sealed file deleted: {rel}")
        elif (actual := sha256_file(target)) != expected:
            errs.append(f"[{tag}] SHA-256 mismatch for {rel}: expected {expected[:12]}, got {actual[:12]}")
    return errs


def seal_protected(repo_root: Path) -> Path:
    iso = load_modules_config(repo_root)["isolation_rules"]
    optional = set(iso.get("optional_until_frozen_files", []))
    rels: list[str] = []
    for rel in sorted(iso["protected_governance_files"]):
        if (repo_root / rel).is_file():
            rels.append(rel)
        elif rel not in optional:
            raise FileNotFoundError(f"Required protected governance file missing: {rel}")
    return _write_manifest(repo_root / PROTECTED_SUM_REL, "# Sealed by scripts/lock_rules.py — DO NOT EDIT MANUALLY", repo_root, rels)


def verify_protected(repo_root: Path) -> list[str]:
    sum_path = repo_root / PROTECTED_SUM_REL
    if not sum_path.is_file():
        return [f"[LockRules] Missing {PROTECTED_SUM_REL.as_posix()} (run `python scripts/lock_rules.py --seal` after R3 owner approval)."]
    iso = load_modules_config(repo_root)["isolation_rules"]
    optional = set(iso.get("optional_until_frozen_files", []))
    recorded, errors = _parse_checksums(sum_path, "LockRules")
    if not recorded and not errors:
        return [f"[LockRules] Empty checksum manifest: {PROTECTED_SUM_REL.as_posix()}"]
    errors.extend(_verify_entries(repo_root, recorded, "LockRules"))
    for rel in sorted(iso["protected_governance_files"]):
        exists = (repo_root / rel).is_file()
        if not exists and rel not in optional:
            errors.append(f"[LockRules] Required protected file missing: {rel}")
        elif exists and rel not in recorded:
            errors.append(f"[LockRules] Existing protected file is not sealed: {rel}")
    return errors


def _contract_files(repo_root: Path) -> list[str]:
    cdir, skip = repo_root / "contracts", CONTRACTS_SUM_REL.as_posix()
    return sorted(p.relative_to(repo_root).as_posix() for p in cdir.rglob("*") if p.is_file() and p.relative_to(repo_root).as_posix() != skip) if cdir.is_dir() else []


def seal_contracts(repo_root: Path) -> Path:
    rels = _contract_files(repo_root)
    if not rels:
        raise ValueError("Cannot seal empty contracts/ directory.")
    return _write_manifest(repo_root / CONTRACTS_SUM_REL, "# Sealed contracts SHA-256 manifest", repo_root, rels)


def verify_contracts(repo_root: Path) -> list[str]:
    sum_path = repo_root / CONTRACTS_SUM_REL
    if not sum_path.is_file():
        return [f"[ContractsSeal] Missing {CONTRACTS_SUM_REL.as_posix()}"]
    recorded, errors = _parse_checksums(sum_path, "ContractsSeal")
    if not recorded and not errors:
        errors.append(f"[ContractsSeal] Empty contracts manifest: {CONTRACTS_SUM_REL.as_posix()}")
    errors.extend(f"[ContractsSeal] Unsealed contract file: {r}" for r in sorted(set(_contract_files(repo_root)) - set(recorded)))
    return errors + _verify_entries(repo_root, recorded, "ContractsSeal")


def prune_audit_runs(repo_root: Path, keep: int | None = None) -> int:
    keep = int(load_modules_config(repo_root)["caps"]["unit_pr"]["audit_history_keep"]) if keep is None else keep
    runs_dir = repo_root / ".audit" / "runs"
    runs = sorted(p for p in runs_dir.iterdir() if p.is_dir()) if runs_dir.is_dir() else []
    excess = max(0, len(runs) - keep)
    for old_dir in runs[:excess]:
        shutil.rmtree(old_dir)
    return excess


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description="Manage SHA-256 governance seals.")
    p.add_argument("--root", default=str(Path(__file__).resolve().parents[1]))
    for flag in ("--seal", "--verify", "--seal-contracts", "--verify-contracts", "--prune"):
        p.add_argument(flag, action="store_true")
    a = p.parse_args(argv)
    root = Path(a.root).resolve()
    if a.seal or a.seal_contracts or a.prune:
        print(f"Sealed -> {seal_protected(root)}" if a.seal else (f"Sealed -> {seal_contracts(root)}" if a.seal_contracts else f"Pruned {prune_audit_runs(root)} run(s)."))
        return 0
    errs = verify_contracts(root) if a.verify_contracts else verify_protected(root)
    if errs:
        print("\n".join(errs))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
