//! R3 negative, safety, edge-case & mixed-traffic 4h soak tests.

use std::fs;
use std::path::{Path, PathBuf};

use uwp_codec_scheduler::{
    call_flags, crc8_ccitt, decode_packet, encode_packet, encode_raw_frame, nav_flags,
    truncate_utf8, CallAlertPacket, DeviceProfile, HapticCode, HapticController, HapticPreset,
    HapticRequest, HapticSettings, MicroBitmapChunkPacket, NavTelemetryPacket, RawUwpFrame,
    RenderTier, SchedulerActivity, SideSegment, TxPacket, TxPriority, TxScheduler, UwpError,
    UwpPacket, VectorPoi, VectorPoint, VectorPolylineFramePacket, WatchEventPacket, UWP_MAGIC_V1,
};

fn profile_path(rel: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../profiles").join(rel)
}

fn load_anchor(rel: &str) -> DeviceProfile {
    DeviceProfile::from_json(&fs::read_to_string(profile_path(rel)).unwrap()).unwrap()
}

fn with_crc(mut body: Vec<u8>) -> Vec<u8> {
    body.push(crc8_ccitt(&body));
    body
}

fn nav_wire(seq: u8, dist_m: u32, haptic: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::NavTelemetry(NavTelemetryPacket {
        seq, flags: nav_flags::NAV_ACTIVE, trip_id: 7, ts_delta_ms: 1000,
        speed_kph_x10: 360, speed_limit_kph: 50, cam_type: 0, cam_dist_m: 0,
        maneuver_id: 3, roundabout_exit: 0, maneuver_dist_m: dist_m, eta_min: 10,
        total_rem_hm: 30, heading_deg: 90, haptic_code: haptic, next_maneuver_id: 1,
        zone_flags: 0, street_utf8: "QL.1A".into(),
    })).unwrap()
}

fn call_wire(seq: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::CallAlert(CallAlertPacket {
        seq, flags: call_flags::RINGING_LOOP, call_id: 9, app_id: 1, caller_utf8: "An".into(),
    })).unwrap()
}

fn vector_wire(seq: u8, n_pts: usize) -> Vec<u8> {
    let route_pts = (0..n_pts)
        .map(|i| VectorPoint { x: ((i as i8) % 100) - 50, y: 50 - ((i as i8) % 100) })
        .collect();
    encode_packet(&UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
        seq, flags: 1, scale_cm_per_unit: 150, origin_dx_m: 0, origin_dy_m: 0,
        route_pts, side_segs: vec![], pois: vec![],
    })).unwrap()
}

fn bitmap_wire(seq: u8, idx: u8, total: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
        seq, flags: 0, trip_id: 7, bitmap_id: 2, chunk_idx: idx, chunk_total: total,
        width: 176, height: 200, fmt: 2, chunk_data: vec![0x55; 64],
    })).unwrap()
}

fn watch_ev_wire(seq: u8, event_type: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq, flags: 0, trip_id: 7, event_type, param1: 0, param2: 0,
        watch_bat_pct: 80, rssi_neg: 60,
    })).unwrap()
}

#[test]
fn transport_fit_never_overflows_on_usize_max_and_rejects_null_and_bad_profile_fields() {
    let fit5 = load_anchor("huawei/fit5.json");
    assert!(matches!(fit5.check_transport_fit(usize::MAX), Err(UwpError::TransportMtuExceeded { .. })));
    assert!(matches!(fit5.check_transport_fit(usize::MAX - 2), Err(UwpError::TransportMtuExceeded { .. })));

    let mut flat = fit5.clone();
    flat.transport.encoding = Some(uwp_codec_scheduler::TransportEncoding::FlatInt32Array);
    flat.transport.max_msg_bytes = 512;
    assert!(flat.check_transport_fit(508).is_ok());
    assert!(matches!(flat.check_transport_fit(509), Err(UwpError::TransportMtuExceeded { .. })));
    assert!(matches!(flat.check_transport_fit(usize::MAX), Err(UwpError::TransportMtuExceeded { .. })));

    let fit5_raw = fs::read_to_string(profile_path("huawei/fit5.json")).unwrap();
    let null_dpr = fit5_raw.replace("\"quirks\": {", "\"dpr\": null, \"quirks\": {");
    assert!(DeviceProfile::from_json(&null_dpr).is_err());

    let dup_plat = fit5_raw.replace("[\"ios\", \"android\"]", "[\"ios\", \"ios\"]");
    assert!(DeviceProfile::from_json(&dup_plat).is_err());
    let empty_plat = fit5_raw.replace("[\"ios\", \"android\"]", "[]");
    assert!(DeviceProfile::from_json(&empty_plat).is_err());

    let bad_sha = fit5_raw.replace("\"quirks\": {", "\"pinned_rpk_sha256\": \"xyz\", \"quirks\": {");
    assert!(DeviceProfile::from_json(&bad_sha).is_err());
    let bad_ver = fit5_raw.replace("\"1.0.0\"", "\"1.0\"");
    assert!(DeviceProfile::from_json(&bad_ver).is_err());
    let bad_unlock = fit5_raw.replace("1500", "50");
    assert!(DeviceProfile::from_json(&bad_unlock).is_err());

    for bad_dpr in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY, 0.5, 4.5] {
        let mut p = fit5.clone();
        p.dpr = Some(bad_dpr);
        assert!(p.validate().is_err());
    }
    // Watch app version high-byte 0x01_00_00_00 (major=256) must NOT wrap to 0.0.0!
    assert!(fit5.check_watch_app_version(0x01_00_00_00).is_ok());
}

#[test]
fn scheduler_guards_priority_binding_vector_pts_idle_p0_and_profile_switch() {
    let band9 = load_anchor("xiaomi/band9.json");
    let fit5 = load_anchor("huawei/fit5.json");
    let mut sched = TxScheduler::new(band9);
    sched.set_activity(SchedulerActivity::Navigating);

    // 0x04 bitmap CANNOT masquerade as P0Critical or P1LatestTelemetry.
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P0Critical, seq: 1, wire_bytes: bitmap_wire(1, 0, 1),
    }).is_err());
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P1LatestTelemetry, seq: 2, wire_bytes: call_wire(2),
    }).is_err());

    // Queue 0x04 P2 + 0x02 P0 burst + in-flight P1, then switch profile mid-flight to Fit 5.
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P1LatestTelemetry, seq: 10, wire_bytes: nav_wire(10, 200, 0),
    }).unwrap());
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P2PreemptibleMap, seq: 11, wire_bytes: bitmap_wire(11, 0, 1),
    }).unwrap());
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P0Critical, seq: 12, wire_bytes: nav_wire(12, 100, 5),
    }).unwrap());
    let _in_flight = sched.poll_next(1_000).unwrap();

    // Switching band9 -> fit5 MUST purge forbidden 0x04 and unlock old-watch in_flight.
    sched.set_profile(fit5.clone()).unwrap();
    assert_eq!(sched.poll_next(1_050).map(|p| p.seq), Some(10));
    assert!(sched.ack(10, 1_060));
    assert!(sched.poll_next(1_070).is_none(), "0x04 must never leak to Huawei Fit 5");

    // Switching to an invalid profile returns InvalidDeviceProfile and leaves state intact.
    let mut bad_prof = fit5.clone();
    bad_prof.transport.force_unlock_ms = 10;
    assert!(sched.set_profile(bad_prof).is_err());

    // Fit 5 enforces max_vector_pts = 45 (rejects 60-point 0x03 even if wire < 600B & < 1024 B64).
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P2PreemptibleMap, seq: 20, wire_bytes: vector_wire(20, 45),
    }).unwrap());
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P2PreemptibleMap, seq: 21, wire_bytes: vector_wire(21, 60),
    }).is_err());

    // tx_seq mismatch, empty P2 batch, and oversized (>255) P2 batch rejected cleanly.
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P1LatestTelemetry, seq: 99, wire_bytes: nav_wire(22, 100, 0),
    }).is_err());
    assert!(!sched.enqueue_p2_batch(vec![]).unwrap());
    assert!(sched.enqueue_p2_batch(vec![TxPacket {
        priority: TxPriority::P1LatestTelemetry, seq: 23, wire_bytes: nav_wire(23, 100, 0),
    }]).is_err());
    assert!(sched.enqueue_p2_batch((0..256).map(|i| TxPacket {
        priority: TxPriority::P2PreemptibleMap, seq: i as u8, wire_bytes: vector_wire(i as u8, 2),
    }).collect()).is_err());
    let mut cap0 = TxScheduler::with_p0_capacity(fit5.clone(), 0);
    assert!(cap0.enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 1, wire_bytes: call_wire(1) }).unwrap());
    assert!(matches!(
        cap0.enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 2, wire_bytes: call_wire(2) }),
        Err(UwpError::QueueFull { capacity: 1 })
    ));

    // Navigating -> Idle purges stale 0x02 P0 bursts while retaining 0x06 CallAlert
    // AND preserves in_flight single-in-flight invariant across rapid transitions.
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P0Critical, seq: 30, wire_bytes: nav_wire(30, 50, 5),
    }).unwrap());
    assert!(sched.enqueue(TxPacket {
        priority: TxPriority::P0Critical, seq: 31, wire_bytes: call_wire(31),
    }).unwrap());
    sched.set_activity(SchedulerActivity::Idle);
    let next = sched.poll_next(2_000).expect("0x06 CallAlert survives Idle");
    assert_eq!(next.seq, 31);
    assert!(sched.ack(31, 2_050));
    assert!(sched.poll_next(2_100).is_none(), "stale 0x02 P0 burst must not leak in Idle");

    // Non-monotonic now_ms never falsely force-unlocks; foreground P0 works in Idle.
    assert!(sched.enqueue_foreground_p0(TxPacket {
        priority: TxPriority::P0Critical, seq: 40, wire_bytes: watch_ev_wire(40, 6),
    }).unwrap());
    assert!(sched.enqueue_foreground_p0(TxPacket {
        priority: TxPriority::P0Critical, seq: 41, wire_bytes: nav_wire(41, 100, 0),
    }).is_err());
    assert_eq!(sched.poll_next(5_000).map(|p| p.seq), Some(40));
    assert!(sched.poll_next(4_000).is_none());
    assert!(sched.ack(40, 5_010));
}

#[test]
fn codec_edge_cases_and_no_oom_on_malformed_lengths() {
    assert_eq!(truncate_utf8("Hoàng", 0), "");

    // 0x01 overflow 25B, 0x05 13B/15B
    assert!(matches!(decode_packet(&with_crc(vec![UWP_MAGIC_V1, 0x01, 1, 0].into_iter().chain([0u8; 20]).collect())), Err(UwpError::Overflow { msg_type: 0x01, .. })));
    assert!(matches!(decode_packet(&with_crc(vec![UWP_MAGIC_V1, 0x05, 1, 0, 1, 0, 7, 0, 0, 0, 0, 50])), Err(UwpError::Truncated { .. })));
    assert!(matches!(decode_packet(&with_crc(vec![UWP_MAGIC_V1, 0x05, 1, 0, 1, 0, 7, 0, 0, 0, 0, 50, 60, 0])), Err(UwpError::Overflow { msg_type: 0x05, .. })));

    // 0x03 count overflow 255/255/255 in 14B frame -> LengthMismatch with 0 OOM
    let b03_bomb = vec![UWP_MAGIC_V1, 0x03, 1, 0, 150, 0, 0, 0, 0, 0, 255, 255, 255];
    assert!(matches!(decode_packet(&with_crc(b03_bomb)), Err(UwpError::LengthMismatch { msg_type: 0x03, .. })));

    // 0x03 scale=0, side_seg -128, poi cam_type=5
    assert!(encode_packet(&UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
        seq: 1, flags: 0, scale_cm_per_unit: 0, origin_dx_m: 0, origin_dy_m: 0,
        route_pts: vec![], side_segs: vec![], pois: vec![],
    })).is_err());
    assert!(encode_packet(&UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
        seq: 1, flags: 0, scale_cm_per_unit: 100, origin_dx_m: 0, origin_dy_m: 0,
        route_pts: vec![], side_segs: vec![SideSegment { x1: -128, y1: 0, x2: 0, y2: 0 }], pois: vec![],
    })).is_err());
    assert!(encode_packet(&UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
        seq: 1, flags: 0, scale_cm_per_unit: 100, origin_dx_m: 0, origin_dy_m: 0,
        route_pts: vec![], side_segs: vec![], pois: vec![VectorPoi { x: 0, y: 0, cam_type: 5 }],
    })).is_err());

    // 0x04 empty chunk both encode & decode, and 681B encode overflow
    assert!(encode_packet(&UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
        seq: 1, flags: 0, trip_id: 1, bitmap_id: 1, chunk_idx: 0, chunk_total: 1,
        width: 10, height: 10, fmt: 2, chunk_data: vec![],
    })).is_err());
    assert!(encode_packet(&UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
        seq: 1, flags: 0, trip_id: 1, bitmap_id: 1, chunk_idx: 0, chunk_total: 1,
        width: 10, height: 10, fmt: 2, chunk_data: vec![0; 681],
    })).is_err());
    let b04_empty = vec![UWP_MAGIC_V1, 0x04, 1, 0, 1, 0, 1, 0, 1, 10, 10, 2];
    assert!(matches!(decode_packet(&with_crc(b04_empty)), Err(UwpError::Truncated { .. })));

    // encode_raw_frame rejects oversized payload before allocating full copy
    assert!(matches!(
        encode_raw_frame(&RawUwpFrame { msg_type: 0x02, seq: 1, flags: 0, payload: vec![0; 1024] }),
        Err(UwpError::Overflow { msg_type: 0x02, .. })
    ));
}

#[test]
fn haptic_presets_toggles_and_mixed_traffic_4h_soak() {
    // Master off suppresses even Arrived / LinkLost / IncomingCallLoop.
    let mut ctrl = HapticController::new(HapticSettings { master_enabled: false, ..Default::default() }, 20);
    assert_eq!(ctrl.effective_cooldown_s(), 20);
    for code in [HapticCode::Arrived, HapticCode::LinkLost, HapticCode::IncomingCallLoop] {
        assert_eq!(ctrl.evaluate(HapticRequest { code, maneuver_dist_m: Some(10), call_id: Some(1) }, 1_000), HapticCode::None);
    }

    // SpeedCamOnly blocks turns/OffRoute, allows SpeedCam & OverSpeed; LinkLost bypasses cooldown.
    ctrl.update_settings(HapticSettings { preset: HapticPreset::SpeedCamOnly, ..Default::default() });
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(20), call_id: None }, 1_000), HapticCode::None);
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::SpeedCamAlert, maneuver_dist_m: Some(200), call_id: None }, 1_000), HapticCode::SpeedCamAlert);
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::LinkLost, maneuver_dist_m: None, call_id: None }, 2_000), HapticCode::LinkLost);
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::OverSpeed, maneuver_dist_m: None, call_id: None }, 500), HapticCode::None);

    // DriverFocus exact boundary dist = 50m & None & OffRoute suppressed; Off & toggles gated.
    ctrl.update_settings(HapticSettings { preset: HapticPreset::DriverFocus, ..Default::default() });
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(50), call_id: None }, 30_000), HapticCode::None);
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: None, call_id: None }, 30_000), HapticCode::None);
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::OffRoute, maneuver_dist_m: Some(10), call_id: None }, 30_000), HapticCode::None);
    ctrl.update_settings(HapticSettings { preset: HapticPreset::Off, ..Default::default() });
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::SpeedCamAlert, maneuver_dist_m: Some(100), call_id: None }, 60_000), HapticCode::None);
    ctrl.update_settings(HapticSettings {
        turns_enabled: false, speedcam_enabled: false, overspeed_enabled: false, calls_enabled: false,
        ..Default::default()
    });
    for code in [HapticCode::TurnLeft, HapticCode::SpeedCamAlert, HapticCode::OverSpeed, HapticCode::IncomingCallLoop] {
        assert_eq!(ctrl.evaluate(HapticRequest { code, maneuver_dist_m: Some(10), call_id: Some(1) }, 90_000), HapticCode::None);
    }
    ctrl.set_profile_cooldown_s(25);
    assert_eq!(ctrl.effective_cooldown_s(), 25);
    ctrl.mute_call(55);
    ctrl.clear_all_muted_calls();
    ctrl.update_settings(HapticSettings::default());
    assert_eq!(ctrl.evaluate(HapticRequest { code: HapticCode::IncomingCallLoop, maneuver_dist_m: None, call_id: Some(55) }, 91_000), HapticCode::IncomingCallLoop);

    // Enriched 4h (14,400-tick) mixed-traffic soak across all 3 Anchors.
    for rel in ["xiaomi/band9.json", "xiaomi/band9pro.json", "huawei/fit5.json"] {
        let profile = load_anchor(rel);
        let unlock_ms = profile.transport.force_unlock_ms as u64;
        let mut sched = TxScheduler::new(profile.clone());
        sched.set_activity(SchedulerActivity::FreeRide);
        for tick in 0..14_400u64 {
            let now_ms = tick * 2_000;
            let seq = (tick & 0xFF) as u8;
            let dist_m = if tick % 60 < 40 { 1_100 } else { 300 };
            if tick == 7_000 { sched.set_watch_detached(true); }
            if tick == 7_100 { sched.set_watch_detached(false); }
            sched.enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq, wire_bytes: nav_wire(seq, dist_m, 0) }).unwrap();
            if dist_m <= 800 && !sched.is_watch_detached() {
                let p2_seq = seq.wrapping_add(1);
                let map_wire = match profile.render.tier {
                    RenderTier::MicroBitmapPartial => bitmap_wire(p2_seq, 0, 1),
                    RenderTier::VectorCanvas => vector_wire(p2_seq, 30),
                    RenderTier::TextOnly => unreachable!(),
                };
                sched.enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: p2_seq, wire_bytes: map_wire }).unwrap();
            }
            if tick % 1_800 == 900 {
                let cseq = seq.wrapping_add(2);
                sched.enqueue(TxPacket { priority: TxPriority::P0Critical, seq: cseq, wire_bytes: call_wire(cseq) }).unwrap();
                let first = sched.poll_next(now_ms).unwrap();
                assert_eq!(first.priority, TxPriority::P0Critical);
                // Drop ACK on one call to verify force_unlock recovery.
                let next = sched.poll_next(now_ms + unlock_ms).unwrap();
                assert!(sched.ack(next.seq, now_ms + unlock_ms + 20));
            } else {
                let p = sched.poll_next(now_ms).unwrap();
                assert!(sched.ack(p.seq, now_ms + 30));
                if let Some(p2) = sched.poll_next(now_ms + 60) {
                    assert_eq!(p2.priority, TxPriority::P2PreemptibleMap);
                    assert!(sched.ack(p2.seq, now_ms + 90));
                }
            }
        }
        assert!(sched.stats().force_unlocks >= 1);
        assert!(sched.stats().tx_dispatched >= 14_400);
    }
}

#[test]
fn clear_non_critical_purges_p1_p2_preserving_p0_and_is_request_enabled_is_pure() {
    let profile = load_anchor("xiaomi/band9pro.json");
    let mut sched = TxScheduler::new(profile);
    sched.set_activity(SchedulerActivity::Navigating);
    sched.enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 1, wire_bytes: nav_wire(1, 200, 0) }).unwrap();
    sched.enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 2, wire_bytes: bitmap_wire(2, 0, 1) }).unwrap();
    sched.enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 3, wire_bytes: call_wire(3) }).unwrap();
    sched.clear_non_critical();
    let p0 = sched.poll_next(1_000).expect("P0 CallAlert must remain");
    assert_eq!((p0.priority, p0.seq), (TxPriority::P0Critical, 3));
    assert!(sched.ack(3, 1_010));
    assert!(sched.poll_next(1_020).is_none(), "P1 and P2 must be purged");

    let mut ctrl = HapticController::new(
        HapticSettings {
            preset: HapticPreset::DriverFocus,
            speedcam_enabled: false,
            ..Default::default()
        },
        15,
    );
    assert!(!ctrl.is_request_enabled(HapticRequest { code: HapticCode::OffRoute, maneuver_dist_m: Some(20), call_id: None }));
    assert!(!ctrl.is_request_enabled(HapticRequest { code: HapticCode::SpeedCamAlert, maneuver_dist_m: Some(20), call_id: None }));
    assert!(ctrl.is_request_enabled(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(30), call_id: None }));
    // Pure read-only check must not consume cooldown or increment suppressed counter.
    assert_eq!(ctrl.suppressed_by_cooldown(), 0);
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(30), call_id: None }, 1_000),
        HapticCode::TurnLeft
    );
}
