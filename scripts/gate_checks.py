"""Modular fail-closed structural, hygiene, isolation, and store-compliance checks."""

from __future__ import annotations

import os
import posixpath
import re
import unicodedata
from pathlib import Path

IGNORED_DIRS = {
    ".git", ".audit", ".pytest_cache", "__pycache__", "debug_output",
    "node_modules", "target", ".gradle", "dist", "build", ".venv", "venv", ".idea",
}
ALLOWED_ROOT_FILES = {
    "AGENTS.md", "CURRENT_STATE.md", "DEBT.md", "gmap.md",
    ".gitignore", ".gitattributes", "README.md", "LICENSE",
}
ALLOWED_ROOT_DIRS = {
    ".git", ".github", ".audit", ".pytest_cache", ".venv", "venv", ".idea",
    "debug_output", "docs", "contracts", "sim-mock", "core-rust", "profiles",
    "adapters", "watches", "mobile-ios", "mobile-android", "backend",
    "shared_status", "scripts", "tests",
}
CODE_EXTS = {
    ".rs", ".py", ".js", ".mjs", ".cjs", ".ts", ".ets", ".mc",
    ".swift", ".kt", ".java", ".ux", ".hml", ".css", ".lua", ".sh", ".ps1", ".sql",
}
MANIFEST_NAMES = {
    "cargo.toml", "cargo.lock", "package.swift", "package.resolved",
    "build.gradle", "build.gradle.kts", "package.json", "package-lock.json",
    "pnpm-lock.yaml", "yarn.lock", "pyproject.toml", "license",
}
VENDOR_NAMES = ("xiaomi", "huawei", "amazfit", "garmin", "wearos")
DIRECT_FLAVOR_RE = re.compile(r"^mobile-android/(?:[^/]+/)?src/(?:directappgallery|appgallery)/", re.IGNORECASE)
PAY_RE = re.compile(
    r"nhập mã quà tặng|nhập mã kích hoạt|mã kích hoạt|nhập mã chuyển khoản|chuyển khoản|\bvietqr\b",
    re.IGNORECASE,
)
RAW_ERR_STR_RE = re.compile(
    r"""["'][^"'\n]*(?:NSURLErrorDomain|RPK_PREPARE_TIMEOUT|MICRO_PAYMENTS_RESTRICTED_TITLE)[^"'\n]*["']"""
)
LEAK_RE = re.compile(r"Users[/\\]brand|OneDrive", re.IGNORECASE)
GPL_RE = re.compile(r"\b(?:AGPL[-_ ]?3\.0|AGPLv3|GPL[-_ ]?[23]\.0|GPLv[23]|GNU General Public License)\b", re.IGNORECASE)


def iter_repo_files(repo_root: Path) -> tuple[list[tuple[str, Path]], list[str]]:
    results: list[tuple[str, Path]] = []
    errors: list[str] = []
    resolved_root = repo_root.resolve()
    for dirpath, dirnames, filenames in os.walk(repo_root, followlinks=False):
        cur = Path(dirpath)
        kept_dirs: list[str] = []
        for d in sorted(dirnames):
            if d in IGNORED_DIRS:
                continue
            dpath = cur / d
            if dpath.is_symlink():
                errors.append(f"[RootHygiene] Symlink directory forbidden: {dpath.relative_to(repo_root).as_posix()}")
                continue
            kept_dirs.append(d)
        dirnames[:] = kept_dirs
        for name in sorted(filenames):
            full = cur / name
            rel = full.relative_to(repo_root).as_posix()
            if full.is_symlink():
                try:
                    target = full.resolve(strict=True)
                    target.relative_to(resolved_root)
                except (OSError, ValueError):
                    errors.append(f"[RootHygiene] Broken or escaping symlink: {rel}")
                    continue
            results.append((rel, full))
    return results, errors


def _read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def _glob_to_regex(pattern: str) -> re.Pattern[str]:
    escaped = re.escape(pattern).replace(r"\*\*/", "(?:.*/)?").replace(r"\*\*", ".*").replace(r"\*", "[^/]*")
    return re.compile(f"^{escaped}$")


def check_modules_dag(cfg: dict) -> list[str]:
    errors: list[str] = []
    raw_mods = cfg.get("modules", [])
    if not raw_mods:
        return ["[ModulesDAG] modules.json defines 0 modules"]
    modules: dict[str, dict] = {}
    for mod in raw_mods:
        mid = mod.get("id")
        if not isinstance(mid, str) or not mid:
            errors.append("[ModulesDAG] Module missing valid string 'id'")
        elif mid in modules:
            errors.append(f"[ModulesDAG] Duplicate module id: {mid}")
        else:
            modules[mid] = mod
    for mod_id, mod in modules.items():
        for dep in mod.get("depends_on", []):
            if dep not in modules:
                errors.append(f"[ModulesDAG] {mod_id} depends on unknown module {dep}")
    for src, dst in cfg.get("isolation_rules", {}).get("forbid_edges", []):
        if src in modules and dst in modules[src].get("depends_on", []):
            errors.append(f"[ModulesDAG] Forbidden edge present: {src} -> {dst}")
    color: dict[str, int] = {}

    def dfs(node: str) -> None:
        color[node] = 1
        for dep in modules[node].get("depends_on", []):
            if dep not in modules:
                continue
            if color.get(dep) == 1:
                errors.append(f"[ModulesDAG] Dependency cycle detected: {node} -> {dep}")
            elif dep not in color:
                dfs(dep)
        color[node] = 2

    for mod_id in sorted(modules):
        if mod_id not in color:
            dfs(mod_id)
    return errors


def check_root_hygiene(repo_root: Path) -> list[str]:
    errors: list[str] = []
    for entry in sorted(repo_root.iterdir()):
        name = entry.name
        if entry.is_symlink():
            errors.append(f"[RootHygiene] Symlink forbidden at repo root: {name}")
        elif name == ".git":
            if entry.is_file() and not _read_text(entry).lstrip().startswith("gitdir:"):
                errors.append("[RootHygiene] Root .git file is not a valid git worktree pointer")
        elif entry.is_dir():
            if name not in ALLOWED_ROOT_DIRS:
                errors.append(f"[RootHygiene] Unauthorized root directory: {name}")
        elif entry.is_file():
            if name not in ALLOWED_ROOT_FILES:
                errors.append(f"[RootHygiene] Unauthorized root file (move to debug_output/): {name}")
        else:
            errors.append(f"[RootHygiene] Unknown root entry type: {name}")
    return errors


def _line_cap_for_file(rel: str, caps: dict) -> int | None:
    doc_caps, file_caps = caps["doc_lines"], caps["file_lines"]
    if rel in doc_caps:
        return int(doc_caps[rel])
    if re.match(r"^shared_status/LANE_[^/]+\.md$", rel):
        return int(doc_caps["shared_status_lane_md"])
    if re.match(r"^docs/lanes/[^/]+\.md$", rel):
        return int(doc_caps["docs_lane_brief_md"])
    if re.match(r"^docs/roadmap/M[^/]+/(PLAN|TASKS|ACCEPTANCE)\.md$", rel):
        return int(doc_caps["milestone_trio_md"])
    suffix = Path(rel).suffix.lower()
    if rel.startswith("contracts/") and suffix not in {".bin", ".png"} and not rel.endswith("CONTRACTS_SHA256.txt"):
        return int(file_caps["contracts"])
    if suffix == ".sql":
        return int(file_caps["db_schema"])
    if rel.startswith("core-rust/") and suffix == ".rs":
        return int(file_caps["rust_core"])
    if (rel.startswith(("mobile-ios/", "mobile-android/")) and suffix in {".swift", ".kt", ".java"}) or (
        rel.startswith("watches/") and suffix in {".ux", ".hml", ".css"}
    ):
        return int(file_caps["mobile_and_watch_ui"])
    if rel.startswith(("adapters/", "backend/", "watches/", "scripts/", "tests/", "sim-mock/")) and suffix in CODE_EXTS:
        return int(file_caps["adapter_service_backend_watch"])
    return None


def check_file_and_doc_caps(files: list[tuple[str, Path]], cfg: dict) -> list[str]:
    errors: list[str] = []
    caps = cfg["caps"]
    hw_max_bytes = int(caps["file_bytes"]["huawei_lite_js_max_bytes"])
    for rel, path in files:
        if rel.startswith("watches/huawei-lite-js/") and path.suffix.lower() == ".js":
            if (size := path.stat().st_size) > hw_max_bytes:
                errors.append(f"[FileCap] {rel} is {size} bytes (max {hw_max_bytes} bytes)")
        cap = _line_cap_for_file(rel, caps)
        if cap is not None:
            line_count = len(_read_text(path).splitlines())
            if line_count > cap:
                errors.append(f"[FileCap] {rel} has {line_count} lines (max {cap})")
    return errors


def check_lane_scope(cfg: dict, lane: str, changed_files: list[str]) -> list[str]:
    scopes = cfg.get("lane_write_scopes", {})
    if lane not in scopes:
        return [f"[LaneScopeGate] Unknown lane: {lane}"]
    matchers = [_glob_to_regex(pat) for pat in scopes[lane]]
    errors: list[str] = []
    for raw in changed_files:
        p = raw.replace("\\", "/").strip()
        if not p:
            continue
        while p.startswith("./"):
            p = p[2:]
        if p.startswith("/") or re.match(r"^[A-Za-z]:", p) or ".." in p.split("/"):
            errors.append(f"[LaneScopeGate] Unsafe or traversal path rejected: {raw}")
            continue
        norm = posixpath.normpath(p)
        if not any(m.match(norm) for m in matchers):
            errors.append(f"[LaneScopeGate] Lane {lane} modified out-of-scope file: {norm}")
    return errors


def check_cross_vendor_isolation(files: list[tuple[str, Path]]) -> list[str]:
    errors: list[str] = []
    for rel, path in files:
        if path.suffix.lower() not in CODE_EXTS and path.name.lower() not in MANIFEST_NAMES:
            continue
        text = _read_text(path)
        low = text.lower()
        if rel.startswith("adapters/"):
            adapter_dir = rel.split("/")[1].lower()
            own = next((v for v in VENDOR_NAMES if v in adapter_dir), None)
            for other in VENDOR_NAMES:
                if own and other != own and re.search(rf"(?:\b{other}[_./-]|import\s+\w*{other}\w*)", text, re.IGNORECASE):
                    errors.append(f"[CrossVendorIsolationGate] {rel} references foreign vendor '{other}'")
        elif rel.startswith("watches/huawei-shared-core/") and path.suffix.lower() in {".ts", ".js", ".ets"}:
            if re.search(r"@(?:system|ohos|kit)\.|wearengine", low):
                errors.append(f"[CrossVendorIsolationGate] {rel} (M15 zero-SDK core) imports platform SDK")
        elif rel.startswith("watches/huawei-lite-js/"):
            if re.search(r"huawei-next-arkts|@(?:kit|ohos)\.wearengine|xiaomi-|amazfit-|garmin-|wearos-", low):
                errors.append(f"[CrossVendorIsolationGate] {rel} references foreign watch/ArkTS module")
        elif rel.startswith("watches/huawei-next-arkts/") and re.search(
            r"huawei-lite-js|xiaomi-|amazfit-|garmin-|wearos-", low
        ):
            errors.append(f"[CrossVendorIsolationGate] {rel} references foreign watch/Lite module")
        elif rel.startswith("watches/"):
            own_dir = rel.split("/")[1].lower()
            own = next((v for v in VENDOR_NAMES if v in own_dir), None)
            for other in VENDOR_NAMES:
                if own and other != own and re.search(rf"\b{other}-", low):
                    errors.append(f"[CrossVendorIsolationGate] {rel} references foreign watch ecosystem '{other}'")
    return errors


def check_store_compliance(files: list[tuple[str, Path]]) -> list[str]:
    errors: list[str] = []
    for rel, path in files:
        if rel.startswith(("docs/", "tests/", "scripts/", "shared_status/")):
            continue
        text = unicodedata.normalize("NFC", _read_text(path))
        is_direct_android = bool(DIRECT_FLAVOR_RE.match(rel))
        if rel.startswith(("mobile-ios/", "mobile-android/")):
            if not is_direct_android and PAY_RE.search(text):
                errors.append(f"[StoreComplianceGate] {rel} contains forbidden external-payment text on Store build")
            if RAW_ERR_STR_RE.search(text):
                errors.append(f"[StoreComplianceGate] {rel} exposes raw unlocalized system error string")
        if rel.startswith(("core-rust/", "mobile-ios/", "mobile-android/", "adapters/", "watches/", "backend/", "contracts/", "profiles/", "sim-mock/")):
            if LEAK_RE.search(text):
                errors.append(f"[StoreComplianceGate] {rel} leaks local developer filesystem path")
        if path.name.lower() in MANIFEST_NAMES and GPL_RE.search(text):
            errors.append(f"[StoreComplianceGate] {rel} declares forbidden AGPL/GPL dependency")
        elif path.suffix.lower() in CODE_EXTS and re.search(r"SPDX-License-Identifier\s*:[^\n]*\b(?:AGPL|GPL)\b", text, re.IGNORECASE):
            errors.append(f"[StoreComplianceGate] {rel} has forbidden AGPL/GPL SPDX license header")
    return errors
