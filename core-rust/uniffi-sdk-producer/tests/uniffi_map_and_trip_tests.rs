//! TDD Contract Tests (Part 2) for `M08 uniffi-sdk-producer`:
//! Zero-Spam Idle Silence, CallAlert, ZUPT, Personal Pin, Detach/trip_id fencing & Map Packer.

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use map_packer::{encode_indexed_png, IndexedColorDepth};
use navi_core::{
    decode_uwp_frame, CallAlertInput, GeoPoint, HapticPreset, HapticSettings, NaviCoreSession,
    NaviError, PersonalPinInput, RouteRequest, SensorSample, SessionConfig, TravelMode, TripState,
    TxPriority,
};
use nav_engine::{encode_polyline6, GeoPoint as NavGeoPoint};
use uwp_codec_scheduler::{
    decode_packet, encode_packet, watch_events, zone_flags, UwpPacket, WatchEventPacket,
};

fn repo_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .to_path_buf()
}

fn session_with_profile(rel: &str) -> NaviCoreSession {
    NaviCoreSession::new(SessionConfig {
        api_base_url: String::new(),
        device_token: "tok-test-02".into(),
        device_profile_json: fs::read_to_string(repo_root().join(rel)).unwrap(),
    })
    .unwrap()
}

#[test]
fn idle_silence_call_alert_zupt_personal_pin_and_detach_fencing() {
    let session = session_with_profile("profiles/xiaomi/band9.json");
    assert_eq!(session.get_trip_snapshot().state, TripState::Idle);

    // Zero-Spam Idle Silence: sensor sample while Idle emits 0 frames.
    session.push_sensor_sample(SensorSample {
        timestamp_ms: 1_000,
        lat: 10.7769,
        lon: 106.7009,
        accuracy_m: 5.0,
        doppler_speed_mps: Some(10.0),
        bearing_deg: Some(0.0),
        accel_var: Some(0.8),
        gyro_norm: Some(0.2),
        pressure_hpa: Some(1012.0),
    });
    assert!(session.poll_next_tx_frame(1_000).is_none());

    // Incoming Call Alert (P0 0x06) IS allowed during Idle.
    session.push_incoming_call(CallAlertInput {
        call_id: 77,
        app_id: 2,
        caller_name: "Nguyễn Văn Minh — Giao hàng Quận 1 Thủ Đức TP.HCM".into(),
        is_ringing: true,
        is_ended: false,
        is_video_call: false,
    });
    let call_tx = session.poll_next_tx_frame(1_100).unwrap();
    assert_eq!(call_tx.priority, TxPriority::P0Critical);
    let decoded_call = decode_uwp_frame(call_tx.wire_bytes).unwrap();
    assert_eq!(decoded_call.msg_type, 0x06);
    assert_eq!(decoded_call.flags & 0x01, 0x01);
    session.ack_tx_frame(call_tx.seq, 1_200);

    // Watch MUTE_CALL_ALERT (17) suppresses ringing loop bit for call_id=77.
    let mute_05 = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 5,
        flags: 0,
        trip_id: 0,
        event_type: watch_events::MUTE_CALL_ALERT,
        param1: 77,
        param2: 0,
        watch_bat_pct: 80,
        rssi_neg: 60,
    }))
    .unwrap();
    assert_eq!(
        session.handle_watch_bytes(mute_05).unwrap().unwrap().event_type,
        watch_events::MUTE_CALL_ALERT
    );
    session.push_incoming_call(CallAlertInput {
        call_id: 77,
        app_id: 2,
        caller_name: "Minh".into(),
        is_ringing: true,
        is_ended: false,
        is_video_call: false,
    });
    let muted_tx = session.poll_next_tx_frame(1_300).unwrap();
    assert_eq!(decode_uwp_frame(muted_tx.wire_bytes).unwrap().flags & 0x01, 0);
    session.ack_tx_frame(muted_tx.seq, 1_400);

    // Add personal pin 150m North of rider & start Free-Ride.
    session.add_personal_pin(PersonalPinInput {
        lat: 10.77825,
        lon: 106.7009,
        cam_type: 2,
        speed_limit_kph: Some(50),
        heading_deg: Some(0),
    });
    session.set_haptic_settings(HapticSettings {
        preset: HapticPreset::Full,
        master_enabled: true,
        turns_enabled: true,
        speedcam_enabled: true,
        overspeed_enabled: true,
        calls_enabled: true,
        strength_level: 2,
        cooldown_s: 5,
    });
    let tid = session.start_free_ride();
    assert_eq!(tid, 1);

    // ZUPT stationary lock -> speed_kph_x10 == 0 even with tiny GPS drift.
    session.push_sensor_sample(SensorSample {
        timestamp_ms: 2_000,
        lat: 10.7769,
        lon: 106.7009,
        accuracy_m: 6.0,
        doppler_speed_mps: Some(0.3),
        bearing_deg: Some(0.0),
        accel_var: Some(0.01),
        gyro_norm: Some(0.02),
        pressure_hpa: Some(1012.0),
    });
    let snap_zupt = session.get_trip_snapshot();
    assert_eq!(snap_zupt.speed_kph_x10, 0);
    assert_eq!(snap_zupt.cam_type, 2);
    assert_eq!(snap_zupt.speed_limit_kph, 50);
    assert!(snap_zupt.cam_dist_m > 100 && snap_zupt.cam_dist_m < 200);

    let p1 = session.poll_next_tx_frame(2_000).unwrap();
    assert_eq!(p1.priority, TxPriority::P1LatestTelemetry);
    assert!(session.poll_next_tx_frame(2_050).is_none());
    session.ack_tx_frame(p1.seq, 2_100);

    // Stale trip_id STOP_NAV MUST be dropped (returns None, trip remains Navigating).
    let stale_stop = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 6,
        flags: 0,
        trip_id: 999,
        event_type: watch_events::STOP_NAV,
        param1: 0,
        param2: 0,
        watch_bat_pct: 75,
        rssi_neg: 65,
    }))
    .unwrap();
    assert_eq!(session.handle_watch_bytes(stale_stop).unwrap(), None);
    assert_eq!(session.get_trip_snapshot().state, TripState::Navigating);

    // Detach != End Trip.
    let detach = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 7,
        flags: 0,
        trip_id: tid,
        event_type: watch_events::WATCH_DETACHED,
        param1: 0,
        param2: 0,
        watch_bat_pct: 75,
        rssi_neg: 65,
    }))
    .unwrap();
    assert_eq!(
        session.handle_watch_bytes(detach).unwrap().unwrap().event_type,
        watch_events::WATCH_DETACHED
    );
    let snap_det = session.get_trip_snapshot();
    assert_eq!(snap_det.state, TripState::Navigating);
    assert!(snap_det.watch_detached);

    // Valid STOP_NAV ends trip -> Idle.
    let valid_stop = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 8,
        flags: 0,
        trip_id: tid,
        event_type: watch_events::STOP_NAV,
        param1: 0,
        param2: 0,
        watch_bat_pct: 75,
        rssi_neg: 65,
    }))
    .unwrap();
    assert_eq!(
        session.handle_watch_bytes(valid_stop).unwrap().unwrap().event_type,
        watch_events::STOP_NAV
    );
    assert_eq!(session.get_trip_snapshot().state, TripState::Idle);
}

#[test]
fn map_packer_0x03_vector_and_0x04_micro_bitmap_respect_active_device_profile() {
    let poly = encode_polyline6(&[
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7774, lon: 106.7014 },
        NavGeoPoint { lat: 10.7779, lon: 106.7019 },
    ]);
    let png = encode_indexed_png(
        160,
        180,
        &[[0, 0, 0], [0, 255, 136], [255, 255, 255], [255, 60, 60]],
        &vec![0u8; 160 * 180],
        IndexedColorDepth::Colors4,
    )
    .unwrap();
    assert!(png.len() <= 2_500);

    let fit5 = session_with_profile("profiles/huawei/fit5.json");
    let vec_wire = fit5.pack_vector_frame(200, poly.clone()).unwrap();
    assert!(vec_wire.len() <= 600);
    assert_eq!(decode_uwp_frame(vec_wire).unwrap().msg_type, 0x03);
    assert_eq!(
        fit5.pack_micro_bitmap(1, 1, 160, 180, png.clone()).unwrap_err(),
        NaviError::WatchMapRenderError
    );

    let b9pro = session_with_profile("profiles/xiaomi/band9pro.json");
    let chunks = b9pro.pack_micro_bitmap(1, 7, 160, 180, png.clone()).unwrap();
    assert!(!chunks.is_empty());
    for chunk in &chunks {
        assert_eq!(decode_uwp_frame(chunk.clone()).unwrap().msg_type, 0x04);
    }
    assert_eq!(
        b9pro.pack_vector_frame(200, poly.clone()).unwrap_err(),
        NaviError::WatchMapRenderError
    );
    assert!(b9pro.pack_micro_bitmap(1, 7, 250, 250, png.clone()).is_err());

    let b9 = session_with_profile("profiles/xiaomi/band9.json");
    assert_eq!(
        b9.pack_vector_frame(200, poly.clone()).unwrap_err(),
        NaviError::WatchMapRenderError
    );
    // Band 9 profile is MICRO_BITMAP_PARTIAL with portrait cap [176, 200]:
    // 160x180 fits, whereas 190x200 (which fits Band 9 Pro's [200, 200]) MUST be rejected.
    let b9_chunks = b9.pack_micro_bitmap(1, 1, 160, 180, png.clone()).unwrap();
    assert!(!b9_chunks.is_empty());
    let png_190x200 = encode_indexed_png(
        190,
        200,
        &[[0, 0, 0], [0, 255, 136], [255, 255, 255], [255, 60, 60]],
        &vec![0u8; 190 * 200],
        IndexedColorDepth::Colors4,
    )
    .unwrap();
    assert!(b9pro.pack_micro_bitmap(1, 8, 190, 200, png_190x200.clone()).is_ok());
    assert!(b9.pack_micro_bitmap(1, 8, 190, 200, png_190x200).is_err());

    // TEXT_ONLY profile MUST reject both 0x03 vector and 0x04 bitmap with WatchMapRenderError.
    let text_only_json = fs::read_to_string(repo_root().join("profiles/xiaomi/band9.json"))
        .unwrap()
        .replace("MICRO_BITMAP_PARTIAL", "TEXT_ONLY");
    let text_only = NaviCoreSession::new(SessionConfig {
        api_base_url: String::new(),
        device_token: "tok-text".into(),
        device_profile_json: text_only_json,
    })
    .unwrap();
    assert_eq!(text_only.pack_vector_frame(200, poly).unwrap_err(), NaviError::WatchMapRenderError);
    assert_eq!(
        text_only.pack_micro_bitmap(1, 1, 160, 180, png).unwrap_err(),
        NaviError::WatchMapRenderError
    );
}

fn unique_temp_dir(tag: &str) -> PathBuf {
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let dir = std::env::temp_dir().join(format!("navi2_m08_{tag}_{}_{nanos}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn eco_freeze_on_start_map_error_resync_and_burst_haptic_isolation() {
    // 1. Long-straight route (> 800m) must immediately mark ECO_HUD_MODE on start_trip.
    let session = session_with_profile("profiles/xiaomi/band9pro.json");
    let tmp_dir = unique_temp_dir("eco_resync");
    let pack = tmp_dir.join("pack.json");
    fs::write(&pack, r#"{"pack_id":"vn-test","version":"1.0.0"}"#).unwrap();
    session.mount_offline_pack(pack.to_string_lossy().into_owned()).unwrap();

    let plan = session
        .plan_route(RouteRequest {
            origin: GeoPoint { lat: 10.7769, lon: 106.7009 },
            destination: GeoPoint { lat: 10.7900, lon: 106.7009 },
            via_points: vec![],
            mode: TravelMode::Motorcycle,
            prefer_main_roads: true,
            heading_deg: Some(0),
            allow_offline_fallback: true,
        })
        .unwrap();
    assert!(plan.served_offline);
    let _tid = session.start_trip(0).unwrap();
    assert_ne!(session.get_trip_snapshot().zone_flags & zone_flags::ECO_HUD_MODE, 0);
    let _ = fs::remove_dir_all(&tmp_dir);

    // 2. MAP_RENDER_ERROR degrades to ECO_HUD_MODE; RESYNC_TRIP recovers & enqueues fresh 0x02.
    let s = session_with_profile("profiles/xiaomi/band9pro.json");
    let tid = s.start_free_ride();
    let err_evt = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 1, flags: 0, trip_id: tid, event_type: watch_events::MAP_RENDER_ERROR,
        param1: 0, param2: 0, watch_bat_pct: 90, rssi_neg: 55,
    }))
    .unwrap();
    assert!(s.handle_watch_bytes(err_evt).unwrap().is_some());
    assert_ne!(s.get_trip_snapshot().zone_flags & zone_flags::ECO_HUD_MODE, 0);

    let resync_evt = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 2, flags: 0, trip_id: tid, event_type: watch_events::RESYNC_TRIP,
        param1: 0, param2: 0, watch_bat_pct: 90, rssi_neg: 55,
    }))
    .unwrap();
    assert!(s.handle_watch_bytes(resync_evt).unwrap().is_some());
    assert_eq!(s.get_trip_snapshot().zone_flags & zone_flags::ECO_HUD_MODE, 0);
    let resync_tx = s.poll_next_tx_frame(1_000).expect("RESYNC_TRIP must enqueue 0x02");
    assert_eq!(decode_uwp_frame(resync_tx.wire_bytes).unwrap().msg_type, 0x02);
    s.ack_tx_frame(resync_tx.seq, 1_050);

    // 3. Off-route burst with HapticPreset::Off still emits OFF_ROUTE, and a subsequent < 350ms
    //    debounced tick after enabling HapticPreset::Full MUST NOT burn the 15s haptic cooldown.
    let fix = |ts: u64, lat: f64, lon: f64| SensorSample {
        timestamp_ms: ts, lat, lon, accuracy_m: 5.0, doppler_speed_mps: Some(10.0),
        bearing_deg: Some(0.0), accel_var: Some(0.5), gyro_norm: Some(0.1), pressure_hpa: None,
    };
    session.set_haptic_settings(HapticSettings {
        preset: HapticPreset::Off, master_enabled: true, turns_enabled: true,
        speedcam_enabled: true, overspeed_enabled: true, calls_enabled: true,
        strength_level: 2, cooldown_s: 15,
    });
    session.push_sensor_sample(fix(1_000, 10.7769, 106.7019)); // > 100m off-route starts dwell
    let t0 = session.poll_next_tx_frame(1_000).unwrap();
    session.ack_tx_frame(t0.seq, 1_010);
    session.push_sensor_sample(fix(3_000, 10.7775, 106.7019)); // 1Hz tick
    let t1 = session.poll_next_tx_frame(3_000).unwrap();
    session.ack_tx_frame(t1.seq, 3_010);
    // At t=3_600 (sub-second, dwell >= 2500ms): triggers off-route burst with preset=Off!
    session.push_sensor_sample(fix(3_600, 10.7776, 106.7019));
    let off_tx = session.poll_next_tx_frame(3_600).expect("off-route burst must emit even when haptic=Off");
    let UwpPacket::NavTelemetry(nav_off) = decode_packet(&off_tx.wire_bytes).unwrap() else {
        panic!("expected 0x02");
    };
    assert_ne!(nav_off.flags & 0x02, 0, "OFF_ROUTE flag must be set");
    session.ack_tx_frame(off_tx.seq, 3_610);

    // Enable haptic Full + add SpeedCam ahead. At t=3_700 (< 350ms after 3_600) burst is debounced;
    // at t=3_960 (>= 350ms after 3_600) haptic MUST fire (proving 3_700 did NOT burn cooldown).
    session.set_haptic_settings(HapticSettings {
        preset: HapticPreset::Full, master_enabled: true, turns_enabled: true,
        speedcam_enabled: true, overspeed_enabled: true, calls_enabled: true,
        strength_level: 2, cooldown_s: 15,
    });
    session.add_personal_pin(PersonalPinInput {
        lat: 10.7788, lon: 106.7019, cam_type: 2, speed_limit_kph: Some(50), heading_deg: Some(0),
    });
    session.push_sensor_sample(fix(3_700, 10.7777, 106.7019));
    assert!(session.poll_next_tx_frame(3_700).is_none(), "< 350ms burst must be debounced");
    session.push_sensor_sample(fix(3_960, 10.7778, 106.7019));
    let cam_tx = session.poll_next_tx_frame(3_960).expect("post-debounce SpeedCam burst must emit");
    let UwpPacket::NavTelemetry(nav_cam) = decode_packet(&cam_tx.wire_bytes).unwrap() else {
        panic!("expected 0x02");
    };
    assert_eq!(nav_cam.haptic_code, 5, "SpeedCamAlert haptic must NOT have been burned at 3_700");
}
