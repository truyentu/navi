"""Pure-Python symmetric reference codec for UWP-NAV v1 wire contract verification."""

from __future__ import annotations

import struct
from typing import Any

UWP_MAGIC_V1 = 0xA1
MAX_02_BYTES = 64
MAX_02_STREET = 33
MAX_03_BYTES = 600
MAX_03_ROUTE_PTS = 90
MAX_03_SIDE_SEGS = 40
MAX_03_POIS = 6
MAX_04_CHUNK = 680
MAX_04_BYTES = 12 + MAX_04_CHUNK + 1
MAX_06_BYTES = 56
MAX_06_CALLER = 47
VALID_MSG_TYPES = {0x01, 0x02, 0x03, 0x04, 0x05, 0x06}


class UwpDecodeError(ValueError):
    """Raised when a UWP-NAV v1 wire frame violates the binary contract."""


def crc8_ccitt(data: bytes) -> int:
    """CRC-8/CCITT (SMBUS): poly=0x07, init=0x00, refin=False, refout=False, xorout=0x00."""
    crc = 0x00
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if (crc & 0x80) else (crc << 1) & 0xFF
    return crc


def _append_crc(body: bytes) -> bytes:
    return body + bytes([crc8_ccitt(body)])


def _check_range(name: str, val: int, lo: int, hi: int) -> None:
    if not (lo <= val <= hi):
        raise UwpDecodeError(f"out_of_range_{name}: {val} not in [{lo}, {hi}]")


def _check_i8_127(name: str, val: int) -> None:
    if not (-127 <= val <= 127):
        raise UwpDecodeError(f"out_of_range_i8_{name}: {val} not in [-127, 127]")


def validate_uwp_fields(frame: dict[str, Any]) -> None:
    mt = int(frame["msg_type"])
    if mt not in VALID_MSG_TYPES:
        raise UwpDecodeError(f"invalid_msg_type: 0x{mt:02X}")
    if mt == 0x01:
        _check_range("vendor_id", frame["vendor_id"], 1, 6)
        _check_range("form_factor", frame["form_factor"], 0, 2)
        _check_range("screen_w", frame["screen_w"], 120, 4096)
        _check_range("screen_h", frame["screen_h"], 120, 4096)
        if frame["color_depth_bits"] not in {1, 4, 16}:
            raise UwpDecodeError(f"out_of_range_color_depth_bits: {frame['color_depth_bits']}")
        _check_range("max_vector_pts", frame["max_vector_pts"], 0, MAX_03_ROUTE_PTS)
    elif mt == 0x02:
        _check_range("cam_type", frame["cam_type"], 0, 4)
        _check_range("maneuver_id", frame["maneuver_id"], 0, 15)
        _check_range("roundabout_exit", frame["roundabout_exit"], 0, 8)
        _check_range("heading_deg", frame["heading_deg"], 0, 359)
        _check_range("haptic_code", frame["haptic_code"], 0, 10)
        _check_range("next_maneuver_id", frame["next_maneuver_id"], 0, 15)
    elif mt == 0x03:
        _check_range("scale_cm_per_unit", frame["scale_cm_per_unit"], 1, 65535)
        _check_range("route_pt_count", len(frame["route_pts"]), 0, MAX_03_ROUTE_PTS)
        _check_range("side_seg_count", len(frame["side_segs"]), 0, MAX_03_SIDE_SEGS)
        _check_range("poi_count", len(frame["pois"]), 0, MAX_03_POIS)
        for x, y in frame["route_pts"]:
            _check_i8_127("route_pt", x)
            _check_i8_127("route_pt", y)
        for x1, y1, x2, y2 in frame["side_segs"]:
            for coord in (x1, y1, x2, y2):
                _check_i8_127("side_seg", coord)
        for x, y, ptype in frame["pois"]:
            _check_i8_127("poi", x)
            _check_i8_127("poi", y)
            _check_range("poi_type", ptype, 0, 4)
    elif mt == 0x04:
        _check_range("chunk_total", frame["chunk_total"], 1, 255)
        if not (0 <= frame["chunk_idx"] < frame["chunk_total"]):
            raise UwpDecodeError(f"invalid_chunk_index_0x04: {frame['chunk_idx']}/{frame['chunk_total']}")
        _check_range("width", frame["width"], 1, 255)
        _check_range("height", frame["height"], 1, 255)
        _check_range("fmt", frame["fmt"], 1, 3)
        _check_range("chunk_len", len(frame["chunk_data"]), 1, MAX_04_CHUNK)
    elif mt == 0x05:
        _check_range("event_type", frame["event_type"], 1, 19)
        _check_range("watch_bat_pct", frame["watch_bat_pct"], 0, 100)
    elif mt == 0x06:
        _check_range("app_id", frame["app_id"], 1, 6)


def encode_uwp(frame: dict[str, Any]) -> bytes:
    validate_uwp_fields(frame)
    msg_type, seq, flags = int(frame["msg_type"]), int(frame["seq"]), int(frame["flags"])
    if msg_type == 0x01:
        body = struct.pack(
            "<BBBBBBHHBHHHBBI",
            UWP_MAGIC_V1, 0x01, seq, flags,
            frame["vendor_id"], frame["form_factor"],
            frame["screen_w"], frame["screen_h"], frame["corner_radius_px"],
            frame["max_app_ram_kb"], frame["max_msg_bytes"], frame["cap_flags"],
            frame["color_depth_bits"], frame["max_vector_pts"], frame["watch_app_ver"],
        )
        return _append_crc(body)
    if msg_type == 0x02:
        street = frame["street_utf8"].encode("utf-8")
        if len(street) > MAX_02_STREET:
            raise UwpDecodeError(f"overflow_0x02_street: {len(street)} > {MAX_02_STREET}")
        body = struct.pack(
            "<BBBBHHHBBHBBIHHHBBBB",
            UWP_MAGIC_V1, 0x02, seq, flags,
            frame["trip_id"], frame["ts_delta_ms"], frame["speed_kph_x10"],
            frame["speed_limit_kph"], frame["cam_type"], frame["cam_dist_m"],
            frame["maneuver_id"], frame["roundabout_exit"], frame["maneuver_dist_m"],
            frame["eta_min"], frame["total_rem_hm"], frame["heading_deg"],
            frame["haptic_code"], frame["next_maneuver_id"], frame["zone_flags"], len(street),
        ) + street
        return _append_crc(body)
    if msg_type == 0x03:
        rpts, ssegs, pois = frame["route_pts"], frame["side_segs"], frame["pois"]
        body = bytearray(struct.pack(
            "<BBBBHhhBBB",
            UWP_MAGIC_V1, 0x03, seq, flags,
            frame["scale_cm_per_unit"], frame["origin_dx_m"], frame["origin_dy_m"],
            len(rpts), len(ssegs), len(pois),
        ))
        for x, y in rpts:
            body.extend(struct.pack("<bb", x, y))
        for x1, y1, x2, y2 in ssegs:
            body.extend(struct.pack("<bbbb", x1, y1, x2, y2))
        for x, y, ptype in pois:
            body.extend(struct.pack("<bbB", x, y, ptype))
        if len(body) + 1 > MAX_03_BYTES:
            raise UwpDecodeError(f"overflow_0x03: {len(body) + 1} > {MAX_03_BYTES}")
        return _append_crc(bytes(body))
    if msg_type == 0x04:
        chunk = bytes(frame["chunk_data"])
        body = struct.pack(
            "<BBBBHBBBBBB",
            UWP_MAGIC_V1, 0x04, seq, flags, frame["trip_id"],
            frame["bitmap_id"], frame["chunk_idx"], frame["chunk_total"],
            frame["width"], frame["height"], frame["fmt"],
        ) + chunk
        return _append_crc(body)
    if msg_type == 0x05:
        body = struct.pack(
            "<BBBBHBHHBB",
            UWP_MAGIC_V1, 0x05, seq, flags, frame["trip_id"],
            frame["event_type"], frame["param1"], frame["param2"],
            frame["watch_bat_pct"], frame["rssi_neg"],
        )
        return _append_crc(body)
    caller = frame["caller_utf8"].encode("utf-8")
    if len(caller) > MAX_06_CALLER:
        raise UwpDecodeError(f"overflow_0x06_caller: {len(caller)} > {MAX_06_CALLER}")
    body = struct.pack(
        "<BBBBHBB",
        UWP_MAGIC_V1, 0x06, seq, flags, frame["call_id"], frame["app_id"], len(caller),
    ) + caller
    return _append_crc(body)


def decode_uwp(raw: bytes) -> dict[str, Any]:
    if len(raw) < 5:
        raise UwpDecodeError("truncated: frame shorter than 5 bytes")
    magic, msg_type, seq, flags = struct.unpack_from("<BBBB", raw, 0)
    if magic != UWP_MAGIC_V1:
        raise UwpDecodeError(f"bad_magic: expected 0xA1, got 0x{magic:02X}")
    if msg_type not in VALID_MSG_TYPES:
        raise UwpDecodeError(f"invalid_msg_type: 0x{msg_type:02X}")
    if crc8_ccitt(raw[:-1]) != raw[-1]:
        raise UwpDecodeError("bad_crc8: checksum mismatch")
    if msg_type == 0x01:
        if len(raw) != 24:
            raise UwpDecodeError(f"truncated_or_overflow_0x01: expected 24B, got {len(raw)}B")
        vals = struct.unpack_from("<BBHHBHHHBBI", raw, 4)
        keys = ("vendor_id", "form_factor", "screen_w", "screen_h", "corner_radius_px",
                "max_app_ram_kb", "max_msg_bytes", "cap_flags", "color_depth_bits",
                "max_vector_pts", "watch_app_ver")
        frame = {"msg_type": 0x01, "seq": seq, "flags": flags, **dict(zip(keys, vals))}
    elif msg_type == 0x02:
        if len(raw) > MAX_02_BYTES or len(raw) < 31:
            raise UwpDecodeError(f"overflow_or_truncated_0x02: {len(raw)}B")
        vals = struct.unpack_from("<HHHBBHBBIHHHBBBB", raw, 4)
        street_len = vals[-1]
        if street_len > MAX_02_STREET or len(raw) != 31 + street_len:
            raise UwpDecodeError(f"len_mismatch_0x02: street_len={street_len}, raw={len(raw)}")
        try:
            street = raw[30:30 + street_len].decode("utf-8")
        except UnicodeDecodeError as exc:
            raise UwpDecodeError("invalid_utf8: 0x02 street_utf8") from exc
        keys = ("trip_id", "ts_delta_ms", "speed_kph_x10", "speed_limit_kph", "cam_type",
                "cam_dist_m", "maneuver_id", "roundabout_exit", "maneuver_dist_m", "eta_min",
                "total_rem_hm", "heading_deg", "haptic_code", "next_maneuver_id", "zone_flags")
        frame = {"msg_type": 0x02, "seq": seq, "flags": flags, **dict(zip(keys, vals[:-1])), "street_utf8": street}
    elif msg_type == 0x03:
        if len(raw) > MAX_03_BYTES or len(raw) < 14:
            raise UwpDecodeError(f"overflow_or_truncated_0x03: {len(raw)}B")
        scale, dx, dy, n_r, n_s, n_p = struct.unpack_from("<HhhBBB", raw, 4)
        expected = 14 + 2 * n_r + 4 * n_s + 3 * n_p
        if len(raw) != expected:
            raise UwpDecodeError(f"length_mismatch_0x03: expected {expected}B, got {len(raw)}B")
        off = 13
        rpts = [struct.unpack_from("<bb", raw, off + 2 * i) for i in range(n_r)]
        off += 2 * n_r
        ssegs = [struct.unpack_from("<bbbb", raw, off + 4 * i) for i in range(n_s)]
        off += 4 * n_s
        pois = [struct.unpack_from("<bbB", raw, off + 3 * i) for i in range(n_p)]
        frame = {"msg_type": 0x03, "seq": seq, "flags": flags, "scale_cm_per_unit": scale,
                 "origin_dx_m": dx, "origin_dy_m": dy, "route_pts": rpts, "side_segs": ssegs, "pois": pois}
    elif msg_type == 0x04:
        if len(raw) > MAX_04_BYTES or len(raw) < 14:
            raise UwpDecodeError(f"overflow_or_truncated_0x04: {len(raw)}B")
        trip_id, bid, cidx, ctot, w, h, fmt = struct.unpack_from("<HBBBBBB", raw, 4)
        frame = {"msg_type": 0x04, "seq": seq, "flags": flags, "trip_id": trip_id,
                 "bitmap_id": bid, "chunk_idx": cidx, "chunk_total": ctot,
                 "width": w, "height": h, "fmt": fmt, "chunk_data": raw[12:-1]}
    elif msg_type == 0x05:
        if len(raw) != 14:
            raise UwpDecodeError(f"truncated_or_overflow_0x05: expected 14B, got {len(raw)}B")
        tid, et, p1, p2, bat, rssi = struct.unpack_from("<HBHHBB", raw, 4)
        frame = {"msg_type": 0x05, "seq": seq, "flags": flags, "trip_id": tid,
                 "event_type": et, "param1": p1, "param2": p2, "watch_bat_pct": bat, "rssi_neg": rssi}
    else:
        if len(raw) > MAX_06_BYTES or len(raw) < 9:
            raise UwpDecodeError(f"overflow_or_truncated_0x06: {len(raw)}B")
        cid, aid, clen = struct.unpack_from("<HBB", raw, 4)
        if clen > MAX_06_CALLER or len(raw) != 9 + clen:
            raise UwpDecodeError(f"len_mismatch_0x06: caller_len={clen}, raw={len(raw)}")
        try:
            caller = raw[8:8 + clen].decode("utf-8")
        except UnicodeDecodeError as exc:
            raise UwpDecodeError("invalid_utf8: 0x06 caller_utf8") from exc
        frame = {"msg_type": 0x06, "seq": seq, "flags": flags, "call_id": cid, "app_id": aid, "caller_utf8": caller}
    validate_uwp_fields(frame)
    return frame
