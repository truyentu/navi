"""Anti-ZigZag route candidate ranker for Vietnam motorcycle navigation."""

from __future__ import annotations

import math
from typing import Any

ANTI_ZIGZAG_TIME_RATIO = 1.05


def count_maneuvers(trip: dict[str, Any]) -> int:
    """Count total turn maneuvers across all legs of a Valhalla trip."""
    return sum(len(leg.get("maneuvers") or []) for leg in (trip.get("legs") or []) if isinstance(leg, dict))


def has_valid_shape(trip: dict[str, Any]) -> bool:
    """Return True iff trip has at least one leg with a non-empty polyline6 shape."""
    legs = trip.get("legs")
    return isinstance(legs, list) and any(isinstance(leg, dict) and bool(leg.get("shape")) for leg in legs)


def extract_valhalla_trips(resp: dict[str, Any]) -> list[dict[str, Any]]:
    """Collect valid primary trip and alternates from a Valhalla /route JSON payload."""
    trips = [resp["trip"]] if isinstance(resp.get("trip"), dict) else []
    trips.extend(a["trip"] for a in (resp.get("alternates") or []) if isinstance(a, dict) and isinstance(a.get("trip"), dict))
    return [t for t in trips if has_valid_shape(t)]


def rank_trips(raw_trips: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], bool]:
    """Rank trip dicts by fewest maneuvers within 1.05x fastest time."""
    if not raw_trips:
        return [], False
    scored: list[tuple[float, int, int, dict[str, Any]]] = []
    for idx, trip in enumerate(raw_trips):
        summary = trip.get("summary")
        if not isinstance(summary, dict) or summary.get("time") is None:
            raise ValueError("Valhalla trip missing summary.time")
        t_sec = float(summary["time"])
        if not math.isfinite(t_sec) or t_sec < 0.0:
            raise ValueError("Valhalla trip has non-finite or negative summary.time")
        scored.append((t_sec, count_maneuvers(trip), idx, trip))
    max_s = min(item[0] for item in scored) * ANTI_ZIGZAG_TIME_RATIO
    eligible = sorted((x for x in scored if x[0] <= max_s), key=lambda x: (x[1], x[0], x[2]))
    slower = sorted((x for x in scored if x[0] > max_s), key=lambda x: (x[0], x[1], x[2]))
    ordered = eligible + slower
    return [item[3] for item in ordered], (ordered[0][2] != 0)


def rank_valhalla_trips(resp: dict[str, Any]) -> tuple[list[dict[str, Any]], bool]:
    return rank_trips(extract_valhalla_trips(resp))
