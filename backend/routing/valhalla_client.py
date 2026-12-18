"""Valhalla-VN HTTP client, polyline6 utilities, maneuver mapping & safety guard."""

from __future__ import annotations

import json
import math
import os
import re
import unicodedata
from typing import Any

import httpx

from backend.routing.anti_442 import RouteNoPathError, UpstreamUnavailableError, apply_walk_last_mile, execute_anti_442
from backend.routing.anti_zigzag import extract_valhalla_trips, rank_trips

DEFAULT_VALHALLA_URL = "http://127.0.0.1:8002"
TUNNEL_BAN_RE = re.compile(r"(\bham\b.*hai van|hai van tunnel|\bham\b.*deo ca|deo ca tunnel|\bham\b.*cu mong|\bham\b.*co ma)")
ELEVATED_BAN_RE = re.compile(r"(vanh dai [23].*(tren cao|cau can)|(tren cao|cau can).*vanh dai [23])")
VALHALLA_MANEUVER_MAP: dict[int, int] = {
    0: 0, 1: 1, 2: 1, 3: 1, 7: 1, 8: 1, 17: 1, 22: 1, 16: 2, 15: 3, 19: 3, 14: 4,
    9: 5, 10: 6, 18: 6, 11: 7, 13: 8, 12: 9, 26: 10, 27: 10, 21: 11, 24: 11,
    20: 12, 23: 12, 25: 13, 37: 13, 38: 13, 4: 14, 5: 14, 6: 14,
}


def _reject_non_finite(token: str) -> None:
    raise ValueError(f"Non-finite JSON constant: {token}")


def map_valhalla_maneuver(vtype: int) -> int: return VALHALLA_MANEUVER_MAP.get(int(vtype), 1)


def decode_polyline6(encoded: str) -> list[tuple[float, float]]:
    """Decode precision-6 (1e-6 deg) polyline; stop cleanly if truncated."""
    coords, idx, length, lat, lon = [], 0, len(encoded), 0, 0
    while idx < length:
        pair: list[int] = []
        for _ in range(2):
            result, shift, done = 0, 0, False
            while idx < length:
                chunk = ord(encoded[idx]) - 63
                idx += 1
                result |= (chunk & 0x1F) << shift
                shift += 5
                if chunk < 0x20:
                    done = True
                    break
            if not done:
                return coords
            pair.append(~(result >> 1) if (result & 1) else (result >> 1))
        lat, lon = lat + pair[0], lon + pair[1]
        coords.append((lat / 1e6, lon / 1e6))
    return coords


def _encode_delta(val: int) -> str:
    v, chars = (~(val << 1) if val < 0 else (val << 1)), []
    while v >= 0x20:
        chars.append(chr((0x20 | (v & 0x1F)) + 63))
        v >>= 5
    chars.append(chr(v + 63))
    return "".join(chars)


def encode_polyline6(coords: list[tuple[float, float]]) -> str:
    out, prev_lat, prev_lon = [], 0, 0
    for lat, lon in coords:
        ilat, ilon = int(round(lat * 1e6)), int(round(lon * 1e6))
        out.append(_encode_delta(ilat - prev_lat) + _encode_delta(ilon - prev_lon))
        prev_lat, prev_lon = ilat, ilon
    return "".join(out)


def stitch_polylines6(shapes: list[str]) -> str:
    non_empty = [s for s in shapes if s]
    if len(non_empty) <= 1:
        return non_empty[0] if non_empty else ""
    merged: list[tuple[float, float]] = []
    for shape in non_empty:
        pts = decode_polyline6(shape)
        if not pts:
            continue
        dup = merged and round(merged[-1][0] * 1e6) == round(pts[0][0] * 1e6) and round(merged[-1][1] * 1e6) == round(pts[0][1] * 1e6)
        merged.extend(pts[1:] if dup else pts)
    return encode_polyline6(merged)


def _fold_vn(text: str) -> str:
    nfd = unicodedata.normalize("NFD", text.replace("đ", "d").replace("Đ", "D").replace("\u00d0", "D").replace("\u00f0", "d"))
    return re.sub(r"\s+", " ", "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn").lower()).strip()


def _has_banned_motorcycle_facility(trip: dict[str, Any]) -> bool:
    for leg in (l for l in (trip.get("legs") or []) if isinstance(l, dict)):
        for man in (m for m in (leg.get("maneuvers") or []) if isinstance(m, dict)):
            for raw_name in (*(man.get("street_names") or []), *(man.get("begin_street_names") or [])):
                norm = _fold_vn(str(raw_name))
                if norm and (TUNNEL_BAN_RE.search(norm) or ELEVATED_BAN_RE.search(norm)):
                    return True
    return False


def _finite_nonneg(val: Any) -> float:
    num = float(val)
    if not math.isfinite(num) or num < 0.0:
        raise ValueError("Non-finite or negative metric from upstream")
    return num


def convert_trip_to_route_item(trip: dict[str, Any], destination: dict[str, float], tier_used: int, mode: str = "motorcycle") -> dict[str, Any]:
    shapes, steps, last_coord = [], [], None
    for leg in trip.get("legs") or []:
        if not isinstance(leg, dict):
            raise ValueError("Invalid leg structure")
        shape = str(leg.get("shape") or "")
        if shape:
            shapes.append(shape)
        pts = decode_polyline6(shape) if shape else []
        last_coord = pts[-1] if pts else last_coord
        for man in leg.get("maneuvers") or []:
            if not isinstance(man, dict):
                raise ValueError("Invalid maneuver structure")
            idx = int(man.get("begin_shape_index", 0))
            pt = pts[min(max(idx, 0), len(pts) - 1)] if pts else (float(destination["lat"]), float(destination["lon"]))
            street_names = man.get("street_names") or man.get("begin_street_names") or []
            street = ", ".join(str(s) for s in street_names if s) or str(man.get("instruction") or "")
            steps.append({
                "maneuver_id": map_valhalla_maneuver(int(man.get("type", 0))),
                "roundabout_exit": min(8, max(0, int(man.get("roundabout_exit_count", 0) or 0))),
                "distance_m": int(round(_finite_nonneg(man.get("length", 0.0)) * 1000.0)),
                "street_name": street, "location": {"lat": round(pt[0], 6), "lon": round(pt[1], 6)},
            })
    summary = trip.get("summary") or {}
    item = {
        "distance_m": int(round(_finite_nonneg(summary.get("length", 0.0)) * 1000.0)),
        "duration_s": int(round(_finite_nonneg(summary.get("time", 0.0)))),
        "polyline6": stitch_polylines6(shapes), "steps": steps,
    }
    return apply_walk_last_mile(item, destination, last_coord, tier_used, mode=mode)


class ValhallaClient:
    """Thin HTTP client wrapping Valhalla-VN with 3-Tier Anti-442 & Anti-ZigZag."""

    def __init__(self, base_url: str | None = None, timeout_s: float = 10.0, transport: httpx.BaseTransport | None = None) -> None:
        self.base_url = (base_url or os.getenv("VALHALLA_URL") or DEFAULT_VALHALLA_URL).rstrip("/")
        self._client = httpx.Client(base_url=self.base_url, timeout=timeout_s, transport=transport)

    def close(self) -> None: self._client.close()

    def post_route(self, payload: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        try:
            resp = self._client.post("/route", json=payload)
        except httpx.TimeoutException as exc:
            raise UpstreamUnavailableError("NET_TIMEOUT", retry_after_s=3) from exc
        except httpx.HTTPError as exc:
            raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5) from exc
        if resp.status_code >= 500:
            raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5)
        try:
            body = json.loads(resp.text, parse_constant=_reject_non_finite)
        except ValueError as exc:
            raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5) from exc
        return resp.status_code, body if isinstance(body, dict) else {}

    def compute_ranked_routes(self, req: dict[str, Any]) -> dict[str, Any]:
        raw_resp, tier_used = execute_anti_442(req, self.post_route)
        mode = str(req.get("mode", "motorcycle"))
        try:
            trips = extract_valhalla_trips(raw_resp)
            if not trips:
                raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5)
            if mode == "motorcycle":
                trips = [t for t in trips if not _has_banned_motorcycle_facility(t)]
                if not trips:
                    raise RouteNoPathError(442)
            ranked, _ = rank_trips(trips)
            return {"routes": [convert_trip_to_route_item(t, req["destination"], tier_used, mode=mode) for t in ranked]}
        except (RouteNoPathError, UpstreamUnavailableError):
            raise
        except (ValueError, TypeError, KeyError, AttributeError) as exc:
            raise UpstreamUnavailableError("NET_SERVER_ERROR", retry_after_s=5) from exc
