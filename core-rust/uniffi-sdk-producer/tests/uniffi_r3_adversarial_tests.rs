//! Adversarial R3 tests for `M08 uniffi-sdk-producer`:
//! HTTP/1.1 keep-alive/chunked/3-tier Anti-442, concurrent `plan_route` fencing,
//! `Arrived` rollback, speed-limit reset, burst debouncer & TX purge across trips,
//! route snapping / U-turn loop tracking, BLE Auto-Yield edge cases, and boundary inputs.

use std::fs;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::{Arc, Barrier};
use std::thread;
use std::time::{Duration, Instant};

use ble_v2_cleanroom::{compute_step2_hmac, derive_session_keys, LEAST_PRIVILEGE_DEFAULT_MASK};
use navi_core::{
    GeoPoint, HapticPreset, HapticSettings, NaviCoreSession, NaviError, PersonalPinInput,
    RouteRequest, SensorSample, SessionConfig, TravelMode, TripState,
};
use nav_engine::{encode_polyline6, GeoPoint as NavGeoPoint};
use uwp_codec_scheduler::{
    decode_packet, encode_packet, nav_flags, watch_events, zone_flags, UwpPacket, WatchEventPacket,
};

fn band9pro_json() -> String {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap().parent().unwrap();
    fs::read_to_string(root.join("profiles/xiaomi/band9pro.json")).unwrap()
}

fn new_session(api_base_url: &str, token: &str) -> NaviCoreSession {
    NaviCoreSession::new(SessionConfig {
        api_base_url: api_base_url.into(),
        device_token: token.into(),
        device_profile_json: band9pro_json(),
    })
    .unwrap()
}

fn haptic_with_preset(preset: HapticPreset) -> HapticSettings {
    HapticSettings {
        preset, master_enabled: true, turns_enabled: true, speedcam_enabled: true,
        overspeed_enabled: true, calls_enabled: true, strength_level: 2, cooldown_s: 15,
    }
}

fn req_hcm(allow_offline: bool) -> RouteRequest {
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

fn route_body(street: &str, pts: &[NavGeoPoint], dist_m: u32) -> String {
    let poly_json = serde_json::to_string(&encode_polyline6(pts)).unwrap();
    let street_json = serde_json::to_string(street).unwrap();
    let end = *pts.last().unwrap();
    format!(
        r#"{{"routes":[{{"distance_m":{dist_m},"duration_s":60,"polyline6":{poly_json},"steps":[{{"maneuver_id":1,"roundabout_exit":0,"distance_m":{dist_m},"street_name":{street_json},"location":{{"lat":{},"lon":{}}}}}],"has_last_mile_walk":false,"last_mile_walk_m":0}}]}}"#,
        end.lat, end.lon
    )
}

fn read_http_req(stream: &mut std::net::TcpStream) -> String {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
    let mut buf = [0u8; 8192];
    let n = stream.read(&mut buf).unwrap_or(0);
    String::from_utf8_lossy(&buf[..n]).into_owned()
}

fn session_with_planned_route(street: &str, pts: &[NavGeoPoint], dist_m: u32) -> NaviCoreSession {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let body = route_body(street, pts, dist_m);
    let srv = thread::spawn(move || {
        let (mut s, _) = listener.accept().unwrap();
        let _ = read_http_req(&mut s);
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len());
        let _ = s.write_all(resp.as_bytes());
    });
    let sess = new_session(&format!("http://{addr}"), "tok-planned");
    sess.plan_route(req_hcm(false)).unwrap();
    srv.join().unwrap();
    sess
}

fn fix(ts: u64, lat: f64, lon: f64, spd: f32) -> SensorSample {
    SensorSample {
        timestamp_ms: ts, lat, lon, accuracy_m: 5.0, doppler_speed_mps: Some(spd),
        bearing_deg: Some(0.0),
        accel_var: Some(if spd < 1.0 { 0.01 } else { 0.5 }),
        gyro_norm: Some(if spd < 1.0 { 0.01 } else { 0.1 }),
        pressure_hpa: None,
    }
}

#[test]
fn http_keep_alive_content_length_chunked_3tier_anti_442_and_url_guards() {
    let pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7804, lon: 106.7009 }, // ~66m short of 10.7810 -> WalkLastMile
    ];
    let body = route_body("Nguyễn Huệ", &pts, 390);

    // 1. Keep-alive Content-Length response (socket stays open 2.5s): MUST return fast (< 500ms).
    let l1 = TcpListener::bind("127.0.0.1:0").unwrap();
    let a1 = l1.local_addr().unwrap();
    let b1 = body.clone();
    let srv1 = thread::spawn(move || {
        let (mut s, _) = l1.accept().unwrap();
        let req = read_http_req(&mut s);
        let resp = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: keep-alive\r\n\r\n{b1}",
            b1.len()
        );
        s.write_all(resp.as_bytes()).unwrap();
        s.flush().unwrap();
        thread::sleep(Duration::from_millis(2_500));
        req
    });
    let sess = new_session(&format!("http://{a1}"), "tok\r\nX-Evil: injected");
    let t0 = Instant::now();
    assert_eq!(sess.plan_route(req_hcm(false)).unwrap().candidates.len(), 1);
    assert!(t0.elapsed() < Duration::from_millis(500), "keep-alive must not wait for EOF");
    assert!(!srv1.join().unwrap().contains("\r\nX-Evil:"), "CRLF header injection must be stripped");

    // 2. Chunked Transfer-Encoding over keep-alive + 3-Tier Anti-442 (400 -> 400 -> 200).
    let l2 = TcpListener::bind("127.0.0.1:0").unwrap();
    let a2 = l2.local_addr().unwrap();
    let b2 = body.clone();
    let srv2 = thread::spawn(move || {
        let mut reqs = Vec::new();
        for tier in 1..=3 {
            let (mut s, _) = l2.accept().unwrap();
            reqs.push(read_http_req(&mut s));
            if tier < 3 {
                let err = r#"{"error_code":"ROUTE_NO_PATH","upstream_code":442,"retryable":false,"fallback_offline":false}"#;
                let resp = format!("HTTP/1.1 400 Bad Request\r\nContent-Length: {}\r\n\r\n{err}", err.len());
                s.write_all(resp.as_bytes()).unwrap();
            } else {
                let mid = b2.len() / 2;
                let chunked = format!(
                    "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n{:x}\r\n{}\r\n{:x}\r\n{}\r\n0\r\n\r\n",
                    mid, &b2[..mid], b2.len() - mid, &b2[mid..]
                );
                s.write_all(chunked.as_bytes()).unwrap();
                s.flush().unwrap();
                thread::sleep(Duration::from_millis(400));
            }
        }
        reqs
    });
    let plan2 = new_session(&format!("http://{a2}"), "tok-442").plan_route(req_hcm(false)).unwrap();
    let reqs = srv2.join().unwrap();
    assert_eq!(reqs.len(), 3);
    assert!(reqs[0].contains(r#""anti_442_tier":1"#) && reqs[0].contains(r#""search_radius_m":35"#));
    assert!(reqs[1].contains(r#""anti_442_tier":2"#) && reqs[1].contains(r#""search_radius_m":150"#));
    assert!(reqs[2].contains(r#""anti_442_tier":3"#) && reqs[2].contains(r#""search_radius_m":400"#));
    assert!(plan2.candidates[0].has_last_mile_walk && plan2.candidates[0].last_mile_walk_m >= 50);

    // 3. HTTP 429 + URL/scheme guards (malformed URLs and Wave 1 no-TLS https:// -> NetTlsOrHttpError).
    let l429 = TcpListener::bind("127.0.0.1:0").unwrap();
    let a429 = l429.local_addr().unwrap();
    let h429 = thread::spawn(move || {
        let (mut s, _) = l429.accept().unwrap();
        let _ = read_http_req(&mut s);
        let _ = s.write_all(b"HTTP/1.1 429 Too Many Requests\r\nContent-Length: 2\r\n\r\n{}");
    });
    assert_eq!(
        new_session(&format!("http://{a429}"), "tok").plan_route(req_hcm(false)).unwrap_err(),
        NaviError::NetRateLimited
    );
    let _ = h429.join();
    for bad_url in ["http://127.0.0.1:0", "http://user@127.0.0.1:8080", "https://api.navi.vn"] {
        assert_eq!(
            new_session(bad_url, "tok").plan_route(req_hcm(false)).unwrap_err(),
            NaviError::NetTlsOrHttpError
        );
    }
}

#[test]
fn concurrent_plan_route_generation_fencing_and_arrived_error_rollback() {
    let pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ];
    let body_a = route_body("Tuyến Cũ A", &pts, 455);
    let body_b = route_body("Tuyến Mới B", &pts, 455);

    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let b_seen_a = Arc::new(Barrier::new(2));
    let b_release_a = Arc::new(Barrier::new(2));
    let (s_seen, s_rel) = (Arc::clone(&b_seen_a), Arc::clone(&b_release_a));

    let srv = thread::spawn(move || {
        let (mut s1, _) = listener.accept().unwrap();
        let _ = read_http_req(&mut s1);
        s_seen.wait();
        let t1 = thread::spawn(move || {
            s_rel.wait();
            let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body_a}", body_a.len());
            let _ = s1.write_all(resp.as_bytes());
        });
        let (mut s2, _) = listener.accept().unwrap();
        let _ = read_http_req(&mut s2);
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body_b}", body_b.len());
        let _ = s2.write_all(resp.as_bytes());
        t1.join().unwrap();
    });

    let sess = Arc::new(new_session(&format!("http://{addr}"), "tok-conc"));
    let s_a = Arc::clone(&sess);
    let th_a = thread::spawn(move || s_a.plan_route(req_hcm(false)).unwrap());
    b_seen_a.wait();
    assert_eq!(sess.plan_route(req_hcm(false)).unwrap().candidates[0].steps[0].street_name, "Tuyến Mới B");
    b_release_a.wait();
    let _ = th_a.join().unwrap();
    srv.join().unwrap();

    // start_trip(0) MUST use newer Tuyến Mới B, never stale Tuyến Cũ A!
    let _tid = sess.start_trip(0).unwrap();
    assert_eq!(sess.get_trip_snapshot().street_name, "Tuyến Mới B");

    // Reach Arrived, then trigger failed plan_route -> MUST cleanly enter Idle & arm BLE Auto-Yield.
    sess.push_sensor_sample(fix(1_000, 10.7785, 106.7009, 8.0));
    sess.push_sensor_sample(fix(5_000, 10.78098, 106.7009, 0.2));
    sess.push_sensor_sample(fix(8_500, 10.78099, 106.7009, 0.1));
    assert_eq!(sess.get_trip_snapshot().state, TripState::Arrived);

    let mut bad_req = req_hcm(false);
    bad_req.origin.lat = f64::NAN;
    assert_eq!(sess.plan_route(bad_req).unwrap_err(), NaviError::RouteNoPath);
    let snap = sess.get_trip_snapshot();
    assert_eq!(snap.state, TripState::Idle);
    assert!(snap.street_name.is_empty(), "Arrived->Idle rollback must clear stale telemetry");
    assert!(!sess.ble_v2_should_yield_idle(20_000));
    assert!(sess.ble_v2_should_yield_idle(50_000), "Arrived->Idle rollback must arm BLE Auto-Yield");
}

#[test]
fn speed_limit_resets_after_cam_trip_switch_purges_tx_and_route_snapping_works() {
    let sess = new_session("", "tok-snap");
    sess.set_haptic_settings(haptic_with_preset(HapticPreset::Full));
    sess.add_personal_pin(PersonalPinInput {
        lat: 10.7780, lon: 106.7009, cam_type: 1, speed_limit_kph: Some(50), heading_deg: Some(0),
    });

    // 1. Speed limit clears once rider passes camera + direct trip switch purges stale P1.
    let tid1 = sess.start_free_ride();
    sess.push_sensor_sample(fix(1_000, 10.7769, 106.7009, 10.0));
    assert_eq!(sess.get_trip_snapshot().speed_limit_kph, 50);
    assert!(sess.get_trip_snapshot().speed_limit_verified);

    let tid2 = sess.start_free_ride();
    assert_ne!(tid1, tid2);
    assert!(sess.poll_next_tx_frame(1_500).is_none(), "stale P1 from previous trip must be purged");

    sess.push_sensor_sample(fix(2_000, 10.7850, 106.7009, 18.06));
    let past = sess.get_trip_snapshot();
    assert_eq!((past.cam_type, past.speed_limit_kph, past.speed_limit_verified), (0, 0, false));
    let tx = sess.poll_next_tx_frame(2_000).unwrap();
    let UwpPacket::NavTelemetry(nav) = decode_packet(&tx.wire_bytes).unwrap() else { panic!() };
    assert_eq!(nav.trip_id, tid2);
    assert_eq!(nav.flags & nav_flags::SPEED_EXCEEDED, 0, "no false overspeed after camera");

    // 2. Consecutive trip resets burst_debouncer in sync with last_burst_ms (no cooldown burn + drop).
    let s_b2 = session_with_planned_route("Lê Duẩn", &[
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7900, lon: 106.7009 },
    ], 1_450);
    s_b2.set_haptic_settings(haptic_with_preset(HapticPreset::Off));
    s_b2.start_trip(0).unwrap();
    for (ts, lat) in [(1_000, 10.7769), (3_000, 10.7775), (3_600, 10.7776)] {
        s_b2.push_sensor_sample(fix(ts, lat, 106.7019, 10.0));
        s_b2.ack_tx_frame(s_b2.poll_next_tx_frame(ts).unwrap().seq, ts + 10);
    }
    s_b2.stop_trip();
    s_b2.set_haptic_settings(haptic_with_preset(HapticPreset::Full));
    s_b2.add_personal_pin(PersonalPinInput {
        lat: 10.7790, lon: 106.7019, cam_type: 2, speed_limit_kph: Some(50), heading_deg: Some(0),
    });
    s_b2.start_free_ride();
    s_b2.push_sensor_sample(fix(3_700, 10.7777, 106.7019, 10.0));
    let cam_tx = s_b2.poll_next_tx_frame(3_700).expect("new trip must reset burst_debouncer");
    let UwpPacket::NavTelemetry(cam_nav) = decode_packet(&cam_tx.wire_bytes).unwrap() else { panic!() };
    assert_eq!(cam_nav.haptic_code, 5);

    // 3. Out-and-back U-turn loop snaps onto outbound leg, never jumps to return leg!
    let s_snap = session_with_planned_route("Hai Bà Trưng", &[
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7814, lon: 106.7009 },
        NavGeoPoint { lat: 10.7769, lon: 106.70095 },
    ], 1_000);
    s_snap.start_trip(0).unwrap();
    s_snap.push_sensor_sample(fix(1_000, 10.7775, 106.70094, 8.0));
    let sn = s_snap.get_trip_snapshot();
    assert!(sn.total_rem_hm >= 8, "out-and-back loop must stay on outbound leg, got {} hm", sn.total_rem_hm);
    assert!((sn.snapped_lon - 106.7009).abs() < 1e-5, "snapped_lon must snap onto route, got {}", sn.snapped_lon);
}

#[test]
fn ble_auto_yield_edge_cases_map_err_fencing_and_boundary_inputs() {
    let sess = new_session("", "tok-ble-r3");
    let (p_nonce, w_nonce, real_key) = ([0x12u8; 16], [0x34u8; 16], [0xA5u8; 16]);
    let derived = derive_session_keys(&real_key, &p_nonce, &w_nonce).unwrap();
    let w_hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);

    // 1. Empty candidates -> InvalidBleInput; 100 candidates -> fast match; Idle auth -> Auto-Yield 30s.
    sess.ble_v2_start_auth(p_nonce.to_vec()).unwrap();
    assert_eq!(
        sess.ble_v2_verify_step2_candidates(p_nonce.to_vec(), w_nonce.to_vec(), w_hmac.to_vec(), vec![]).unwrap_err(),
        NaviError::InvalidBleInput
    );
    let mut keys: Vec<Vec<u8>> = (1u8..=99).map(|i| vec![i; 16]).collect();
    keys.push(real_key.to_vec());
    let t_hmac = Instant::now();
    let ver = sess
        .ble_v2_verify_step2_candidates(p_nonce.to_vec(), w_nonce.to_vec(), w_hmac.to_vec(), keys)
        .unwrap();
    assert!(ver.matched && ver.matched_candidate_idx == Some(99) && t_hmac.elapsed() < Duration::from_millis(50));
    sess.ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone".into()).unwrap();

    assert!(!sess.ble_v2_should_yield_idle(1_000));
    assert!(!sess.ble_v2_should_yield_idle(30_999));
    assert!(sess.ble_v2_should_yield_idle(31_000), "Idle BLE auth session must Auto-Yield at 30s");

    // 2. Tunnel pause before stop_trip + MAP_RENDER_ERROR trip_id=0 fencing + idempotent stop_trip.
    let tid = sess.start_free_ride();
    sess.push_sensor_sample(fix(10_000, 10.7769, 106.7009, 8.0));
    let bad_err = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 1, flags: 0, trip_id: 0, event_type: watch_events::MAP_RENDER_ERROR,
        param1: 0, param2: 0, watch_bat_pct: 90, rssi_neg: 60,
    }))
    .unwrap();
    assert_eq!(sess.handle_watch_bytes(bad_err).unwrap(), None);
    assert_eq!(sess.get_trip_snapshot().zone_flags & zone_flags::ECO_HUD_MODE, 0);
    assert_eq!(sess.get_trip_snapshot().trip_id, tid);

    sess.stop_trip();
    assert!(!sess.ble_v2_should_yield_idle(50_001), "must not prematurely yield 1ms after stop_trip");
    sess.stop_trip();
    assert!(!sess.ble_v2_should_yield_idle(80_000));
    assert!(sess.ble_v2_should_yield_idle(80_001), "second stop_trip must not reset 30s Auto-Yield");

    // 3. NaN/Inf/u64::MAX/oversized boundary inputs never panic or corrupt state.
    sess.add_personal_pin(PersonalPinInput {
        lat: f64::NAN, lon: 106.7, cam_type: 1, speed_limit_kph: None, heading_deg: None,
    });
    sess.push_sensor_sample(SensorSample {
        timestamp_ms: u64::MAX, lat: f64::INFINITY, lon: 106.7, accuracy_m: -1.0,
        doppler_speed_mps: Some(f32::NAN), bearing_deg: Some(f32::INFINITY),
        accel_var: None, gyro_norm: None, pressure_hpa: None,
    });
    assert!(sess.check_route_regulations("not-valid-poly\x00".into(), i64::MAX).is_empty());
    assert_eq!(
        sess.pack_micro_bitmap(1, 1, 160, 180, vec![0u8; 3000]).unwrap_err(),
        NaviError::WatchMapRenderError
    );
}
