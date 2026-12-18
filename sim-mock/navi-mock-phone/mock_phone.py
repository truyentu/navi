"""Deterministic UWP-NAV v1 phone simulator for AG-5 watch development (M0-U4)."""

from __future__ import annotations

import argparse
import base64
import json
import struct
import sys
from typing import Any

UWP_MAGIC_V1 = 0xA1
MAX_02_STREET_BYTES = 33
MAX_03_BYTES = 600
MAX_04_CHUNK_BYTES = 680
MAX_06_CALLER_BYTES = 47


def crc8_ccitt(data: bytes) -> int:
    """CRC-8/CCITT (poly=0x07, init=0x00, check('123456789')=0xF4)."""
    crc = 0x00
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if (crc & 0x80) else (crc << 1) & 0xFF
    return crc


def truncate_utf8_bytes(text: str, max_bytes: int) -> bytes:
    """Safely truncate UTF-8 text to <= max_bytes without splitting a codepoint."""
    if max_bytes <= 0:
        return b""
    encoded = text.encode("utf-8")
    if len(encoded) <= max_bytes:
        return encoded
    end = max_bytes
    while end > 0 and (encoded[end] & 0xC0) == 0x80:
        end -= 1
    return encoded[:end]


def _seal(body: bytes) -> bytes:
    return body + bytes([crc8_ccitt(body)])


def encode_frame(frame: dict[str, Any]) -> bytes:
    """Encode a UWP-NAV v1 packet dict (0x01..0x06) into canonical wire bytes."""
    mt, seq, flags = int(frame["msg_type"]), int(frame["seq"]) & 0xFF, int(frame.get("flags", 0)) & 0xFF
    if mt == 0x01:
        return _seal(struct.pack(
            "<BBBBBBHHBHHHBBI", UWP_MAGIC_V1, 0x01, seq, flags,
            frame["vendor_id"], frame["form_factor"], frame["screen_w"], frame["screen_h"],
            frame["corner_radius_px"], frame["max_app_ram_kb"], frame["max_msg_bytes"],
            frame["cap_flags"], frame["color_depth_bits"], frame["max_vector_pts"], frame["watch_app_ver"],
        ))
    if mt == 0x02:
        street = truncate_utf8_bytes(str(frame.get("street_utf8", "")), MAX_02_STREET_BYTES)
        return _seal(struct.pack(
            "<BBBBHHHBBHBBIHHHBBBB", UWP_MAGIC_V1, 0x02, seq, flags,
            frame["trip_id"], frame["ts_delta_ms"], frame["speed_kph_x10"], frame["speed_limit_kph"],
            frame["cam_type"], frame["cam_dist_m"], frame["maneuver_id"], frame["roundabout_exit"],
            frame["maneuver_dist_m"], frame["eta_min"], frame["total_rem_hm"], frame["heading_deg"],
            frame["haptic_code"], frame["next_maneuver_id"], frame["zone_flags"], len(street),
        ) + street)
    if mt == 0x03:
        rpts, ssegs, pois = frame["route_pts"], frame["side_segs"], frame["pois"]
        body = bytearray(struct.pack("<BBBBHhhBBB", UWP_MAGIC_V1, 0x03, seq, flags, frame["scale_cm_per_unit"], frame["origin_dx_m"], frame["origin_dy_m"], len(rpts), len(ssegs), len(pois)))
        for x, y in rpts:
            body.extend(struct.pack("<bb", x, y))
        for x1, y1, x2, y2 in ssegs:
            body.extend(struct.pack("<bbbb", x1, y1, x2, y2))
        for x, y, ptype in pois:
            body.extend(struct.pack("<bbB", x, y, ptype))
        if len(body) + 1 > MAX_03_BYTES:
            raise ValueError(f"0x03 frame exceeds {MAX_03_BYTES}B")
        return _seal(bytes(body))
    if mt == 0x04:
        chunk = bytes(frame["chunk_data"])
        if not (1 <= len(chunk) <= MAX_04_CHUNK_BYTES):
            raise ValueError(f"0x04 chunk length out of bounds: {len(chunk)}")
        return _seal(struct.pack("<BBBBHBBBBBB", UWP_MAGIC_V1, 0x04, seq, flags, frame["trip_id"], frame["bitmap_id"], frame["chunk_idx"], frame["chunk_total"], frame["width"], frame["height"], frame["fmt"]) + chunk)
    if mt == 0x05:
        return _seal(struct.pack("<BBBBHBHHBB", UWP_MAGIC_V1, 0x05, seq, flags, frame["trip_id"], frame["event_type"], frame["param1"], frame["param2"], frame["watch_bat_pct"], frame["rssi_neg"]))
    if mt == 0x06:
        caller = truncate_utf8_bytes(str(frame.get("caller_utf8", "")), MAX_06_CALLER_BYTES)
        return _seal(struct.pack("<BBBBHBB", UWP_MAGIC_V1, 0x06, seq, flags, frame["call_id"], frame["app_id"], len(caller)) + caller)
    raise ValueError(f"Unsupported msg_type: 0x{mt:02X}")


def wrap_for_transport(raw: bytes, encoding: str = "RAW_BINARY") -> bytes | str | list[int]:
    """Adapt canonical UWP bytes to vendor transport encoding from DeviceProfile."""
    if encoding == "RAW_BINARY":
        return raw
    if encoding == "BASE64_WRAP":
        return base64.b64encode(raw).decode("ascii")
    if encoding == "FLAT_INT32_ARRAY":
        padded = raw + b"\x00" * ((4 - len(raw) % 4) % 4)
        return [len(raw), *struct.unpack(f"<{len(padded) // 4}i", padded)]
    raise ValueError(f"Unknown transport encoding: {encoding}")


def emit_golden_sequence() -> list[tuple[str, bytes]]:
    """Return canonical (fixture_name, wire_bytes) matching contracts/uwp-nav-v1/fixtures/valid."""
    png_stub = b"\x89PNG\r\n\x1a\n" + bytes((13 + 37 * i) & 0xFF for i in range(672))
    specs: list[tuple[str, dict[str, Any]]] = [
        ("0x01_device_capabilities_band9.bin", {
            "msg_type": 0x01, "seq": 1, "flags": 0, "vendor_id": 1, "form_factor": 2, "screen_w": 192,
            "screen_h": 490, "corner_radius_px": 0, "max_app_ram_kb": 256, "max_msg_bytes": 940,
            "cap_flags": 250, "color_depth_bits": 16, "max_vector_pts": 0, "watch_app_ver": 1 << 16,
        }),
        ("0x02_nav_telemetry_eco_turn.bin", {
            "msg_type": 0x02, "seq": 13, "flags": 129, "trip_id": 1024, "ts_delta_ms": 1000,
            "speed_kph_x10": 380, "speed_limit_kph": 60, "cam_type": 1, "cam_dist_m": 310,
            "maneuver_id": 1, "roundabout_exit": 0, "maneuver_dist_m": 1250, "eta_min": 16,
            "total_rem_hm": 58, "heading_deg": 90, "haptic_code": 0, "next_maneuver_id": 10,
            "zone_flags": 65, "street_utf8": "QL.4D Lào Cai",
        }),
        ("0x02_nav_telemetry_vn_max64.bin", {
            "msg_type": 0x02, "seq": 12, "flags": 161, "trip_id": 1024, "ts_delta_ms": 1000,
            "speed_kph_x10": 455, "speed_limit_kph": 50, "cam_type": 2, "cam_dist_m": 240,
            "maneuver_id": 3, "roundabout_exit": 0, "maneuver_dist_m": 140, "eta_min": 18,
            "total_rem_hm": 62, "heading_deg": 275, "haptic_code": 5, "next_maneuver_id": 6,
            "zone_flags": 81, "street_utf8": "189/11 Hoàng Cầm, Thủ Đức",
        }),
        ("0x03_vector_polyline_frame.bin", {
            "msg_type": 0x03, "seq": 7, "flags": 1, "scale_cm_per_unit": 150, "origin_dx_m": -12, "origin_dy_m": 34,
            "route_pts": [(-60 + 3 * i, 100 - 4 * i) for i in range(45)],
            "side_segs": [(-40 + 3 * i, -20 + i, 40 - 2 * i, 20 + i) for i in range(25)],
            "pois": [(10, -30, 1), (-15, 45, 2), (25, 60, 3), (0, -80, 4)],
        }),
        ("0x04_micro_bitmap_chunk.bin", {
            "msg_type": 0x04, "seq": 20, "flags": 0, "trip_id": 1024, "bitmap_id": 3, "chunk_idx": 0,
            "chunk_total": 3, "width": 176, "height": 200, "fmt": 2, "chunk_data": png_stub,
        }),
        ("0x05_watch_event_map_render_err.bin", {
            "msg_type": 0x05, "seq": 9, "flags": 0, "trip_id": 1024, "event_type": 19,
            "param1": 5000, "param2": 1, "watch_bat_pct": 74, "rssi_neg": 62,
        }),
        ("0x06_call_alert_zalo_max56.bin", {
            "msg_type": 0x06, "seq": 3, "flags": 1, "call_id": 77, "app_id": 1,
            "caller_utf8": "Trần Thị Thu Hà - Giao hàng Quận 1 (VN)",
        }),
    ]
    return [(name, encode_frame(spec)) for name, spec in specs]


class MockPhone:
    """Stateful deterministic phone emitter for testing Watch apps without mobile hardware."""

    def __init__(self, trip_id: int = 1024, encoding: str = "RAW_BINARY") -> None:
        self.trip_id = trip_id & 0xFFFF
        self.encoding = encoding
        self._seq = 0

    def _next_seq(self) -> int:
        self._seq = (self._seq + 1) & 0xFF
        return self._seq

    def wrap(self, raw: bytes) -> bytes | str | list[int]:
        return wrap_for_transport(raw, self.encoding)

    def build_capabilities(
        self, vendor_id: int = 1, form_factor: int = 2, w: int = 192, h: int = 490,
        cap_flags: int = 0xFA, max_vector_pts: int | None = None,
    ) -> bytes:
        vpts = (45 if (cap_flags & 0x01) else 0) if max_vector_pts is None else max_vector_pts
        return encode_frame({
            "msg_type": 0x01, "seq": self._next_seq(), "flags": 0, "vendor_id": vendor_id,
            "form_factor": form_factor, "screen_w": w, "screen_h": h, "corner_radius_px": 0,
            "max_app_ram_kb": 256, "max_msg_bytes": 940, "cap_flags": cap_flags,
            "color_depth_bits": 16, "max_vector_pts": vpts, "watch_app_ver": 1 << 16,
        })

    def build_nav_telemetry(
        self, speed_kph_x10: int, speed_limit_kph: int, maneuver_id: int, maneuver_dist_m: int,
        street: str, zone_flags: int = 0, cam_type: int = 0, cam_dist_m: int = 0,
        haptic_code: int = 0, flags: int = 0x81, next_maneuver_id: int = 1,
    ) -> bytes:
        return encode_frame({
            "msg_type": 0x02, "seq": self._next_seq(), "flags": flags, "trip_id": self.trip_id,
            "ts_delta_ms": 1000, "speed_kph_x10": speed_kph_x10, "speed_limit_kph": speed_limit_kph,
            "cam_type": cam_type, "cam_dist_m": cam_dist_m, "maneuver_id": maneuver_id,
            "roundabout_exit": 0, "maneuver_dist_m": maneuver_dist_m, "eta_min": 12,
            "total_rem_hm": 45, "heading_deg": 90, "haptic_code": haptic_code,
            "next_maneuver_id": next_maneuver_id, "zone_flags": zone_flags, "street_utf8": street,
        })

    def build_vector_frame(self, max_pts: int = 12) -> bytes:
        count = max(0, min(int(max_pts), 90))
        pts = [(-90 + 2 * i, 90 - 2 * i) for i in range(count)]
        return encode_frame({
            "msg_type": 0x03, "seq": self._next_seq(), "flags": 1, "scale_cm_per_unit": 150,
            "origin_dx_m": 0, "origin_dy_m": 0, "route_pts": pts,
            "side_segs": [(-20, 0, 20, 0)], "pois": [(10, -10, 2)],
        })

    def build_bitmap_chunks(self, payload: bytes, bitmap_id: int = 1, w: int = 176, h: int = 200) -> list[bytes]:
        parts = [payload[i:i + MAX_04_CHUNK_BYTES] for i in range(0, max(1, len(payload)), MAX_04_CHUNK_BYTES)]
        return [
            encode_frame({
                "msg_type": 0x04, "seq": self._next_seq(), "flags": 0, "trip_id": self.trip_id,
                "bitmap_id": bitmap_id, "chunk_idx": idx, "chunk_total": len(parts),
                "width": w, "height": h, "fmt": 2, "chunk_data": part,
            })
            for idx, part in enumerate(parts)
        ]

    def build_call_alert(self, call_id: int, app_id: int, caller: str, flags: int = 0x01) -> bytes:
        return encode_frame({
            "msg_type": 0x06, "seq": self._next_seq(), "flags": flags,
            "call_id": call_id, "app_id": app_id, "caller_utf8": caller,
        })

    def generate_demo_trip(self) -> list[bytes]:
        return [
            self.build_capabilities(),
            self.build_nav_telemetry(360, 50, 1, 1200, "QL.4D Lào Cai", zone_flags=0x41),
            self.build_nav_telemetry(420, 50, 3, 180, "189/11 Hoàng Cầm, Thủ Đức", zone_flags=0x11, cam_type=2, cam_dist_m=150, haptic_code=5),
            self.build_vector_frame(45),
            *self.build_bitmap_chunks(b"\x89PNG\r\n\x1a\n" + bytes(range(128))),
            self.build_call_alert(77, 1, "Trần Thị Thu Hà"),
        ]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Deterministic UWP-NAV v1 phone frame emitter.")
    parser.add_argument("--mode", choices=("golden", "trip"), default="golden"); parser.add_argument("--format", choices=("hex", "base64", "jsonl"), default="hex")
    parser.add_argument("--encoding", choices=("RAW_BINARY", "BASE64_WRAP", "FLAT_INT32_ARRAY"), default="RAW_BINARY")
    args = parser.parse_args(argv)
    items = emit_golden_sequence() if args.mode == "golden" else [(f"frame_{i:02d}", b) for i, b in enumerate(MockPhone(encoding=args.encoding).generate_demo_trip())]
    for name, raw in items:
        wrapped = wrap_for_transport(raw, args.encoding)
        if args.format == "jsonl":
            print(json.dumps({"name": name, "bytes": len(raw), "encoding": args.encoding, "data": wrapped.hex() if isinstance(wrapped, bytes) else wrapped}, ensure_ascii=False))
        elif args.encoding != "RAW_BINARY":
            print(f"{name} {wrapped if isinstance(wrapped, str) else json.dumps(wrapped)}")
        else:
            print(f"{name} {base64.b64encode(raw).decode('ascii') if args.format == 'base64' else raw.hex()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
