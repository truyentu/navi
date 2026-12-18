//! Tests for 3 Anchor DeviceProfiles, 3-Tier Latest-Only TX, Haptic Matrix, Idle Silence & 4h soak.

use std::fs;
use std::path::{Path, PathBuf};

use uwp_codec_scheduler::{
    call_flags, encode_packet, encode_semver_u32, nav_flags, zone_flags, CallAlertPacket,
    DeviceProfile, HapticCode, HapticController, HapticPreset, HapticRequest, HapticSettings,
    MicroBitmapChunkPacket, NavTelemetryPacket, RenderTier, SchedulerActivity, TransportEncoding,
    TxPacket, TxPriority, TxScheduler, UwpError, UwpPacket, VectorPoint,
    VectorPolylineFramePacket, Vendor,
};

fn profile_path(rel: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../profiles")
        .join(rel)
}

fn load_anchor(rel: &str) -> DeviceProfile {
    let raw = fs::read_to_string(profile_path(rel)).expect("anchor profile file must exist");
    DeviceProfile::from_json(&raw).unwrap_or_else(|e| panic!("invalid anchor {rel}: {e}"))
}

fn nav_wire(seq: u8, dist_m: u32, haptic: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::NavTelemetry(NavTelemetryPacket {
        seq,
        flags: nav_flags::NAV_ACTIVE | nav_flags::SPEED_LIMIT_VERIFIED,
        trip_id: 42,
        ts_delta_ms: 1000,
        speed_kph_x10: 420,
        speed_limit_kph: 50,
        cam_type: 0,
        cam_dist_m: 0,
        maneuver_id: 3,
        roundabout_exit: 0,
        maneuver_dist_m: dist_m,
        eta_min: 12,
        total_rem_hm: 45,
        heading_deg: 90,
        haptic_code: haptic,
        next_maneuver_id: 1,
        zone_flags: if dist_m > 800 {
            zone_flags::ECO_HUD_MODE
        } else {
            0
        },
        street_utf8: "QL.4D Lào Cai".into(),
    }))
    .expect("valid nav telemetry")
}

fn call_wire(seq: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::CallAlert(CallAlertPacket {
        seq,
        flags: call_flags::RINGING_LOOP,
        call_id: 77,
        app_id: 1,
        caller_utf8: "Trần Thị Thu Hà".into(),
    }))
    .expect("valid call alert")
}

fn vector_wire(seq: u8, n_pts: usize) -> Vec<u8> {
    let route_pts = (0..n_pts)
        .map(|i| VectorPoint {
            x: (-60 + (i as i8) * 2).clamp(-127, 127),
            y: (60 - (i as i8) * 2).clamp(-127, 127),
        })
        .collect();
    encode_packet(&UwpPacket::VectorPolylineFrame(
        VectorPolylineFramePacket {
            seq,
            flags: 1,
            scale_cm_per_unit: 150,
            origin_dx_m: 0,
            origin_dy_m: 0,
            route_pts,
            side_segs: vec![],
            pois: vec![],
        },
    ))
    .expect("valid vector frame")
}

fn bitmap_wire(seq: u8, chunk_idx: u8, chunk_total: u8) -> Vec<u8> {
    encode_packet(&UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
        seq,
        flags: 0,
        trip_id: 42,
        bitmap_id: 1,
        chunk_idx,
        chunk_total,
        width: 176,
        height: 200,
        fmt: 2,
        chunk_data: vec![0xAB; 64],
    }))
    .expect("valid bitmap chunk")
}

#[test]
fn three_anchor_profiles_load_validate_and_expose_data_driven_limits() {
    let band9 = load_anchor("xiaomi/band9.json");
    let band9pro = load_anchor("xiaomi/band9pro.json");
    let fit5 = load_anchor("huawei/fit5.json");

    assert_eq!(band9.vendor, Vendor::XiaomiVela);
    assert_eq!(band9.resolution, [192, 490]);
    assert_eq!(band9.render.tier, RenderTier::MicroBitmapPartial);
    assert_eq!(band9.transport.force_unlock_ms, 800);
    assert!(band9.check_packet_supported(0x04).is_ok());
    assert!(band9.check_packet_supported(0x03).is_err());

    assert_eq!(band9pro.resolution, [336, 480]);
    assert_eq!(band9pro.dpr, Some(2.1));
    assert_eq!(band9pro.render.tier, RenderTier::MicroBitmapPartial);

    assert_eq!(fit5.vendor, Vendor::HuaweiLite);
    assert_eq!(fit5.resolution, [408, 480]);
    assert_eq!(fit5.transport.force_unlock_ms, 1500);
    assert_eq!(fit5.effective_encoding(), TransportEncoding::Base64Wrap);
    assert_eq!(fit5.quirks.screen_window.as_deref(), Some("408*480"));
    assert!(fit5.check_packet_supported(0x03).is_ok());
    assert!(fit5.check_packet_supported(0x04).is_err());

    assert!(band9.check_watch_app_version(encode_semver_u32(1, 0, 0)).is_ok());
    assert!(matches!(
        band9.check_watch_app_version(encode_semver_u32(0, 9, 9)),
        Err(UwpError::WatchAppOutdated { .. })
    ));
}

#[test]
fn device_profile_rejects_schema_and_safety_violations() {
    let fit5_raw = fs::read_to_string(profile_path("huawei/fit5.json")).unwrap();
    let bad_window = fit5_raw.replace("408*480", "480*408");
    assert!(matches!(
        DeviceProfile::from_json(&bad_window),
        Err(UwpError::InvalidDeviceProfile(_))
    ));

    let bad_pts = fit5_raw.replace("\"max_vector_pts\": 45", "\"max_vector_pts\": 91");
    assert!(DeviceProfile::from_json(&bad_pts).is_err());

    let bad_cooldown = fit5_raw.replace("\"cooldown_s\": 15", "\"cooldown_s\": 10");
    assert!(DeviceProfile::from_json(&bad_cooldown).is_err());

    let unknown_field = fit5_raw.replace("\"quirks\": {", "\"extra_bad\": 1, \"quirks\": {");
    assert!(DeviceProfile::from_json(&unknown_field).is_err());

    let bad_model_id = fit5_raw.replace("huawei.watch_fit5", "Huawei-Fit5");
    assert!(DeviceProfile::from_json(&bad_model_id).is_err());
}

#[test]
fn scheduler_enforces_3_tier_latest_only_preemption_and_force_unlock() {
    let band9 = load_anchor("xiaomi/band9.json");
    let mut sched = TxScheduler::new(band9);
    sched.set_activity(SchedulerActivity::Navigating);

    // Enqueue 3 P1 frames back-to-back: only latest survives (latest-only, never FIFO).
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 1, wire_bytes: nav_wire(1, 300, 0) })
        .unwrap());
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 2, wire_bytes: nav_wire(2, 250, 0) })
        .unwrap());
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 3, wire_bytes: nav_wire(3, 200, 0) })
        .unwrap());
    assert_eq!(sched.stats().p1_overwritten, 2);

    // Enqueue 2-chunk P2 bitmap and 1 P0 CallAlert: P0 must preempt both P1 and P2.
    assert!(sched
        .enqueue_p2_batch(vec![
            TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 10, wire_bytes: bitmap_wire(10, 0, 2) },
            TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 11, wire_bytes: bitmap_wire(11, 1, 2) },
        ])
        .unwrap());
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 99, wire_bytes: call_wire(99) })
        .unwrap());

    let first = sched.poll_next(1_000).expect("P0 must dispatch first");
    assert_eq!(first.priority, TxPriority::P0Critical);
    assert_eq!(first.seq, 99);

    // Single-in-flight blocks before 800ms force_unlock_ms without ACK.
    assert!(sched.poll_next(1_799).is_none());
    // Stale ACK does not unlock.
    assert!(!sched.ack(55, 1_500));
    assert!(sched.poll_next(1_799).is_none());

    // Force-unlock triggers at +800ms (read from profile, not hardcoded).
    let second = sched.poll_next(1_800).expect("force-unlock must ship latest P1");
    assert_eq!(second.priority, TxPriority::P1LatestTelemetry);
    assert_eq!(second.seq, 3);
    assert_eq!(sched.stats().force_unlocks, 1);

    // Normal ACK immediately unlocks P2 chunk 0.
    assert!(sched.ack(3, 1_850));
    let third = sched.poll_next(1_850).expect("P2 chunk 0 after P1 ACK");
    assert_eq!(third.priority, TxPriority::P2PreemptibleMap);
    assert_eq!(third.seq, 10);

    // WatchDetached keeps Navigating active and suppresses P2, then Resync resumes P2.
    sched.set_watch_detached(true);
    assert_eq!(sched.activity(), SchedulerActivity::Navigating);
    assert!(sched.ack(10, 1_900));
    assert!(sched.poll_next(1_900).is_none());
    assert!(!sched
        .enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 12, wire_bytes: bitmap_wire(12, 0, 1) })
        .unwrap());
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 13, wire_bytes: nav_wire(13, 120, 0) })
        .unwrap());
    assert_eq!(sched.poll_next(1_950).map(|p| p.seq), Some(13));
    assert!(sched.ack(13, 1_960));
    assert!(sched.stats().dropped_detached_map >= 1);

    sched.set_watch_detached(false);
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 14, wire_bytes: bitmap_wire(14, 0, 1) })
        .unwrap());
    assert_eq!(sched.poll_next(2_000).map(|p| p.seq), Some(14));
}

#[test]
fn scheduler_enforces_zero_spam_idle_silence_and_huawei_profile_guards() {
    let fit5 = load_anchor("huawei/fit5.json");
    let mut sched = TxScheduler::new(fit5);

    // 8-hour idle silence: 0x02 telemetry & 0x03 vector MUST produce 0 TX packets.
    assert_eq!(sched.activity(), SchedulerActivity::Idle);
    assert!(!sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 1, wire_bytes: nav_wire(1, 200, 0) })
        .unwrap());
    assert!(!sched
        .enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 2, wire_bytes: vector_wire(2, 20) })
        .unwrap());
    assert!(sched.poll_next(28_800_000).is_none());
    assert_eq!(sched.stats().tx_dispatched, 0);
    assert_eq!(sched.stats().dropped_idle_silence, 2);

    // P0 incoming CallAlert (0x06) IS allowed even during Idle.
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 3, wire_bytes: call_wire(3) })
        .unwrap());
    let call_pkt = sched.poll_next(28_800_100).expect("0x06 allowed in Idle");
    assert_eq!(call_pkt.seq, 3);
    // Huawei Fit 5 force_unlock_ms is 1500ms (not 800ms!).
    assert!(sched.poll_next(28_801_599).is_none());
    assert!(sched.ack(3, 28_800_200));

    // Huawei Lite strictly forbids 0x04 bitmap packets.
    sched.set_activity(SchedulerActivity::Navigating);
    let err = sched
        .enqueue(TxPacket { priority: TxPriority::P2PreemptibleMap, seq: 4, wire_bytes: bitmap_wire(4, 0, 1) })
        .unwrap_err();
    assert!(matches!(err, UwpError::UnsupportedPacketForProfile { msg_type: 0x04, .. }));

    // Transitioning back to Idle flushes queued P1/P2 telemetry & map packets.
    assert!(sched
        .enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq: 5, wire_bytes: nav_wire(5, 300, 0) })
        .unwrap());
    sched.set_activity(SchedulerActivity::Idle);
    assert!(sched.poll_next(28_805_000).is_none());

    // Bounded P0 queue returns QueueFull rather than growing unboundedly.
    let band9 = load_anchor("xiaomi/band9.json");
    let mut bounded = TxScheduler::with_p0_capacity(band9.clone(), 1);
    assert!(bounded
        .enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 1, wire_bytes: call_wire(1) })
        .unwrap());
    assert!(matches!(
        bounded.enqueue(TxPacket { priority: TxPriority::P0Critical, seq: 2, wire_bytes: call_wire(2) }),
        Err(UwpError::QueueFull { capacity: 1 })
    ));

    // Transport MTU enforcement for BASE64_WRAP (769B -> 1028 B64 chars > 1024).
    let fit5_prof = load_anchor("huawei/fit5.json");
    assert!(fit5_prof.check_transport_fit(768).is_ok());
    assert!(matches!(
        fit5_prof.check_transport_fit(769),
        Err(UwpError::TransportMtuExceeded { .. })
    ));
}

#[test]
fn haptic_matrix_enforces_15s_cooldown_presets_and_call_mute() {
    let mut settings = HapticSettings {
        cooldown_s: 5, // Below 15s floor — controller MUST clamp to >= 15s.
        ..HapticSettings::default()
    };
    let mut ctrl = HapticController::new(settings, 15);
    assert_eq!(ctrl.effective_cooldown_s(), 15);

    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::SpeedCamAlert, maneuver_dist_m: Some(250), call_id: None }, 1_000),
        HapticCode::SpeedCamAlert
    );
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(30), call_id: None }, 15_999),
        HapticCode::None
    );
    assert_eq!(ctrl.suppressed_by_cooldown(), 1);
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::TurnLeft, maneuver_dist_m: Some(30), call_id: None }, 16_000),
        HapticCode::TurnLeft
    );

    // Arrived (8) bypasses nav cooldown.
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::Arrived, maneuver_dist_m: Some(10), call_id: None }, 16_500),
        HapticCode::Arrived
    );

    // DriverFocus: suppresses PreTurn200m & turns >= 50m, allows turns < 50m & SpeedCam.
    settings.preset = HapticPreset::DriverFocus;
    ctrl.update_settings(settings);
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::PreTurn200m, maneuver_dist_m: Some(180), call_id: None }, 40_000),
        HapticCode::None
    );
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::TurnRight, maneuver_dist_m: Some(80), call_id: None }, 40_000),
        HapticCode::None
    );
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::TurnRight, maneuver_dist_m: Some(45), call_id: None }, 40_000),
        HapticCode::TurnRight
    );

    // MuteCallAlert suppresses that call_id until cleared.
    ctrl.mute_call(77);
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::IncomingCallLoop, maneuver_dist_m: None, call_id: Some(77) }, 41_000),
        HapticCode::None
    );
    ctrl.clear_muted_call(77);
    assert_eq!(
        ctrl.evaluate(HapticRequest { code: HapticCode::IncomingCallLoop, maneuver_dist_m: None, call_id: Some(77) }, 42_000),
        HapticCode::IncomingCallLoop
    );
}

#[test]
fn soak_4h_14400_ticks_across_all_three_anchors_with_zero_drift() {
    for rel in ["xiaomi/band9.json", "xiaomi/band9pro.json", "huawei/fit5.json"] {
        let profile = load_anchor(rel);
        let mut sched = TxScheduler::new(profile.clone());
        let mut haptic = HapticController::new(HapticSettings::default(), profile.effective_haptic_cooldown_s());
        sched.set_activity(SchedulerActivity::Navigating);

        for tick in 0..14_400u64 {
            let now_ms = tick * 1_000;
            let seq = (tick & 0xFF) as u8;
            let dist_m = if tick % 120 < 100 { 1_200 } else { 250 };
            let req = if tick % 10 == 0 { HapticCode::SpeedCamAlert } else { HapticCode::None };
            let hap = haptic.evaluate(HapticRequest { code: req, maneuver_dist_m: Some(dist_m), call_id: None }, now_ms);
            let wire = nav_wire(seq, dist_m, hap.as_u8());
            assert!(sched.enqueue(TxPacket { priority: TxPriority::P1LatestTelemetry, seq, wire_bytes: wire }).unwrap());
            let pkt = sched.poll_next(now_ms).expect("1Hz tick must dispatch cleanly");
            assert!(sched.ack(pkt.seq, now_ms + 50));
            assert_eq!(sched.is_eco_long_straight(dist_m), dist_m > 800);
        }
        assert_eq!(sched.stats().tx_dispatched, 14_400);
        assert_eq!(sched.stats().force_unlocks, 0);
        assert!(haptic.suppressed_by_cooldown() > 0);
    }
}
