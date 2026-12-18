"""Golden Trace Replay CLI & orchestrator for AntiFakeNavTelemetryGate (M0-U4)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

TRACES_DIR = Path(__file__).resolve().parent
if str(TRACES_DIR) not in sys.path:
    sys.path.insert(0, str(TRACES_DIR))

from watch_sim import VirtualWatchSim  # noqa: E402


def load_profiles(path: Path | None = None) -> list[dict[str, Any]]:
    target = path or (TRACES_DIR / "sample_profiles.json")
    if target.is_dir():
        return [json.loads(p.read_text(encoding="utf-8")) for p in sorted(target.rglob("*.json"))]
    data = json.loads(target.read_text(encoding="utf-8"))
    return data if isinstance(data, list) else [data]


def load_trace(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def replay_events(events: list[dict[str, Any]], profile: dict[str, Any]) -> dict[str, Any]:
    return VirtualWatchSim(profile).run(events)


def run_all_traces(profiles_path: Path | None = None) -> list[dict[str, Any]]:
    profiles = load_profiles(profiles_path)
    return [replay_events(load_trace(tp), prof) for tp in sorted(TRACES_DIR.glob("trace_*.jsonl")) for prof in profiles]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Replay VN golden traces across virtual watch profiles.")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--trace", type=Path, default=None)
    parser.add_argument("--profiles", type=Path, default=None)
    args = parser.parse_args(argv)
    if args.all or not args.trace:
        results = run_all_traces(args.profiles)
    else:
        results = [replay_events(load_trace(args.trace), pr) for pr in load_profiles(args.profiles)]
    passed = sum(1 for r in results if r["passed"])
    print(f"Golden Trace Replay: {passed}/{len(results)} PASS")
    for r in results:
        if not r["passed"]:
            print(f"  [FAIL] {r['trace_id']} @ {r['model_id']}: {r['violations']}")
    return 0 if passed == len(results) and results else 1


if __name__ == "__main__":
    sys.exit(main())
