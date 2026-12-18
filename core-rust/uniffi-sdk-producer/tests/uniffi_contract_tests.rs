//! TDD Contract Tests (Part 1) for `M08 uniffi-sdk-producer`:
//! 4 top-level fns, 17 `NaviError`, `Send+Sync`, profiles, UWP fixtures & watch handshake.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread;

use navi_core::{
    decode_uwp_frame, encode_uwp_frame, normalize_vn_query, parse_share_link, NaviCoreSession,
    NaviError, SensorSample, SessionConfig, TripState, UwpFrame,
};
use uwp_codec_scheduler::{
    encode_packet, encode_semver_u32, watch_events, DeviceCapabilitiesPacket, UwpPacket,
};

fn repo_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .to_path_buf()
}

fn load_profile_json(rel: &str) -> String {
    fs::read_to_string(repo_root().join(rel)).expect("profile json must exist")
}

fn session_with_profile(rel: &str) -> NaviCoreSession {
    NaviCoreSession::new(SessionConfig {
        api_base_url: String::new(),
        device_token: "tok-test-01".into(),
        device_profile_json: load_profile_json(rel),
    })
    .expect("valid anchor profile must construct session")
}

#[test]
fn top_level_uwp_fixtures_share_link_and_vn_query_contract() {
    let fixtures_root = repo_root().join("contracts/uwp-nav-v1/fixtures");
    let mut valid_count = 0usize;
    for entry in fs::read_dir(fixtures_root.join("valid")).unwrap() {
        let raw = fs::read(entry.unwrap().path()).unwrap();
        let frame = decode_uwp_frame(raw.clone()).expect("valid fixture must decode");
        let reencoded = encode_uwp_frame(frame).expect("decoded fixture must re-encode");
        assert_eq!(reencoded, raw);
        valid_count += 1;
    }
    assert_eq!(valid_count, 7);

    let mut invalid_count = 0usize;
    for entry in fs::read_dir(fixtures_root.join("invalid")).unwrap() {
        let raw = fs::read(entry.unwrap().path()).unwrap();
        assert_eq!(decode_uwp_frame(raw).unwrap_err(), NaviError::InvalidUwpFrame);
        invalid_count += 1;
    }
    assert_eq!(invalid_count, 9);

    assert_eq!(
        encode_uwp_frame(UwpFrame {
            msg_type: 0x07,
            seq: 1,
            flags: 0,
            payload: vec![1, 2, 3],
        })
        .unwrap_err(),
        NaviError::InvalidUwpFrame
    );

    let pts = parse_share_link(
        "https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689".into(),
    )
    .unwrap();
    assert_eq!(pts.len(), 2);
    assert!((pts[0].lat - 10.7769).abs() < 1e-6);
    assert_eq!(
        parse_share_link("https://example.com/nope".into()).unwrap_err(),
        NaviError::RouteNoPath
    );
    assert_eq!(
        normalize_vn_query("  189 / 11 Hoàng Cầm, Thủ Đức — Đắk Lắk ".into()),
        "189/11 hoang cam, thu duc - dak lak"
    );
}

#[test]
fn all_17_navi_error_variants_and_send_sync_multithread_safety() {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<NaviCoreSession>();

    let all_errors = [
        NaviError::RouteNoPath,
        NaviError::NetServerError,
        NaviError::NetRateLimited,
        NaviError::NetTimeout,
        NaviError::NetTlsOrHttpError,
        NaviError::BleAuthKeyRejected,
        NaviError::BleAuthKeyMasked,
        NaviError::BleSessionHeldByCompanion,
        NaviError::BleQueueFull,
        NaviError::BleInstallPrepareTimeout,
        NaviError::WatchAppOutdated,
        NaviError::WatchMapRenderError,
        NaviError::InvalidUwpFrame,
        NaviError::InvalidDeviceProfile,
        NaviError::InvalidBleInput,
        NaviError::OfflinePackCorrupt,
        NaviError::AuthSessionExpired,
    ];
    assert_eq!(all_errors.len(), 17);
    for err in all_errors {
        assert!(!err.to_string().is_empty());
    }

    let session = Arc::new(session_with_profile("profiles/xiaomi/band9pro.json"));
    assert!(session.start_free_ride() >= 1);

    let mut handles = Vec::new();
    for t in 0..4u64 {
        let s = Arc::clone(&session);
        handles.push(thread::spawn(move || {
            for step in 0..25u64 {
                s.set_device_token(format!("tok-{t}-{step}"));
                s.push_sensor_sample(SensorSample {
                    timestamp_ms: 1_000 + t * 50_000 + step * 1_000,
                    lat: 10.7769 + (step as f64) * 1e-4,
                    lon: 106.7009,
                    accuracy_m: 6.0,
                    doppler_speed_mps: Some(8.0),
                    bearing_deg: Some(90.0),
                    accel_var: Some(0.5),
                    gyro_norm: Some(0.1),
                    pressure_hpa: Some(1013.2),
                });
                assert_eq!(s.get_trip_snapshot().state, TripState::Navigating);
                let _ = s.poll_next_tx_frame(1_000 + step * 1_000);
                let _ = s.ble_v2_should_yield_idle(5_000 + step * 1_000);
            }
        }));
    }
    for h in handles {
        h.join().expect("worker thread must not panic");
    }
}

#[test]
fn session_profile_validation_and_watch_capabilities_handshake() {
    let bad_cfg = SessionConfig {
        api_base_url: String::new(),
        device_token: String::new(),
        device_profile_json: r#"{"model_id":"broken"}"#.into(),
    };
    assert_eq!(
        NaviCoreSession::new(bad_cfg).err(),
        Some(NaviError::InvalidDeviceProfile)
    );

    let session = session_with_profile("profiles/xiaomi/band9.json");
    assert_eq!(
        session.load_device_profile("not-json".into()).unwrap_err(),
        NaviError::InvalidDeviceProfile
    );
    session
        .load_device_profile(load_profile_json("profiles/huawei/fit5.json"))
        .unwrap();

    // Outdated watch_app_ver (0.9.0 < 1.0.0) MUST return WatchAppOutdated.
    let outdated_01 = encode_packet(&UwpPacket::DeviceCapabilities(DeviceCapabilitiesPacket {
        seq: 1,
        flags: 0,
        vendor_id: 3,
        form_factor: 1,
        screen_w: 408,
        screen_h: 480,
        corner_radius_px: 36,
        max_app_ram_kb: 128,
        max_msg_bytes: 1024,
        cap_flags: 0x00F5,
        color_depth_bits: 16,
        max_vector_pts: 45,
        watch_app_ver: encode_semver_u32(0, 9, 0),
    }))
    .unwrap();
    assert_eq!(
        session.handle_watch_bytes(outdated_01).unwrap_err(),
        NaviError::WatchAppOutdated
    );

    // Valid watch_app_ver (1.0.0) passes and returns Ok(None).
    let ok_01 = encode_packet(&UwpPacket::DeviceCapabilities(DeviceCapabilitiesPacket {
        seq: 2,
        flags: 0,
        vendor_id: 3,
        form_factor: 1,
        screen_w: 408,
        screen_h: 480,
        corner_radius_px: 36,
        max_app_ram_kb: 128,
        max_msg_bytes: 1024,
        cap_flags: 0x00F5,
        color_depth_bits: 16,
        max_vector_pts: 45,
        watch_app_ver: encode_semver_u32(1, 0, 0),
    }))
    .unwrap();
    assert_eq!(session.handle_watch_bytes(ok_01).unwrap(), None);

    // Real 0x05 fixture decodes to WatchAction(event_type=19).
    let err_fixture = fs::read(
        repo_root().join("contracts/uwp-nav-v1/fixtures/valid/0x05_watch_event_map_render_err.bin"),
    )
    .unwrap();
    let act = session
        .handle_watch_bytes(err_fixture)
        .unwrap()
        .expect("0x05 must yield WatchAction");
    assert_eq!(act.event_type, watch_events::MAP_RENDER_ERROR);
    assert_eq!(
        session.handle_watch_bytes(vec![0xFF, 0x00]).unwrap_err(),
        NaviError::InvalidUwpFrame
    );
}
