//! TDD Contract Tests (Part 3) for `M08 uniffi-sdk-producer`:
//! Offline packs, live HTTP `/v1/route` + `< 200ms` fallback, Arrival Hysteresis,
//! local `P.131b/c` regulations, and Clean-Room BLE V2 + Auto-Yield `30s`.

use std::fs;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::thread;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use ble_v2_cleanroom::{
    compute_step2_hmac, derive_session_keys, BleCipherSession, CipherMode,
    LEAST_PRIVILEGE_DEFAULT_MASK,
};
use navi_core::{
    GeoPoint, NaviCoreSession, NaviError, PersonalPinInput, RouteRequest, SensorSample,
    SessionConfig, TravelMode, TripState,
};
use nav_engine::{encode_polyline6, GeoPoint as NavGeoPoint};
use speedcam_engine::{SpeedCamRecord, StaticRTree};

fn repo_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap().parent().unwrap().to_path_buf()
}

fn band9pro_json() -> String {
    fs::read_to_string(repo_root().join("profiles/xiaomi/band9pro.json")).unwrap()
}

fn unique_temp_dir(tag: &str) -> PathBuf {
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let dir = std::env::temp_dir().join(format!("navi2_m08_{tag}_{nanos}"));
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn spawn_one_shot_http(responses: Vec<(u16, String)>) -> (String, thread::JoinHandle<Vec<String>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let handle = thread::spawn(move || {
        let mut received = Vec::new();
        for (status, body) in responses {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0u8; 8192];
            let n = stream.read(&mut buf).unwrap_or(0);
            received.push(String::from_utf8_lossy(&buf[..n]).into_owned());
            let reason = match status {
                200 => "OK",
                400 => "Bad Request",
                401 => "Unauthorized",
                429 => "Too Many Requests",
                503 => "Service Unavailable",
                _ => "Error",
            };
            let resp = format!(
                "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = stream.write_all(resp.as_bytes());
        }
        received
    });
    (format!("http://{addr}"), handle)
}

fn sample_route_req(allow_offline: bool) -> RouteRequest {
    RouteRequest {
        origin: GeoPoint { lat: 10.7769, lon: 106.7009 },
        destination: GeoPoint { lat: 10.7810, lon: 106.7009 },
        via_points: vec![],
        mode: TravelMode::Motorcycle,
        prefer_main_roads: true,
        heading_deg: Some(0),
        allow_offline_fallback: allow_offline,
    }
}

fn sample_fix(ts: u64, lat: f64, spd: f32, acc: f32, gyro: f32) -> SensorSample {
    SensorSample {
        timestamp_ms: ts,
        lat,
        lon: 106.7009,
        accuracy_m: 5.0,
        doppler_speed_mps: Some(spd),
        bearing_deg: Some(0.0),
        accel_var: Some(acc),
        gyro_norm: Some(gyro),
        pressure_hpa: None,
    }
}

#[test]
fn offline_pack_mount_validation_speedcam_preservation_and_p131bc_regulations() {
    let session = NaviCoreSession::new(SessionConfig {
        api_base_url: String::new(),
        device_token: "tok-offline".into(),
        device_profile_json: band9pro_json(),
    })
    .unwrap();

    assert_eq!(session.mount_offline_pack(String::new()).unwrap_err(), NaviError::OfflinePackCorrupt);
    assert_eq!(
        session.mount_offline_pack("Z:/definitely/missing/pack.bin".into()).unwrap_err(),
        NaviError::OfflinePackCorrupt
    );

    let dir = unique_temp_dir("pack");
    let bad_file = dir.join("corrupt.bin");
    fs::write(&bad_file, b"NOT_A_VALID_PACK").unwrap();
    assert_eq!(
        session.mount_offline_pack(bad_file.to_string_lossy().into_owned()).unwrap_err(),
        NaviError::OfflinePackCorrupt
    );

    // Personal pin added before mount MUST survive mounting a regional speedcam pack.
    session.add_personal_pin(PersonalPinInput {
        lat: 10.7780,
        lon: 106.7009,
        cam_type: 2,
        speed_limit_kph: Some(50),
        heading_deg: Some(0),
    });

    let pack_dir = dir.join("vn_hcm_pack");
    fs::create_dir_all(&pack_dir).unwrap();
    let tree = StaticRTree::build(vec![SpeedCamRecord {
        id: 42,
        lat_e6: 10_779_500,
        lon_e6: 106_700_900,
        cam_type: 1,
        speed_limit_kph: 60,
        heading_deg: 0,
        road_level_z: 0,
        verified: true,
        bidirectional: false,
        is_personal: false,
    }]);
    fs::write(pack_dir.join("speedcams.bin"), tree.to_bytes().unwrap()).unwrap();
    fs::write(
        pack_dir.join("regulations.json"),
        r#"[
            {"code":"P131B_Q1","severity":2,"summary_vi":"Cấm đỗ ngày lẻ P.131b","lat":10.7785,"lon":106.7009,"radius_m":200.0,"kind":"odd_day_p131b"},
            {"code":"P131C_Q1","severity":2,"summary_vi":"Cấm đỗ ngày chẵn P.131c","lat":10.7785,"lon":106.7009,"radius_m":200.0,"kind":"even_day_p131c"}
        ]"#,
    )
    .unwrap();
    session.mount_offline_pack(pack_dir.to_string_lossy().into_owned()).unwrap();

    // 2026-12-19 10:00 UTC+7 (day 19 = odd) -> epoch_sec = 1797649200.
    let poly = encode_polyline6(&[
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ]);
    let odd_notices = session.check_route_regulations(poly.clone(), 1_797_649_200);
    assert!(odd_notices.iter().any(|n| n.code == "P131B_Q1" && n.active_now));
    assert!(odd_notices.iter().any(|n| n.code == "P131C_Q1" && !n.active_now));
    let even_notices = session.check_route_regulations(poly, 1_797_649_200 + 86_400);
    assert!(even_notices.iter().any(|n| n.code == "P131B_Q1" && !n.active_now));
    assert!(even_notices.iter().any(|n| n.code == "P131C_Q1" && n.active_now));

    session.start_free_ride();
    session.push_sensor_sample(sample_fix(1_000, 10.7769, 10.0, 0.5, 0.1));
    assert_eq!(session.get_trip_snapshot().cam_type, 2);
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn plan_route_live_http_anti_442_offline_fallback_and_arrival_hysteresis() {
    let poly = encode_polyline6(&[
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ]);
    let poly_json = serde_json::to_string(&poly).unwrap();
    let ok_body = format!(
        r#"{{"routes":[{{"distance_m":455,"duration_s":65,"polyline6":{poly_json},"steps":[{{"maneuver_id":1,"roundabout_exit":0,"distance_m":455,"street_name":"Lê Lợi","location":{{"lat":10.7810,"lon":106.7009}}}}],"has_last_mile_walk":false,"last_mile_walk_m":0}}]}}"#
    );

    let (url, h) = spawn_one_shot_http(vec![(200, ok_body)]);
    let session = NaviCoreSession::new(SessionConfig {
        api_base_url: url,
        device_token: "tok-live-42".into(),
        device_profile_json: band9pro_json(),
    })
    .unwrap();
    let plan = session.plan_route(sample_route_req(false)).unwrap();
    assert!(!plan.served_offline);
    assert_eq!(plan.candidates.len(), 1);
    assert!(h.join().unwrap()[0].contains("X-Device-Token: tok-live-42"));

    assert_eq!(session.start_trip(99).unwrap_err(), NaviError::RouteNoPath);
    assert_eq!(session.start_trip(0).unwrap(), 1);

    // Depart -> fast pass-by blocked -> dwell <25m & <5km/h >=3s -> Arrived!
    session.push_sensor_sample(sample_fix(1_000, 10.7785, 8.0, 0.5, 0.1));
    session.push_sensor_sample(sample_fix(5_000, 10.78095, 5.0, 0.5, 0.1));
    assert_eq!(session.get_trip_snapshot().state, TripState::Navigating);
    session.push_sensor_sample(sample_fix(6_000, 10.78098, 0.2, 0.01, 0.01));
    assert_eq!(session.get_trip_snapshot().state, TripState::Navigating);
    session.push_sensor_sample(sample_fix(9_100, 10.78099, 0.1, 0.01, 0.01));
    assert_eq!(session.get_trip_snapshot().state, TripState::Arrived);

    // HTTP 401 -> AuthSessionExpired (never falls back offline).
    let (url401, h401) =
        spawn_one_shot_http(vec![(401, r#"{"error_code":"AUTH_SESSION_EXPIRED"}"#.into())]);
    let s401 = NaviCoreSession::new(SessionConfig {
        api_base_url: url401,
        device_token: String::new(),
        device_profile_json: band9pro_json(),
    })
    .unwrap();
    assert_eq!(s401.plan_route(sample_route_req(true)).unwrap_err(), NaviError::AuthSessionExpired);
    let _ = h401.join();

    // HTTP 503: strict error when allow_offline=false; < 200ms offline fallback when mounted & true.
    let (url503, h503) = spawn_one_shot_http(vec![
        (503, r#"{"error_code":"NET_SERVER_ERROR"}"#.into()),
        (503, r#"{"error_code":"NET_SERVER_ERROR"}"#.into()),
    ]);
    let s503 = NaviCoreSession::new(SessionConfig {
        api_base_url: url503,
        device_token: "tok".into(),
        device_profile_json: band9pro_json(),
    })
    .unwrap();
    let dir = unique_temp_dir("offline_fb");
    let manifest = dir.join("pack.json");
    fs::write(&manifest, r#"{"pack_id":"vn-sg-2026w51","version":"1.0.0"}"#).unwrap();
    s503.mount_offline_pack(manifest.to_string_lossy().into_owned()).unwrap();

    assert_eq!(s503.plan_route(sample_route_req(false)).unwrap_err(), NaviError::NetServerError);
    let t0 = Instant::now();
    let fb = s503.plan_route(sample_route_req(true)).unwrap();
    assert!(t0.elapsed().as_millis() < 200);
    assert!(fb.served_offline && fb.candidates[0].used_offline_engine);
    let _ = h503.join();
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn ble_v2_handshake_masked_key_least_privilege_crypto_and_auto_yield_30s() {
    let session = NaviCoreSession::new(SessionConfig {
        api_base_url: String::new(),
        device_token: "tok-ble".into(),
        device_profile_json: band9pro_json(),
    })
    .unwrap();

    assert_eq!(session.ble_v2_encrypt_frame(b"hi".to_vec()).unwrap_err(), NaviError::BleAuthKeyRejected);
    assert_eq!(
        session.ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "iPhone".into()).unwrap_err(),
        NaviError::BleAuthKeyRejected
    );

    let (p_nonce, w_nonce, real_key) = ([0x11u8; 16], [0x22u8; 16], [0xA5u8; 16]);
    let derived = derive_session_keys(&real_key, &p_nonce, &w_nonce).unwrap();
    let w_hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);

    assert_eq!(session.ble_v2_start_auth(vec![0u8; 16]).unwrap_err(), NaviError::InvalidBleInput);
    assert_eq!(session.ble_v2_start_auth(p_nonce.to_vec()).unwrap().len(), 18);

    assert_eq!(
        session
            .ble_v2_verify_step2_candidates(
                p_nonce.to_vec(),
                w_nonce.to_vec(),
                w_hmac.to_vec(),
                vec![b"****************".to_vec()],
            )
            .unwrap_err(),
        NaviError::BleAuthKeyMasked
    );

    let v = session
        .ble_v2_verify_step2_candidates(
            p_nonce.to_vec(),
            w_nonce.to_vec(),
            w_hmac.to_vec(),
            vec![vec![0x33u8; 16], real_key.to_vec()],
        )
        .unwrap();
    assert!(v.matched && v.matched_candidate_idx == Some(1));
    assert!(format!("{v:?}").contains("[REDACTED]"));

    let all_ones = u32::from_le_bytes([0xFF, 0xFF, 0xFF, 0xFF]);
    assert_eq!(
        session.ble_v2_build_step3(all_ones, "NaviPhone".into()).unwrap_err(),
        NaviError::InvalidBleInput
    );
    let step3 = session
        .ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone".into())
        .unwrap();
    let mut watch_peer = BleCipherSession::new(derived.swapped(), CipherMode::Aes128Ccm);
    assert_eq!(&watch_peer.decrypt_frame(&step3).unwrap()[..2], &[0x01, 0x03]);

    let ct = session.ble_v2_encrypt_frame(b"UWP-0x02".to_vec()).unwrap();
    assert_eq!(watch_peer.decrypt_frame(&ct).unwrap(), b"UWP-0x02");
    let w_ct = watch_peer.encrypt_frame(b"UWP-0x05").unwrap();
    assert_eq!(session.ble_v2_decrypt_frame(w_ct).unwrap(), b"UWP-0x05");

    assert!(!session.ble_v2_should_yield_idle(0));
    session.start_free_ride();
    assert!(!session.ble_v2_should_yield_idle(100_000));
    session.stop_trip();
    assert!(!session.ble_v2_should_yield_idle(10_000));
    assert!(!session.ble_v2_should_yield_idle(39_999));
    assert!(session.ble_v2_should_yield_idle(40_000));
    session.start_free_ride();
    assert!(!session.ble_v2_should_yield_idle(90_000));
}
