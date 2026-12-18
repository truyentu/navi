"""3-Tier Anti-442 escalation (35m -> 150m -> 400m + WalkLastMile) for Valhalla-VN."""

from __future__ import annotations

import math
from typing import Any, Callable

VALHALLA_NO_PATH_CODES, VALHALLA_HARD_NO_PATH_CODES = frozenset({442, 171, 170}), frozenset({154})
TIER_RADII_M = {1: 35, 2: 150, 3: 400}
WALK_LAST_MILE_THRESHOLD_M, WALK_ALWAYS_THRESHOLD_M = 15.0, 50.0
MODE_TO_COSTING = {"motorcycle": "motorcycle", "car": "auto", "walk": "pedestrian"}
WALK_STEP_NAME_VI = "Đi bộ đoạn cuối vào điểm đến"


class RouteNoPathError(Exception):
    def __init__(self, upstream_code: int = 442) -> None:
        super().__init__(f"No path found (upstream={upstream_code})")
        self.upstream_code = upstream_code


class UpstreamUnavailableError(Exception):
    def __init__(self, error_code: str = "NET_SERVER_ERROR", retry_after_s: int = 5) -> None:
        super().__init__(f"Upstream unavailable ({error_code})")
        self.error_code, self.retry_after_s = error_code, retry_after_s


def haversine_m(pt_a: tuple[float, float], pt_b: tuple[float, float]) -> float:
    lat1, lon1 = math.radians(pt_a[0]), math.radians(pt_a[1])
    lat2, lon2 = math.radians(pt_b[0]), math.radians(pt_b[1])
    hav = math.sin((lat2 - lat1) / 2.0) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2.0) ** 2
    return 2.0 * 6_371_000.0 * math.asin(min(1.0, math.sqrt(hav)))


def build_valhalla_request(req: dict[str, Any], tier: int) -> dict[str, Any]:
    """Build Valhalla /route payload for a tier (pure motorcycle costing, no scooter bypass)."""
    mode, req_radius = str(req["mode"]), int(req.get("search_radius_m", 35))
    costing, radius = MODE_TO_COSTING[mode], (req_radius if tier == 1 else max(TIER_RADII_M[tier], req_radius))
    points = [req["origin"], *(req.get("via_points") or []), req["destination"]]
    locations: list[dict[str, Any]] = []
    for idx, pt in enumerate(points):
        loc: dict[str, Any] = {"lat": float(pt["lat"]), "lon": float(pt["lon"]), "radius": radius, "search_cutoff": 35000}
        if tier == 1 and idx == 0 and req.get("heading_deg") is not None:
            loc["heading"], loc["heading_tolerance"] = int(req["heading_deg"]), int(req.get("heading_tolerance_deg", 60))
        if tier >= 3:
            loc["minimum_reachability"] = 200
            if mode != "walk":
                loc["search_filter"] = {"min_road_class": "residential"}
        locations.append(loc)
    if mode == "motorcycle":
        pm = bool(req.get("prefer_main_roads", False))
        opts: dict[str, Any] = {
            "use_highways": 0.15, "use_tolls": 0.0, "top_speed": 60, "shortest": False,
            "use_trails": (0.05 if pm else 0.25) if tier == 1 else 0.8,
            "maneuver_penalty": 18 if pm else 12, "alley_penalty": 40 if pm else 10,
            "destination_only_penalty": 30 if tier == 1 else 0,
            **({"private_access_penalty": 0} if tier >= 2 else {}),
            **({"use_tracks": 0.8} if tier >= 3 else {}),
        }
    elif mode == "car":
        opts = {"maneuver_penalty": 12, "shortest": False, **({"private_access_penalty": 0} if tier >= 2 else {})}
    else:
        opts = {"walking_speed": 4.8}
    return {
        "costing": costing, "alternates": 0 if len(points) > 2 else int(req.get("alternates", 2)),
        "costing_options": {costing: opts}, "locations": locations,
        "directions_options": {"units": "kilometers", "language": "vi-VN"},
    }


def execute_anti_442(
    req: dict[str, Any], call_valhalla: Callable[[dict[str, Any]], tuple[int, dict[str, Any]]]
) -> tuple[dict[str, Any], int]:
    """Run 3-Tier Anti-442 escalation from requested tier up to Tier 3."""
    saw_no_path = False
    for tier in range(min(3, max(1, int(req.get("anti_442_tier", 1)))), 4):
        status, body = call_valhalla(build_valhalla_request(req, tier))
        if status == 200 and isinstance(body, dict) and isinstance(body.get("trip"), dict):
            return body, tier
        err_code = body.get("error_code") if isinstance(body, dict) else None
        if status == 400 and isinstance(err_code, int) and err_code in VALHALLA_NO_PATH_CODES:
            saw_no_path = True
            continue
        if status == 400 and isinstance(err_code, int) and err_code in VALHALLA_HARD_NO_PATH_CODES:
            raise RouteNoPathError(err_code)
        raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5)
    raise RouteNoPathError(442) if saw_no_path else UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5)


def apply_walk_last_mile(
    route_item: dict[str, Any], destination: dict[str, float],
    end_coord: tuple[float, float] | None, tier_used: int, mode: str = "motorcycle",
) -> dict[str, Any]:
    """Attach WalkLastMile (maneuver_id=15) when snapped motorized route ends off-destination."""
    dist_m = haversine_m(end_coord, (destination["lat"], destination["lon"])) if (end_coord and mode != "walk") else 0.0
    if mode != "walk" and ((tier_used >= 3 and dist_m >= WALK_LAST_MILE_THRESHOLD_M) or dist_m >= WALK_ALWAYS_THRESHOLD_M):
        walk_m = max(1, int(round(dist_m)))
        route_item["has_last_mile_walk"], route_item["last_mile_walk_m"] = True, walk_m
        route_item["steps"].append({
            "maneuver_id": 15, "roundabout_exit": 0, "distance_m": walk_m, "street_name": WALK_STEP_NAME_VI,
            "location": {"lat": float(destination["lat"]), "lon": float(destination["lon"])},
        })
    else:
        route_item["has_last_mile_walk"], route_item["last_mile_walk_m"] = False, 0
    return route_item
