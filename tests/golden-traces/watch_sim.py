"""Virtual Watch Simulator enforcing UWP-NAV v1 wire, MTU, render-tier & 10 invariants."""

from __future__ import annotations

import struct
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
for _p in (REPO_ROOT / "sim-mock" / "navi-mock-phone", REPO_ROOT / "tests" / "contracts"):
    if str(_p) not in sys.path:
        sys.path.insert(0, str(_p))

from mock_phone import MAX_04_CHUNK_BYTES, encode_frame, wrap_for_transport  # noqa: E402
from uwp_codec_ref import UwpDecodeError, decode_uwp  # noqa: E402

VENDOR_IDS = {"xiaomi_vela": 1, "amazfit_zeppos": 2, "huawei_lite": 3, "huawei_full": 4, "garmin_ciq": 5, "wearos": 6}
FORM_IDS = {"ROUND": 0, "RECT": 1, "RECT_NARROW": 1, "CAPSULE": 2, "LANDSCAPE_MOUNT": 1}


def _heading_delta(a: int, b: int) -> int:
    diff = abs(a - b) % 360
    return min(diff, 360 - diff)


def _profile_cap_flags(profile: dict[str, Any]) -> int:
    render, haptic, power = profile["render"], profile["haptic"], profile["power"]
    tier = render["tier"]
    return (
        0x70
        | (0x01 if tier == "VECTOR_CANVAS" else 0)
        | (0x02 if tier == "MICRO_BITMAP_PARTIAL" else 0)
        | (0x04 if haptic.get("driver") == "HW_SEQUENCE" else 0)
        | (0x08 if power.get("keep_screen_on") else 0)
        | (0x80 if render.get("supports_landscape_mount") or render.get("partial_viewport_landscape") else 0)
    )


class VirtualWatchSim:
    """Deterministic virtual watch enforcing wire, transport, render & safety invariants."""

    def __init__(self, profile: dict[str, Any]) -> None:
        self.profile = profile
        self.state, self.trip_id, self.seq = "Idle", 0, 0
        self.watch_detached, self.departed = False, False
        self.dwell_start_ms: int | None = None
        self.last_haptic_ms, self.last_ts_ms = -100_000, -1
        self.violations: list[str] = []
        self.metrics: dict[str, Any] = {
            "frames_tx": 0, "zupt_clamped_count": 0, "premature_arrival_blocked": False, "walk_last_mile_seen": False,
            "baro_false_cam_suppressed": 0, "offline_fallback_ms": -1, "anti_black_screen_events": 0, "in_tunnel_flags_seen": 0,
            "soak_ticks": 0, "eco_freeze_map_packets": 0, "detach_kept_navigating": False, "resync_ms": -1,
            "stale_trip_events_dropped": 0, "haptic_cooldown_suppressed": 0, "zalo_outgoing_blocked": 0,
            "zalo_incoming_emitted": 0, "zalo_call_latency_ms": -1, "p0_preempted_p2": False, "gmaps_preview_blocked": 0,
            "gmaps_opt_in_blocked": 0, "gmaps_active_accepted": 0, "decree168_wrong_heading_suppressed": 0,
            "odd_even_ban_flag_seen": False, "watchdog_5s_triggered": False, "watchdog_10s_haptic9_triggered": False,
            "reconnect_backoff_seq": [], "idle_8h_seconds": 0, "idle_8h_tx_packets": 0, "idle_8h_wakeups": 0,
            "auto_yield_ble_triggered": False, "bitmap_chunks_tx": 0, "vector_frames_tx": 0, "final_state": "Idle",
        }

    def _next_seq(self) -> int:
        self.seq = (self.seq + 1) & 0xFF
        return self.seq

    def _emit(self, frame: dict[str, Any]) -> None:
        try:
            raw = encode_frame(frame)
            decode_uwp(raw)
        except (ValueError, struct.error, UwpDecodeError) as exc:
            self.violations.append(f"UWP codec failure: {exc}")
            return
        tr, enc = self.profile["transport"], self.profile["transport"].get("encoding", "RAW_BINARY")
        wrapped = wrap_for_transport(raw, enc)
        if enc == "BASE64_WRAP" and len(wrapped) > int(tr.get("base64_max_chars", tr["max_msg_bytes"])):
            self.violations.append(f"BASE64_WRAP overflow: {len(wrapped)}")
        elif enc == "FLAT_INT32_ARRAY" and len(wrapped) * 4 > int(tr["max_msg_bytes"]):
            self.violations.append(f"FLAT_INT32_ARRAY overflow: {len(wrapped) * 4} > {tr['max_msg_bytes']}")
        elif enc == "RAW_BINARY" and len(raw) > int(tr["max_msg_bytes"]):
            self.violations.append(f"RAW_BINARY overflow: {len(raw)} > {tr['max_msg_bytes']}")
        self.metrics["frames_tx"] += 1

    def _emit_02(self, seq: int, flags: int, dt: int, spd: int, lim: int, ct: int, cd: int, mid: int, md: int, rhm: int, hdg: int, hap: int, nmid: int, zf: int, st: str) -> None:
        self._emit({"msg_type": 0x02, "seq": seq, "flags": flags, "trip_id": self.trip_id, "ts_delta_ms": dt, "speed_kph_x10": spd, "speed_limit_kph": lim, "cam_type": ct, "cam_dist_m": cd, "maneuver_id": mid, "roundabout_exit": 0, "maneuver_dist_m": md, "eta_min": 10, "total_rem_hm": rhm, "heading_deg": hdg, "haptic_code": hap, "next_maneuver_id": nmid, "zone_flags": zf, "street_utf8": st})

    def _emit_bitmap(self, total_bytes: int) -> None:
        render = self.profile["render"]
        max_png = int(render.get("max_png_bytes", 2500))
        if total_bytes > max_png:
            self.violations.append(f"MicroBitmap {total_bytes}B exceeds max_png_bytes {max_png}B")
            return
        w, h = render.get("partial_viewport_portrait", [176, 200])
        payload = b"\x89PNG\r\n\x1a\n" + bytes((i * 19) & 0xFF for i in range(max(1, total_bytes - 8)))
        parts = [payload[i:i + MAX_04_CHUNK_BYTES] for i in range(0, len(payload), MAX_04_CHUNK_BYTES)]
        for idx, part in enumerate(parts):
            self._emit({"msg_type": 0x04, "seq": self._next_seq(), "flags": 0, "trip_id": self.trip_id, "bitmap_id": 1, "chunk_idx": idx, "chunk_total": len(parts), "width": w, "height": h, "fmt": 2, "chunk_data": part})
            self.metrics["bitmap_chunks_tx"] += 1

    def _send_map(self, dist_m: int, eco_freeze: bool) -> None:
        if self.watch_detached or eco_freeze:
            return
        tier = self.profile["render"]["tier"]
        if tier == "VECTOR_CANVAS":
            npts = min(int(self.profile["render"].get("max_vector_pts", 40)), 60)
            self._emit({"msg_type": 0x03, "seq": self._next_seq(), "flags": 1, "scale_cm_per_unit": 150, "origin_dx_m": 0, "origin_dy_m": 0, "route_pts": [(-90 + 2 * i, 90 - 2 * i) for i in range(npts)], "side_segs": [(-10, 0, 10, 0)], "pois": []})
            self.metrics["vector_frames_tx"] += 1
        elif tier == "MICRO_BITMAP_PARTIAL" and dist_m <= 500:
            self._emit_bitmap(1024)

    def _handle_gnss(self, ev: dict[str, Any]) -> None:
        if self.state == "Idle":
            self.violations.append("Zero-Spam Idle Silence violated: gnss TX while Idle")
            return
        ts, speed_mps = int(ev["ts_ms"]), float(ev["doppler_speed_mps"])
        if float(ev.get("accel_var", 1.0)) <= 0.05 and float(ev.get("gyro_norm", 1.0)) <= 0.05 and speed_mps < 0.8:
            speed_kph = 0.0
            self.metrics["zupt_clamped_count"] += 1
        else:
            speed_kph = speed_mps * 3.6
            self.departed |= speed_kph >= 10.0
        cam_t, cam_d = 0, 0
        if cand := ev.get("cam_candidate"):
            if int(cand["road_level_z"]) != int(cand["rider_level_z"]):
                self.metrics["baro_false_cam_suppressed"] += 1
            elif _heading_delta(int(ev["heading_deg"]), int(cand["cam_heading_deg"])) > 35:
                self.metrics["decree168_wrong_heading_suppressed"] += 1
            else:
                cam_t, cam_d = int(cand["cam_type"]), int(cand["cam_dist_m"])
        hap = int(ev.get("haptic_req", 0))
        if hap not in {0, 8}:
            if ts - self.last_haptic_ms < int(self.profile["haptic"].get("cooldown_s", 15)) * 1000:
                self.metrics["haptic_cooldown_suppressed"] += 1
                hap = 0
            else:
                self.last_haptic_ms = ts
        dist_m = int(ev["maneuver_dist_m"])
        eco = dist_m > int(self.profile["render"].get("long_straight_freeze_m", 800))
        zf = int(ev.get("zone_flags", 0)) | (0x40 if eco else 0)
        self.metrics["odd_even_ban_flag_seen"] |= bool(zf & 0x10)
        self.metrics["walk_last_mile_seen"] |= int(ev["maneuver_id"]) == 15
        flags = 0x01 | (0x04 if ev.get("in_tunnel") else 0) | (0x40 if ev.get("gps_weak") else 0) | (0x80 if ev.get("speed_limit_verified") else 0)
        self.metrics["in_tunnel_flags_seen"] += int(bool(ev.get("in_tunnel")))
        if int(ev.get("dist_to_dest_m", 9999)) < 25 and self.departed:
            if speed_kph < 5.0:
                if self.dwell_start_ms is None:
                    self.dwell_start_ms = ts
                elif ts - self.dwell_start_ms >= 3000:
                    self.state, flags = "Arrived", flags | 0x08
            else:
                self.dwell_start_ms, self.metrics["premature_arrival_blocked"] = None, True
        else:
            self.dwell_start_ms = None
        self._emit_02(self._next_seq(), flags, 1000, int(round(speed_kph * 10)), int(ev["speed_limit_kph"]), cam_t, cam_d, int(ev["maneuver_id"]), dist_m, max(1, int(ev.get("dist_to_dest_m", 100)) // 100), int(ev["heading_deg"]), hap, int(ev.get("next_maneuver_id", 0)), zf, str(ev["street"]))
        self._send_map(dist_m, eco)

    def _handle_event(self, ev: dict[str, Any]) -> None:
        ts, kind = int(ev["ts_ms"]), ev["kind"]
        if ts < self.last_ts_ms:
            self.violations.append(f"Non-monotonic ts_ms: {ts} < {self.last_ts_ms}")
        self.last_ts_ms = ts
        if kind == "trace_meta":
            return
        if kind == "trip_start":
            self.state, self.trip_id, self.watch_detached, self.dwell_start_ms = "Navigating", int(ev["trip_id"]), False, None
            w, h = self.profile["resolution"]
            self._emit({"msg_type": 0x01, "seq": self._next_seq(), "flags": 0, "vendor_id": VENDOR_IDS[self.profile["vendor"]], "form_factor": FORM_IDS[self.profile["archetype"]], "screen_w": w, "screen_h": h, "corner_radius_px": int(self.profile["corner_radius_px"]), "max_app_ram_kb": min(65535, int(self.profile.get("ram_budget_kb", 256))), "max_msg_bytes": int(self.profile["transport"]["max_msg_bytes"]), "cap_flags": _profile_cap_flags(self.profile), "color_depth_bits": 16, "max_vector_pts": int(self.profile["render"].get("max_vector_pts", 0)), "watch_app_ver": 1 << 16})
        elif kind == "gnss":
            self._handle_gnss(ev)
        elif kind == "api_fault":
            ms = int(ev["fallback_elapsed_ms"]); self.metrics["offline_fallback_ms"] = ms
            if ms < 0 or (int(ev["status_code"]) in {429, 503} and ms >= 200):
                self.violations.append(f"Invalid offline fallback latency: {ms}ms")
        elif kind == "map_drought":
            if int(ev["drought_ms"]) > 5000:
                self._emit({"msg_type": 0x05, "seq": self._next_seq(), "flags": 0, "trip_id": self.trip_id, "event_type": 19, "param1": int(ev["drought_ms"]), "param2": 1, "watch_bat_pct": 75, "rssi_neg": 62})
                self.metrics["anti_black_screen_events"] += 1
        elif kind == "soak_segment":
            ticks, step_ms, dist_m = int(ev["ticks"]), int(ev["step_ms"]), int(ev["maneuver_dist_m"])
            eco = dist_m > int(self.profile["render"].get("long_straight_freeze_m", 800))
            for idx in range(ticks):
                seq = self._next_seq()
                if idx in {0, ticks // 2, ticks - 1}:
                    self._emit_02(seq, 0x81, step_ms, int(ev["speed_kph_x10"]), int(ev["speed_limit_kph"]), 0, 0, 1, dist_m, 500, 0, 0, 1, 0x40 if eco else 0, str(ev["street"]))
                self.metrics["eco_freeze_map_packets"] += int(not eco)
            self.metrics["soak_ticks"] += ticks
            self.last_ts_ms = ts + max(0, ticks - 1) * step_ms
        elif kind == "watch_event":
            tid, et = int(ev["trip_id"]), int(ev["event_type"])
            self._emit({"msg_type": 0x05, "seq": self._next_seq(), "flags": 0, "trip_id": tid, "event_type": et, "param1": int(ev.get("param1", 0)), "param2": int(ev.get("param2", 0)), "watch_bat_pct": int(ev.get("watch_bat_pct", 80)), "rssi_neg": int(ev.get("rssi_neg", 60))})
            if tid != self.trip_id:
                self.metrics["stale_trip_events_dropped"] += 1
            elif et == 9:
                self.watch_detached, self.metrics["detach_kept_navigating"] = True, self.state == "Navigating"
            elif et == 10:
                ms = int(ev.get("resync_ms", 0)); self.watch_detached, self.metrics["resync_ms"] = False, ms
                if ms < 0 or ms >= 300:
                    self.violations.append(f"Invalid ResyncTrip latency: {ms}ms")
        elif kind == "zalo_notif":
            if not ({"Nghe", "Từ chối"}.issubset(ev.get("actions", [])) and not ev.get("uses_chronometer") and "đang gọi" not in str(ev.get("text", "")).lower()):
                self.metrics["zalo_outgoing_blocked"] += 1
                return
            lat_ms = int(ev.get("latency_ms", 0)); self.metrics["zalo_call_latency_ms"] = lat_ms
            if lat_ms < 0 or lat_ms >= 200:
                self.violations.append(f"Invalid CallAlert latency: {lat_ms}ms")
            self._emit({"msg_type": 0x06, "seq": self._next_seq(), "flags": 0x01, "call_id": int(ev["call_id"]), "app_id": int(ev["app_id"]), "caller_utf8": str(ev["caller"])})
            self.metrics["zalo_incoming_emitted"] += 1; self.metrics["p0_preempted_p2"] |= bool(ev.get("has_p2_queued"))
        elif kind == "gmaps_notif":
            k = "gmaps_opt_in_blocked" if not ev.get("opt_in_enabled") else ("gmaps_preview_blocked" if ev.get("is_preview") or not (ev.get("ongoing") and ev.get("category") == "navigation" and ev.get("has_exit_action")) else "gmaps_active_accepted")
            self.metrics[k] += 1
        elif kind == "ble_drop":
            sil, seq_b = int(ev["silence_ms"]), list(ev.get("reconnect_backoff_s", []))
            self.metrics["watchdog_5s_triggered"] |= sil > 5000
            if sil > 10000:
                self.metrics["watchdog_10s_haptic9_triggered"] = True
                self._emit_02(self._next_seq(), 0x01, 1000, 0, 50, 0, 0, 0, 0, 0, 0, 9, 0, 0, "Mất kết nối")
            self.metrics["reconnect_backoff_seq"] = seq_b
            if not seq_b or any(b <= 0 or b > 10 for b in seq_b) or seq_b != sorted(seq_b):
                self.violations.append(f"Invalid reconnect backoff sequence: {seq_b}")
        elif kind == "trip_end":
            self.state = "Idle"
            if self.profile["quirks"].get("single_ble_session_conflict_mifitness"):
                if int(ev.get("yield_after_s", 0)) >= 30: self.metrics["auto_yield_ble_triggered"] = True
                else: self.violations.append("Auto-Yield BLE 30s not satisfied on Mi Fitness-conflicting model")
        elif kind == "idle_window":
            if self.state != "Idle":
                self.violations.append("idle_window encountered while not Idle")
            dur, tx, wk = int(ev["duration_s"]), int(ev.get("spurious_tx", 0)), int(ev.get("spurious_wakeups", 0))
            self.metrics["idle_8h_seconds"] += dur; self.metrics["idle_8h_tx_packets"] += tx; self.metrics["idle_8h_wakeups"] += wk
            self.last_ts_ms = ts + max(0, dur) * 1000
            if tx > 0 or wk > 0:
                self.violations.append(f"Zero-Spam Idle Silence violated: tx={tx}, wakeups={wk}")
        elif kind == "force_bitmap_on_watch":
            if self.profile["render"]["tier"] != "MICRO_BITMAP_PARTIAL":
                self.violations.append(f"Forbidden 0x04 bitmap sent to {self.profile['render']['tier']} model {self.profile['model_id']}")
            else:
                self._emit_bitmap(int(ev.get("bitmap_bytes", 1024)))
        else:
            self.violations.append(f"Unknown trace event kind: {kind}")

    def run(self, events: list[dict[str, Any]]) -> dict[str, Any]:
        tid = next((e.get("trace_id", "unknown") for e in events if e.get("kind") == "trace_meta"), "unknown")
        for ev in events:
            self._handle_event(ev)
        self.metrics["final_state"] = self.state
        return {"trace_id": tid, "model_id": self.profile["model_id"], "passed": not self.violations, "metrics": self.metrics, "violations": self.violations}
