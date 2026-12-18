"""Vietnam OSM PBF inspector, Motorcycle Safety patcher, and Meilisearch POI extractor."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

from vn_provinces import LEGACY_MAP, PROVINCE_34_BOXES, PROVINCE_34_META, guess_province as _guess_province

try:
    import osmium
except ImportError:
    osmium = None  # type: ignore[assignment]

_BaseHandler = osmium.SimpleHandler if osmium is not None else object

TUNNEL_BAN_RE = re.compile(r"(ham.*hai van|hai van tunnel|ham.*deo ca|deo ca tunnel|ham.*cu mong|ham.*co ma)")
ELEVATED_BAN_RE = re.compile(r"(vanh dai [23].*(tren cao|cau can)|(tren cao|cau can).*vanh dai [23])")
BAN_ROADS = {"motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link"}
RESTRICTED_VALS = {"no", "private", "dismount", "customers", "permit"}
EXPLICIT_YES = {"yes", "designated", "permissive"}
DIR_MOTO_KEYS = (
    "motorcycle:forward", "motorcycle:backward", "motorcycle:conditional",
    "moped:forward", "moped:backward", "moped:conditional", "mofa",
)


def vn_normalize(text: str) -> str:
    text = text.replace("đ", "d").replace("Đ", "D")
    nfd = unicodedata.normalize("NFD", text)
    stripped = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    return re.sub(r"\s+", " ", stripped.lower()).strip()


def _parse_kmh(raw: str) -> int:
    if not raw or "mph" in raw.lower():
        return 0
    m = re.search(r"\d+", raw)
    return int(m.group()) if m else 0


def _has_moto_lane(tags: dict[str, str]) -> bool:
    for key in ("motorcycle:lanes", "motorcycle:lanes:forward", "motorcycle:lanes:backward"):
        val = tags.get(key, "")
        if any(tok.strip().lower() in {"yes", "designated"} for tok in val.split("|") if tok.strip()):
            return True
    return False


def patch_node_tags(tags: dict[str, str]) -> tuple[dict[str, str], str | None]:
    b = tags.get("barrier")
    if b in {"motorcycle_barrier", "cycle_barrier"}:
        out = dict(tags)
        out["motorcycle"], out["moped"] = "no", "no"
        return out, "strict_barrier_locked"
    if (
        b in {"bollard", "block"}
        and tags.get("motorcycle") not in RESTRICTED_VALS
        and tags.get("access") not in RESTRICTED_VALS
        and tags.get("motor_vehicle") not in RESTRICTED_VALS
    ):
        out = dict(tags)
        out["motorcycle"], out["moped"] = "yes", "yes"
        return out, "bollard_opened"
    return tags, None


def _block_way(tags: dict[str, str], reason: str) -> tuple[dict[str, str], str]:
    out = dict(tags)
    for k in DIR_MOTO_KEYS:
        out.pop(k, None)
    out["motorcycle"], out["moped"], out["mofa"] = "no", "no", "no"
    return out, reason


def patch_way_tags(tags: dict[str, str]) -> tuple[dict[str, str], str | None]:
    hw = tags.get("highway", "")
    if not hw:
        return tags, None
    moto = tags.get("motorcycle", "")
    names = vn_normalize(" ".join(tags.get(k, "") for k in ("name", "alt_name", "official_name", "name:en")))
    is_tunnel_ban = hw in BAN_ROADS and tags.get("tunnel") == "yes" and bool(TUNNEL_BAN_RE.search(names))
    is_elev_ban = hw in BAN_ROADS and bool(ELEVATED_BAN_RE.search(names))
    if is_tunnel_ban or is_elev_ban:
        return _block_way(tags, "facility_hard_blocked")
    if hw in {"motorway", "motorway_link"} or tags.get("motorroad") == "yes":
        maxspd = _parse_kmh(tags.get("maxspeed", ""))
        mspd = _parse_kmh(tags.get("maxspeed:motorcycle", ""))
        eff_spd = mspd if mspd > 0 else maxspd
        has_lane = _has_moto_lane(tags)
        legal = moto in EXPLICIT_YES and (
            (maxspd < 100 and has_lane) or (0 < eff_spd <= 60 and maxspd < 100) or (has_lane and 0 < mspd <= 60)
        )
        if not legal:
            return _block_way(tags, "motorway_blocked" if hw in {"motorway", "motorway_link"} else "motorroad_blocked")
        return tags, None
    if moto in {"no", "private"} and tags.get("moped") not in EXPLICIT_YES:
        out = dict(tags)
        out["moped"] = "no"
        return out, "moped_synced_no"
    return tags, None


class StatsHandler(_BaseHandler):
    def __init__(self) -> None:
        super().__init__()
        self.c: Counter[str] = Counter()

    def node(self, n: osmium.osm.Node) -> None:
        b = n.tags.get("barrier")
        if b in {"bollard", "block"}:
            self.c["barrier_bollard_block"] += 1
            if n.tags.get("motorcycle") == "no":
                self.c["barrier_bollard_moto_no"] += 1
        elif b in {"motorcycle_barrier", "cycle_barrier"}:
            self.c["barrier_moto_cycle_strict"] += 1
        if n.tags.get("highway") == "speed_camera":
            self.c["speed_camera_nodes"] += 1

    def way(self, w: osmium.osm.Way) -> None:
        hw = w.tags.get("highway")
        if not hw:
            return
        if hw in {"motorway", "motorway_link"}:
            self.c[f"hw_{hw}"] += 1
            moto, mv = w.tags.get("motorcycle"), w.tags.get("motor_vehicle")
            if moto != "no" and mv != "no":
                self.c["motorway_missing_moto_no"] += 1
            if mv == "yes" and moto not in {"yes", "no"}:
                self.c["motorway_mv_yes_trap"] += 1
        elif w.tags.get("motorroad") == "yes":
            self.c["motorroad_yes"] += 1
        if hw in {"living_street", "service"}:
            self.c[f"hw_{hw}"] += 1
        if hw in {"path", "footway", "pedestrian"} and w.tags.get("motorcycle") == "yes":
            self.c["alley_path_moto_yes"] += 1


class PatchHandler(_BaseHandler):
    def __init__(self, writer: osmium.SimpleWriter) -> None:
        super().__init__()
        self.writer = writer
        self.patched: Counter[str] = Counter()

    def node(self, n: osmium.osm.Node) -> None:
        new_tags, reason = patch_node_tags(dict(n.tags))
        if reason:
            self.writer.add_node(n.replace(tags=new_tags))
            self.patched[reason] += 1
        else:
            self.writer.add_node(n)

    def way(self, w: osmium.osm.Way) -> None:
        new_tags, reason = patch_way_tags(dict(w.tags))
        if reason:
            self.writer.add_way(w.replace(tags=new_tags))
            self.patched[reason] += 1
        else:
            self.writer.add_way(w)

    def relation(self, r: osmium.osm.Relation) -> None:
        self.writer.add_relation(r)


class PoiExtractor(_BaseHandler):
    def __init__(self, out_fp) -> None:
        super().__init__()
        self.out_fp = out_fp
        self.count = 0
        self.seen: set[tuple[str, int, int]] = set()

    def _emit(self, doc_id: str, name: str, lat: float, lon: float, kind: str, street: str = "", hnum: str = "") -> None:
        norm = vn_normalize(name)
        if len(norm) < 2:
            return
        key = (norm, round(lat * 200), round(lon * 200))
        if key in self.seen:
            return
        self.seen.add(key)
        prov = _guess_province(lat, lon)
        legacy = " ".join(LEGACY_MAP.get(prov, []))
        full_addr = " ".join(x for x in (hnum, street, name, prov) if x)
        doc = {
            "id": doc_id, "name": name, "name_ascii": norm, "street": street, "housenumber": hnum,
            "kind": kind, "province_new": prov, "province_legacy": legacy,
            "search_text": vn_normalize(f"{full_addr} {legacy}"), "lat": round(lat, 6), "lon": round(lon, 6),
        }
        self.out_fp.write(json.dumps(doc, ensure_ascii=False) + "\n")
        self.count += 1

    def node(self, n: osmium.osm.Node) -> None:
        if not n.location.valid():
            return
        name = n.tags.get("name") or ""
        hnum, street = n.tags.get("addr:housenumber", ""), n.tags.get("addr:street", "")
        if not name and not (hnum and street):
            return
        kind = n.tags.get("amenity") or n.tags.get("shop") or n.tags.get("place") or n.tags.get("tourism") or "address"
        self._emit(f"n{n.id}", name or f"{hnum} {street}", n.location.lat, n.location.lon, kind, street=street, hnum=hnum)

    def way(self, w: osmium.osm.Way) -> None:
        name = w.tags.get("name") or w.tags.get("ref") or ""
        if not name or not w.nodes:
            return
        hw = w.tags.get("highway")
        kind = f"road:{hw}" if hw else (
            w.tags.get("amenity") or w.tags.get("building") or w.tags.get("shop") or w.tags.get("tourism")
            or w.tags.get("leisure") or w.tags.get("aeroway") or w.tags.get("railway") or w.tags.get("landuse") or ""
        )
        if not kind:
            return
        mid = w.nodes[len(w.nodes) // 2]
        if mid.location.valid():
            ref = w.tags.get("ref", "")
            label = f"{name} {ref}".strip() if ref and ref not in name else name
            self._emit(f"w{w.id}", label, mid.location.lat, mid.location.lon, kind, street=label if hw else w.tags.get("addr:street", ""), hnum=w.tags.get("addr:housenumber", ""))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["stats", "patch", "extract-poi"])
    ap.add_argument("--input", required=True)
    ap.add_argument("--output", default="")
    args = ap.parse_args(argv)
    if osmium is None:
        raise RuntimeError("pyosmium required; run inside navi2-pyosmium:local.")
    if args.cmd == "stats":
        h = StatsHandler()
        h.apply_file(args.input)
        res = dict(sorted(h.c.items()))
        if args.output:
            Path(args.output).write_text(json.dumps(res, indent=2), encoding="utf-8")
        print(json.dumps(res, indent=2))
    elif args.cmd == "patch":
        out = Path(args.output)
        if out.exists():
            out.unlink()
        w = osmium.SimpleWriter(str(out))
        h = PatchHandler(w)
        h.apply_file(args.input)
        w.close()
        res = dict(sorted(h.patched.items()))
        res["vn_pbf_tools_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
        print(json.dumps(res, indent=2))
    elif args.cmd == "extract-poi":
        with Path(args.output).open("w", encoding="utf-8") as fp:
            h = PoiExtractor(fp)
            h.apply_file(args.input, locations=True, idx="flex_mem")
        print(json.dumps({"extracted_docs": h.count}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
