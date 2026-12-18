"""PoC-D1 Core Evaluators: Valhalla-VN 50 Routes (fail-closed), 34 Province Packs, FTS5 & Meilisearch."""

from __future__ import annotations

import gzip
import json
import math
import re
import sqlite3
import statistics
import time
import urllib.error
import urllib.request
from pathlib import Path

from vn_pbf_tools import ELEVATED_BAN_RE, PROVINCE_34_BOXES, TUNNEL_BAN_RE, vn_normalize
from vn_provinces import PROVINCE_34_META

PREFIX_RE = re.compile(r"^(?:(?:so|hem|ngo)\s+)?\d+[a-z]?(?:/\d+[a-z]?)*(?:\s+(?:ngach|hem)\s+\d+[a-z]?)*\s+(.+)$")
ABBR_MAP = {"bv": "benh vien", "dh": "dai hoc", "sb": "san bay", "bx": "ben xe", "kcn": "khu cong nghiep", "cc": "chung cu", "ql": "quoc lo", "tp": "thanh pho"}
AUDITED_LEGAL_APPROACH_WAYS = {1548311022}


def _fold_vn(text: str) -> str:
    return vn_normalize(text.replace("\u00d0", "D").replace("\u00f0", "d"))


def _percentile(values: list[float], pct: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    idx = min(len(ordered) - 1, max(0, math.ceil(len(ordered) * pct) - 1))
    return round(ordered[idx], 1)


def _http_json(url: str, payload: dict | None = None, method: str = "POST", timeout: float = 30.0) -> tuple[int, dict]:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        body = err.read().decode("utf-8", errors="replace")
        try:
            return err.code, json.loads(body)
        except json.JSONDecodeError:
            return err.code, {"error": body}
    except (TimeoutError, urllib.error.URLError) as err:
        return 504, {"error_code": 504, "error": str(err)}


def _build_route_req(route: dict, mode: str, tier: int = 1) -> dict:
    lat1, lon1 = route["from"]
    lat2, lon2 = route["to"]
    if mode in {"baseline-moto", "baseline-scooter"}:
        c = "motorcycle" if mode == "baseline-moto" else "motor_scooter"
        return {"costing": c, "locations": [{"lat": lat1, "lon": lon1, "radius": 15}, {"lat": lat2, "lon": lon2, "radius": 15}]}
    radii = {1: 35, 2: 150, 3: 600}[tier]
    opts: dict = {
        "use_highways": 0.15, "use_tolls": 0.0, "use_trails": 0.25 if tier == 1 else 0.8,
        "top_speed": 60, "maneuver_penalty": 12, "alley_penalty": 10,
        "destination_only_penalty": 30 if tier == 1 else 0, "shortest": False,
    }
    if tier >= 2:
        opts["private_access_penalty"] = 0
    if tier >= 3:
        opts["use_tracks"] = 0.8
    loc_extra: dict = {"minimum_reachability": 200, "search_filter": {"min_road_class": "residential"}} if tier >= 3 else {}
    return {
        "costing": "motorcycle", "alternates": 2, "costing_options": {"motorcycle": opts},
        "locations": [
            {"lat": lat1, "lon": lon1, "radius": radii, "search_cutoff": 35000, **loc_extra},
            {"lat": lat2, "lon": lon2, "radius": radii, "search_cutoff": 35000, **loc_extra},
        ],
        "directions_options": {"units": "kilometers", "language": "vi-VN"},
    }


def _rank_candidates(resp: dict) -> tuple[dict, bool, int, int, bool]:
    trips = [resp["trip"]] + [alt["trip"] for alt in resp.get("alternates", []) if "trip" in alt]
    scored = [(float(t["summary"]["time"]), sum(len(l.get("maneuvers", [])) for l in t.get("legs", [])), i, t) for i, t in enumerate(trips)]
    fastest_t = min(s[0] for s in scored)
    eligible = [s for s in scored if s[0] <= fastest_t * 1.05]
    best = min(eligible, key=lambda s: (s[1], s[0], s[2]))
    return best[3], (best[0] <= fastest_t * 1.05), len(trips) - 1, best[1], (best[2] != 0)


def _check_motorway_edges(base_url: str, trip: dict, req_payload: dict) -> tuple[list[str], list[str], int]:
    violations: list[str] = []
    legal_approaches: list[str] = []
    traced_edges = 0
    legs = trip.get("legs", [])
    if not legs:
        return ["trace_failed:no_legs"], [], 0
    for idx, leg in enumerate(legs):
        shape = leg.get("shape")
        if not shape:
            violations.append(f"trace_failed:missing_shape_leg{idx}")
            continue
        trace_body: dict = {
            "encoded_polyline": shape, "shape_match": "edge_walk", "costing": req_payload["costing"],
            "filters": {"attributes": ["edge.road_class", "edge.names", "edge.speed_limit", "edge.tunnel", "edge.way_id"], "action": "include"},
        }
        if "costing_options" in req_payload:
            trace_body["costing_options"] = req_payload["costing_options"]
        code, tr = _http_json(f"{base_url}/trace_attributes", trace_body)
        edges = tr.get("edges", []) if code == 200 else []
        if code != 200 or not edges:
            violations.append(f"trace_failed:http_{code}_edges_{len(edges)}")
            continue
        traced_edges += len(edges)
        for edge in edges:
            names_raw = edge.get("names") or []
            names = ",".join(names_raw or ["unnamed-motorway"])
            norm_n = vn_normalize(names)
            spd_lim = int(edge.get("speed_limit") or 0)
            way_id = int(edge.get("way_id") or 0)
            if edge.get("tunnel") and TUNNEL_BAN_RE.search(norm_n):
                violations.append(f"banned_tunnel:{names}")
            elif ELEVATED_BAN_RE.search(norm_n):
                violations.append(f"banned_elevated:{names}")
            elif edge.get("road_class") == "motorway":
                is_ct29_legal = (way_id in AUDITED_LEGAL_APPROACH_WAYS) or (
                    "ct.29" in norm_n and "duong dan" in norm_n and 0 < spd_lim <= 60
                )
                if is_ct29_legal:
                    legal_approaches.append(f"legal_approach(way={way_id},{spd_lim}kmh):{names}")
                else:
                    violations.append(f"motorway(way={way_id}):{names}")
    return sorted(set(violations)), sorted(set(legal_approaches)), traced_edges


def eval_routes(base_url: str, routes_path: Path, mode: str) -> dict:
    routes = json.loads(routes_path.read_text(encoding="utf-8"))["routes"]
    details, err_442, mw_routes, zigzag_fail, latencies = [], 0, 0, 0, []
    for r in routes:
        t0 = time.perf_counter()
        tier_used, code, resp, req_used = 1, 0, {}, {}
        max_tier = 3 if mode == "patched-vn" else 1
        for tier in range(1, max_tier + 1):
            tier_used = tier
            req_used = _build_route_req(r, mode, tier)
            code, resp = _http_json(f"{base_url}/route", req_used)
            if code == 200 or resp.get("error_code") not in {442, 171, 170}:
                break
        dt_ms = round((time.perf_counter() - t0) * 1000, 1)
        latencies.append(dt_ms)
        if code != 200:
            if resp.get("error_code") in {442, 171, 170}:
                err_442 += 1
            details.append({"id": r["id"], "name": r["name"], "status": "FAIL", "http": code, "error_code": resp.get("error_code"), "traced_edges_count": 0, "ms": dt_ms})
            continue
        if mode == "patched-vn":
            trip, az_ok, alt_cnt, man_cnt, reranked = _rank_candidates(resp)
        else:
            trip, az_ok, alt_cnt, man_cnt, reranked = resp["trip"], None, 0, sum(len(l.get("maneuvers", [])) for l in resp["trip"].get("legs", [])), False
        mw_hits, legal_app, traced_cnt = _check_motorway_edges(base_url, trip, req_used)
        if mw_hits:
            mw_routes += 1
        if az_ok is False:
            zigzag_fail += 1
        ok_status = not mw_hits and traced_cnt > 0 and (az_ok is not False)
        details.append({
            "id": r["id"], "name": r["name"], "status": "PASS" if ok_status else "VIOLATION",
            "tier": tier_used, "km": round(trip["summary"]["length"], 2), "min": round(trip["summary"]["time"] / 60.0, 1),
            "alternates_count": alt_cnt, "maneuver_count": man_cnt, "reranked": reranked,
            "traced_edges_count": traced_cnt, "motorway_hits": mw_hits, "legal_approaches": legal_app,
            "anti_zigzag_ok": az_ok, "ms": dt_ms,
        })
    return {
        "mode": mode, "total": len(routes), "passed": sum(1 for d in details if d["status"] == "PASS"),
        "error_442_count": err_442, "motorway_violation_routes": mw_routes, "zigzag_failures": zigzag_fail,
        "p50_ms": round(statistics.median(latencies), 1) if latencies else 0.0,
        "p95_ms": _percentile(latencies, 0.95), "details": details,
    }


def _tile_rel_path(level: int, tile_id: int) -> Path:
    if level == 2:
        return Path("2") / f"{tile_id // 1000000:03d}" / f"{(tile_id // 1000) % 1000:03d}" / f"{tile_id % 1000:03d}.gph"
    return Path(str(level)) / f"{tile_id // 1000:03d}" / f"{tile_id % 1000:03d}.gph"


def _bbox_tile_ids(s: float, w: float, n: float, e: float, size_deg: float, cols: int) -> list[int]:
    r0, r1 = int(math.floor((s + 90.0) / size_deg)), int(math.floor((n + 90.0) / size_deg))
    c0, c1 = int(math.floor((w + 180.0) / size_deg)), int(math.floor((e + 180.0) / size_deg))
    return [r * cols + c for r in range(r0, r1 + 1) for c in range(c0, c1 + 1)]


def measure_province_packs(tiles_dir: Path, poi_jsonl: Path | None = None) -> dict:
    gz_cache: dict[Path, int] = {}

    def gz_len(p: Path) -> int:
        if p not in gz_cache:
            gz_cache[p] = len(gzip.compress(p.read_bytes(), compresslevel=6)) if p.is_file() else 0
        return gz_cache[p]

    l01_raw = sum(p.stat().st_size for lv in ("0", "1") for p in (tiles_dir / lv).rglob("*.gph"))
    l01_gz = sum(gz_len(p) for lv in ("0", "1") for p in (tiles_dir / lv).rglob("*.gph"))
    all_l2_gz = sum(gz_len(p) for p in (tiles_dir / "2").rglob("*.gph"))
    packs = []
    for name, (s, w, n, e) in sorted(PROVINCE_34_BOXES.items()):
        l2_ids, l1_ids, l0_ids = _bbox_tile_ids(s, w, n, e, 0.25, 1440), _bbox_tile_ids(s, w, n, e, 1.0, 360), _bbox_tile_ids(s, w, n, e, 4.0, 90)
        raw_b, gz_b, l2_raw, l2_gz, cnt = 0, 0, 0, 0, 0
        for lvl, ids in ((2, l2_ids), (1, l1_ids), (0, l0_ids)):
            for tid in ids:
                f = tiles_dir / _tile_rel_path(lvl, tid)
                if f.is_file():
                    sz, gsz = f.stat().st_size, gz_len(f)
                    raw_b += sz
                    gz_b += gsz
                    cnt += 1
                    if lvl == 2:
                        l2_raw += sz
                        l2_gz += gsz
        packs.append({
            "province": name, "tile_count": cnt, "valhalla_raw_mb": round(raw_b / 1048576, 2),
            "valhalla_gz_mb": round(gz_b / 1048576, 2), "l2_raw_mb": round(l2_raw / 1048576, 2), "l2_gz_mb": round(l2_gz / 1048576, 2),
        })
    gzs = [p["valhalla_gz_mb"] for p in packs]
    l2_gzs = [p["l2_gz_mb"] for p in packs]
    res: dict = {
        "province_count": len(packs),
        "national_l0_l1_raw_mb": round(l01_raw / 1048576, 2), "national_l0_l1_gz_mb": round(l01_gz / 1048576, 2),
        "national_all_gz_mb": round((l01_gz + all_l2_gz) / 1048576, 2),
        "min_gz_mb": min(gzs) if gzs else 0.0, "median_gz_mb": round(statistics.median(gzs), 2) if gzs else 0.0, "max_gz_mb": max(gzs) if gzs else 0.0,
        "l2_min_gz_mb": min(l2_gzs) if l2_gzs else 0.0, "l2_median_gz_mb": round(statistics.median(l2_gzs), 2) if l2_gzs else 0.0, "l2_max_gz_mb": max(l2_gzs) if l2_gzs else 0.0,
        "packs": packs,
    }
    if poi_jsonl and poi_jsonl.is_file():
        db = Path("/tmp/poc_d1_fts5.sqlite")
        db.unlink(missing_ok=True)
        con = sqlite3.connect(str(db))
        con.execute('CREATE VIRTUAL TABLE places USING fts5(name, name_ascii, street, province_new, tokenize="unicode61 remove_diacritics 2")')
        rows = [(d["name"], d["name_ascii"], d["street"], d["province_new"]) for d in (json.loads(l) for l in poi_jsonl.open(encoding="utf-8"))]
        con.executemany("INSERT INTO places VALUES (?,?,?,?)", rows)
        con.commit()
        con.close()
        res.update(fts5_docs=len(rows), fts5_raw_mb=round(db.stat().st_size / 1048576, 2), fts5_gz_mb=round(len(gzip.compress(db.read_bytes(), compresslevel=6)) / 1048576, 2))
        db.unlink(missing_ok=True)
    return res


def _preprocess_query(raw_q: str) -> str:
    norm = _fold_vn(raw_q)
    m = PREFIX_RE.match(norm)
    if m:
        norm = m.group(1)
    norm = re.sub(r"^(?:duong|pho)\s+", "", norm)
    return " ".join(ABBR_MAP.get(tok, tok) for tok in norm.split())


def eval_meilisearch(meili_url: str, queries_path: Path, index: str = "vn_places") -> dict:
    queries = json.loads(queries_path.read_text(encoding="utf-8"))["queries"]
    strict_hit5, strict_hit1, name_hit5, latencies, by_cat, misses = 0, 0, 0, [], {}, []
    for item in queries:
        q_clean = _preprocess_query(item["query"])
        body: dict = {"q": q_clean, "limit": 5}
        prov = item.get("province", "")
        if item["category"] not in {"reform_legacy", "reform_new"} and prov in PROVINCE_34_META:
            clat, clon = PROVINCE_34_META[prov][4], PROVINCE_34_META[prov][5]
            body["sort"] = [f"_geoPoint({clat},{clon}):asc"]
        t0 = time.perf_counter()
        code, resp = _http_json(f"{meili_url}/indexes/{index}/search", body)
        latencies.append(round((time.perf_counter() - t0) * 1000, 1))
        hits = resp.get("hits", []) if code == 200 else []
        exp = [_fold_vn(x) for x in item["expect_any"]]
        exp_prov = _fold_vn(prov)
        def _name_ok(h: dict) -> bool:
            hay = _fold_vn(f"{h.get('name', '')} {h.get('street', '')}")
            return any(e in hay for e in exp)
        def _prov_ok(h: dict) -> bool:
            return (not exp_prov) or (_fold_vn(h.get("province_new", "")) == exp_prov)
        strict_idx = next((i for i, h in enumerate(hits) if _name_ok(h) and _prov_ok(h)), None)
        name_idx = next((i for i, h in enumerate(hits) if _name_ok(h)), None)
        cat = item["category"]
        by_cat.setdefault(cat, {"total": 0, "hit5": 0, "name_hit5": 0})
        by_cat[cat]["total"] += 1
        if name_idx is not None:
            name_hit5 += 1
            by_cat[cat]["name_hit5"] += 1
        if strict_idx is not None:
            strict_hit5 += 1
            by_cat[cat]["hit5"] += 1
            if strict_idx == 0:
                strict_hit1 += 1
        elif len(misses) < 25:
            top = hits[0] if hits else {}
            misses.append({"id": item["id"], "query": item["query"], "expect_prov": prov, "top1": top.get("name"), "top1_prov": top.get("province_new")})
    n = len(queries) or 1
    return {
        "total": len(queries), "recall_at_5": round(strict_hit5 / n, 4), "recall_at_1": round(strict_hit1 / n, 4),
        "name_only_recall_at_5": round(name_hit5 / n, 4),
        "p50_ms": round(statistics.median(latencies), 1) if latencies else 0.0, "p95_ms": _percentile(latencies, 0.95),
        "by_category": {k: {"total": v["total"], "recall_at_5": round(v["hit5"] / v["total"], 4), "name_only_recall_at_5": round(v["name_hit5"] / v["total"], 4)} for k, v in sorted(by_cat.items())},
        "sample_misses": misses,
    }
