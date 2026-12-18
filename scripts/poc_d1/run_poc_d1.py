"""PoC-D1 CLI Runner & Fail-Closed Verifier (M0-U2 / G0-3)."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from poc_d1_eval import (  # noqa: E402
    _bbox_tile_ids,
    _build_route_req,
    _check_motorway_edges,
    _preprocess_query,
    _rank_candidates,
    _tile_rel_path,
    eval_meilisearch,
    eval_routes,
    measure_province_packs,
)


def current_pbf_tools_sha256() -> str:
    return hashlib.sha256((Path(__file__).resolve().parent / "vn_pbf_tools.py").read_bytes()).hexdigest()


def verify_results(results_path: Path, check_report: bool = True) -> int:
    data = json.loads(results_path.read_text(encoding="utf-8"))
    patched = data["patched_routes"]
    details = patched.get("details", [])
    packs = data["province_packs"]
    pack_rows = packs.get("packs", [])
    meili = data["meilisearch"]
    patch_stats = data.get("patch_stats", {})
    all_50_ok = (
        len(details) == 50
        and all(
            d.get("status") == "PASS"
            and d.get("traced_edges_count", 0) > 0
            and not d.get("motorway_hits")
            and d.get("anti_zigzag_ok") is True
            for d in details
        )
    )
    all_34_ok = (
        len(pack_rows) == 34
        and all(p.get("valhalla_gz_mb", 0) > 0 and p.get("l2_gz_mb", 0) > 0 for p in pack_rows)
    )
    expected_sha = current_pbf_tools_sha256()
    sha_ok = patch_stats.get("vn_pbf_tools_sha256") == expected_sha
    report_ok = (not check_report) or (REPO_ROOT / "docs/plans/m0-u2-poc-d1-report.md").is_file()
    checks = [
        ("Patched mode == patched-vn & 50/50 details PASS (traced_edges>0)", patched.get("mode") == "patched-vn" and patched.get("passed") == 50 and all_50_ok),
        ("0 HTTP 442 errors on patched", patched.get("error_442_count") == 0),
        ("0 motorway/tunnel/elevated violations on patched", patched.get("motorway_violation_routes") == 0),
        ("0 Anti-ZigZag failures", patched.get("zigzag_failures") == 0),
        ("34 province packs measured (L2+L1+L0 & L2-only > 0)", packs.get("province_count") == 34 and all_34_ok),
        ("Meilisearch 500q strict Recall@5 >= 0.85", meili.get("total") == 500 and meili.get("recall_at_5", 0) >= 0.85),
        ("Zero code-artifact drift (vn_pbf_tools.py SHA-256 matches)", sha_ok),
        ("Report docs/plans/m0-u2-poc-d1-report.md present", report_ok),
    ]
    failed = 0
    for label, ok in checks:
        print(f"  [{'PASS' if ok else 'FAIL'}] {label}")
        if not ok:
            failed += 1
    return 0 if failed == 0 else 1


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="PoC-D1 evaluator & verifier.")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--results", default=str(REPO_ROOT / "debug_output/poc-d1/poc_d1_results.json"))
    ap.add_argument("--routes-url", default="")
    ap.add_argument("--route-mode", choices=["baseline-moto", "baseline-scooter", "patched-vn"], default="patched-vn")
    ap.add_argument("--tiles-dir", default="")
    ap.add_argument("--poi-jsonl", default="")
    ap.add_argument("--meili-url", default="")
    ap.add_argument("--out", default="")
    args = ap.parse_args(argv)
    if args.verify:
        return verify_results(Path(args.results))
    if args.routes_url:
        res = eval_routes(args.routes_url, REPO_ROOT / "tests/poc_d1/vn_50_routes.json", args.route_mode)
    elif args.tiles_dir:
        poi = Path(args.poi_jsonl) if args.poi_jsonl else None
        res = measure_province_packs(Path(args.tiles_dir), poi_jsonl=poi)
    elif args.meili_url:
        res = eval_meilisearch(args.meili_url, REPO_ROOT / "tests/poc_d1/vn_500_queries.json")
    else:
        ap.error("Specify --verify, --routes-url, --tiles-dir, or --meili-url")
    text = json.dumps(res, indent=2, ensure_ascii=False)
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(text, encoding="utf-8")
        print(f"Wrote summary -> {args.out}")
    else:
        print(text)
    return 0


__all__ = [
    "_bbox_tile_ids", "_build_route_req", "_check_motorway_edges",
    "_preprocess_query", "_rank_candidates", "_tile_rel_path",
    "current_pbf_tools_sha256", "eval_meilisearch", "eval_routes",
    "main", "measure_province_packs", "verify_results",
]

if __name__ == "__main__":
    sys.exit(main())
