//! TDD Regression Tests (Part 2) for R3 Review Findings: M-2, M-3, M-5.

use std::fs;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use navi_core::{
    GeoPoint, HapticPreset, HapticSettings, NaviCoreSession, NaviError, PersonalPinInput,
    RouteRequest, SensorSample, SessionConfig, TravelMode,
};
use nav_engine::{encode_polyline6, GeoPoint as NavGeoPoint};
use uwp_codec_scheduler::{decode_packet, UwpPacket};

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

fn req_with_mode(mode: TravelMode) -> RouteRequest {
    RouteRequest {
        origin: GeoPoint { lat: 10.7769, lon: 106.7009 },
        destination: GeoPoint { lat: 10.7810, lon: 106.7009 },
        via_points: vec![],
        mode,
        prefer_main_roads: true,
        heading_deg: Some(0),
        allow_offline_fallback: false,
    }
}

fn read_req(stream: &mut std::net::TcpStream) {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
    let mut buf = [0u8; 4096];
    let _ = stream.read(&mut buf);
}

fn single_step_body(street: &str, pts: &[NavGeoPoint], dist_m: u32) -> String {
    let poly = serde_json::to_string(&encode_polyline6(pts)).unwrap();
    let st = serde_json::to_string(street).unwrap();
    let end = *pts.last().unwrap();
    format!(
        r#"{{"routes":[{{"distance_m":{dist_m},"duration_s":60,"polyline6":{poly},"steps":[{{"maneuver_id":1,"roundabout_exit":0,"distance_m":{dist_m},"street_name":{st},"location":{{"lat":{},"lon":{}}}}}],"has_last_mile_walk":false,"last_mile_walk_m":0}}]}}"#,
        end.lat, end.lon
    )
}

fn plan_with_body(body: String, mode: TravelMode) -> NaviCoreSession {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = l.local_addr().unwrap();
    let srv = thread::spawn(move || {
        let (mut s, _) = l.accept().unwrap();
        read_req(&mut s);
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len());
        let _ = s.write_all(resp.as_bytes());
    });
    let sess = new_session(&format!("http://{addr}"), "tok-nav");
    sess.plan_route(req_with_mode(mode)).unwrap();
    srv.join().unwrap();
    sess
}

fn fix(ts: u64, lat: f64, lon: f64, spd: f32) -> SensorSample {
    SensorSample {
        timestamp_ms: ts,
        lat,
        lon,
        accuracy_m: 5.0,
        doppler_speed_mps: Some(spd),
        bearing_deg: Some(0.0),
        accel_var: Some(if spd < 1.0 { 0.01 } else { 0.5 }),
        gyro_norm: Some(if spd < 1.0 { 0.01 } else { 0.1 }),
        pressure_hpa: None,
    }
}

#[test]
fn m2_multi_turn_haptics_and_m3_out_and_back_gps_glitch() {
    // M-2: Straight(500m) -> Left(400m) -> Right(300m) -> Arrive(0m).
    let p0 = NavGeoPoint { lat: 10.7700, lon: 106.7000 };
    let p1 = NavGeoPoint { lat: 10.7745, lon: 106.7000 };    // ~500m North
    let p2 = NavGeoPoint { lat: 10.7745, lon: 106.69635 };   // ~400m West
    let p3 = NavGeoPoint { lat: 10.7772, lon: 106.69635 };   // ~300m North
    let poly = serde_json::to_string(&encode_polyline6(&[p0, p1, p2, p3])).unwrap();
    let multi_body = format!(
        r#"{{"routes":[{{"distance_m":1200,"duration_s":150,"polyline6":{poly},"steps":[
            {{"maneuver_id":1,"roundabout_exit":0,"distance_m":500,"street_name":"Đường A","location":{{"lat":{},"lon":{}}}}},
            {{"maneuver_id":3,"roundabout_exit":0,"distance_m":400,"street_name":"Đường B","location":{{"lat":{},"lon":{}}}}},
            {{"maneuver_id":6,"roundabout_exit":0,"distance_m":300,"street_name":"Đường C","location":{{"lat":{},"lon":{}}}}},
            {{"maneuver_id":14,"roundabout_exit":0,"distance_m":0,"street_name":"Điểm đến","location":{{"lat":{},"lon":{}}}}}
        ],"has_last_mile_walk":false,"last_mile_walk_m":0}}]}}"#,
        p0.lat, p0.lon, p1.lat, p1.lon, p2.lat, p2.lon, p3.lat, p3.lon
    );
    let sess = plan_with_body(multi_body, TravelMode::Motorcycle);
    sess.set_haptic_settings(HapticSettings {
        preset: HapticPreset::Full, master_enabled: true, turns_enabled: true,
        speedcam_enabled: true, overspeed_enabled: true, calls_enabled: true,
        strength_level: 2, cooldown_s: 15,
    });
    sess.start_trip(0).unwrap();
    assert_eq!(sess.get_trip_snapshot().maneuver_id, 3);

    // 1) 40m before Left turn (end of seg 0) -> TurnLeft (2).
    sess.push_sensor_sample(fix(1_000, 10.77414, 106.7000, 8.0));
    let t1 = sess.poll_next_tx_frame(1_000).unwrap();
    let UwpPacket::NavTelemetry(n1) = decode_packet(&t1.wire_bytes).unwrap() else { panic!() };
    assert_eq!((n1.maneuver_id, n1.next_maneuver_id, n1.haptic_code), (3, 6, 2));
    sess.ack_tx_frame(t1.seq, 1_010);

    // 2) 150m before Right turn (on seg 1, after Left) -> PreTurn200m (1).
    sess.push_sensor_sample(fix(20_000, 10.7745, 106.69772, 8.0));
    let t2 = sess.poll_next_tx_frame(20_000).unwrap();
    let UwpPacket::NavTelemetry(n2) = decode_packet(&t2.wire_bytes).unwrap() else { panic!() };
    assert_eq!((n2.maneuver_id, n2.next_maneuver_id, n2.haptic_code), (6, 14, 1));
    sess.ack_tx_frame(t2.seq, 20_010);

    // 3) 40m before Right turn (end of seg 1) -> MUST vibrate TurnRight (3), NOT TurnLeft (2)!
    sess.push_sensor_sample(fix(40_000, 10.7745, 106.69671, 8.0));
    let t3 = sess.poll_next_tx_frame(40_000).unwrap();
    let UwpPacket::NavTelemetry(n3) = decode_packet(&t3.wire_bytes).unwrap() else { panic!() };
    assert_eq!((n3.maneuver_id, n3.next_maneuver_id, n3.haptic_code), (6, 14, 3));
    sess.ack_tx_frame(t3.seq, 40_010);

    // 4) 40m before Arrive (end of seg 2) -> Arrive (14), haptic None (0), NOT TurnRight (3)!
    sess.push_sensor_sample(fix(60_000, 10.77684, 106.69635, 8.0));
    let t4 = sess.poll_next_tx_frame(60_000).unwrap();
    let UwpPacket::NavTelemetry(n4) = decode_packet(&t4.wire_bytes).unwrap() else { panic!() };
    assert_eq!((n4.maneuver_id, n4.next_maneuver_id, n4.haptic_code), (14, 0, 0));

    // M-3: Brief GPS glitch > 35m on out-and-back route must NOT lock tracker onto return leg.
    let loop_pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7814, lon: 106.7009 },
        NavGeoPoint { lat: 10.7769, lon: 106.70095 },
    ];
    let s_loop = plan_with_body(single_step_body("Hai Bà Trưng", &loop_pts, 1_000), TravelMode::Motorcycle);
    s_loop.start_trip(0).unwrap();
    s_loop.push_sensor_sample(fix(1_000, 10.7775, 106.70090, 8.0));
    assert!(s_loop.get_trip_snapshot().total_rem_hm >= 8);
    s_loop.push_sensor_sample(fix(2_000, 10.7775, 106.70170, 8.0)); // 87m east glitch
    s_loop.push_sensor_sample(fix(3_000, 10.7778, 106.70094, 8.0)); // recovers on outbound leg
    assert!(
        s_loop.get_trip_snapshot().total_rem_hm >= 8,
        "M-3: GPS glitch must not lock out-and-back tracker onto return leg, got {} hm",
        s_loop.get_trip_snapshot().total_rem_hm
    );
}

#[test]
fn m5_http_deadline_edge_cases_offline_bounds_walk_eta_and_haptic_fallback() {
    // 1. Slow-loris server dripping 1 line/120ms must fail with NetTimeout within single total deadline.
    let l_slow = TcpListener::bind("127.0.0.1:0").unwrap();
    let a_slow = l_slow.local_addr().unwrap();
    let srv_slow = thread::spawn(move || {
        let (mut s, _) = l_slow.accept().unwrap();
        read_req(&mut s);
        let _ = s.write_all(b"HTTP/1.1 200 OK\r\n");
        for _ in 0..45 {
            thread::sleep(Duration::from_millis(120));
            if s.write_all(b"X-Pad: a\r\n").is_err() {
                break;
            }
        }
    });
    let t0 = Instant::now();
    let err = new_session(&format!("http://{a_slow}"), "tok-slow")
        .plan_route(req_with_mode(TravelMode::Motorcycle))
        .unwrap_err();
    assert_eq!(err, NaviError::NetTimeout);
    assert!(t0.elapsed() < Duration::from_millis(4_500));
    let _ = srv_slow.join();

    // 2. Malformed URLs & HTTP wire edge cases (CRLF, non-HTTP/1. status, TE/CL smuggling, +hex, >1MiB).
    for bad in [
        "http://:8080",
        "http://[not-ipv6]:8080",
        "http://127.0.0.1:8080/đường",
        "http://127.0.0.1:+8080",
        "http://127.0.0.1:8080\r\n",
    ] {
        assert_eq!(
            new_session(bad, "tok").plan_route(req_with_mode(TravelMode::Motorcycle)).unwrap_err(),
            NaviError::NetTlsOrHttpError
        );
    }
    let bad_resps: Vec<Vec<u8>> = vec![
        b"GARBAGE 200 OK\r\nContent-Length: 2\r\n\r\n{}".to_vec(),
        b"\tHTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}".to_vec(),
        b"HTTP/1.1 000 OK\r\nContent-Length: 2\r\n\r\n{}".to_vec(),
        b"HTTP/1.1 200 OK\r\nTransfer-Encoding: notchunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n".to_vec(),
        b"HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip, chunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n".to_vec(),
        b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Length: 2\r\n\r\n2\r\n{}\r\n0\r\n\r\n".to_vec(),
        b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n+2\r\n{}\r\n0\r\n\r\n".to_vec(),
        [b"HTTP/1.1 200 OK\r\n\r\n".as_slice(), &vec![b' '; 1_048_600]].concat(),
    ];
    for raw_resp in bad_resps {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = l.local_addr().unwrap();
        let h = thread::spawn(move || {
            let (mut s, _) = l.accept().unwrap();
            read_req(&mut s);
            let _ = s.write_all(&raw_resp);
        });
        assert_eq!(
            new_session(&format!("http://{addr}"), "tok")
                .plan_route(req_with_mode(TravelMode::Motorcycle))
                .unwrap_err(),
            NaviError::NetTlsOrHttpError
        );
        let _ = h.join();
    }

    // 2b. Live TCP IPv6 loopback http://[::1]:<port> end-to-end check (when host OS enables IPv6).
    if let Ok(l6) = TcpListener::bind("[::1]:0") {
        let a6 = l6.local_addr().unwrap();
        let v6_pts = [
            NavGeoPoint { lat: 10.7769, lon: 106.7009 },
            NavGeoPoint { lat: 10.7810, lon: 106.7009 },
        ];
        let v6_body = single_step_body("IPv6 Lê Lợi", &v6_pts, 455);
        let srv6 = thread::spawn(move || {
            let (mut s, _) = l6.accept().unwrap();
            let _ = s.set_read_timeout(Some(Duration::from_secs(2)));
            let mut buf = [0u8; 4096];
            let n = s.read(&mut buf).unwrap_or(0);
            let req_text = String::from_utf8_lossy(&buf[..n]).into_owned();
            let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{v6_body}", v6_body.len());
            let _ = s.write_all(resp.as_bytes());
            req_text
        });
        let plan6 = new_session(&format!("http://[::1]:{}", a6.port()), "tok-v6")
            .plan_route(req_with_mode(TravelMode::Motorcycle))
            .unwrap();
        assert_eq!(plan6.candidates.len(), 1);
        let req6 = srv6.join().unwrap();
        assert!(req6.contains(&format!("Host: [::1]:{}", a6.port())));
    }

    // 3. Offline pack TOCTOU-safe read_bounded rejects empty & oversized files (> 2 MiB).
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let dir = std::env::temp_dir().join(format!("navi2_m08_m5_{}_{nanos}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    let empty_f = dir.join("empty.json");
    let big_f = dir.join("big.json");
    fs::write(&empty_f, b"").unwrap();
    fs::write(&big_f, vec![b' '; 2 * 1024 * 1024 + 8]).unwrap();
    let s_off = new_session("", "tok-off");
    assert_eq!(s_off.mount_offline_pack(empty_f.to_string_lossy().into_owned()).unwrap_err(), NaviError::OfflinePackCorrupt);
    assert_eq!(s_off.mount_offline_pack(big_f.to_string_lossy().into_owned()).unwrap_err(), NaviError::OfflinePackCorrupt);
    let _ = fs::remove_dir_all(&dir);

    // 4. TravelMode::Walk uses walking speed floor (~1.35 m/s), not 5.0 m/s.
    let walk_pts = [
        NavGeoPoint { lat: 10.7700, lon: 106.7000 },
        NavGeoPoint { lat: 10.7790, lon: 106.7000 },
    ];
    let s_walk = plan_with_body(single_step_body("Phố đi bộ", &walk_pts, 1_000), TravelMode::Walk);
    s_walk.start_trip(0).unwrap();
    s_walk.push_sensor_sample(fix(1_000, 10.7700, 106.7000, 0.2));
    assert!(s_walk.get_trip_snapshot().eta_min >= 12);

    // 5. Lower-priority enabled haptic fires when higher-priority alert is disabled (Full & DriverFocus).
    let turn_pts = [
        NavGeoPoint { lat: 10.7700, lon: 106.7000 },
        NavGeoPoint { lat: 10.7710, lon: 106.7000 },
        NavGeoPoint { lat: 10.7710, lon: 106.6990 },
    ];
    let poly_t = serde_json::to_string(&encode_polyline6(&turn_pts)).unwrap();
    let turn_body = format!(
        r#"{{"routes":[{{"distance_m":220,"duration_s":30,"polyline6":{poly_t},"steps":[
            {{"maneuver_id":1,"roundabout_exit":0,"distance_m":110,"street_name":"A","location":{{"lat":10.7700,"lon":106.7000}}}},
            {{"maneuver_id":3,"roundabout_exit":0,"distance_m":110,"street_name":"B","location":{{"lat":10.7710,"lon":106.7000}}}},
            {{"maneuver_id":14,"roundabout_exit":0,"distance_m":0,"street_name":"Đích","location":{{"lat":10.7710,"lon":106.6990}}}}
        ],"has_last_mile_walk":false,"last_mile_walk_m":0}}]}}"#
    );
    let s_hap = plan_with_body(turn_body, TravelMode::Motorcycle);
    s_hap.add_personal_pin(PersonalPinInput {
        lat: 10.7715, lon: 106.7000, cam_type: 1, speed_limit_kph: Some(50), heading_deg: Some(0),
    });
    s_hap.set_haptic_settings(HapticSettings {
        preset: HapticPreset::Full, master_enabled: true, turns_enabled: true,
        speedcam_enabled: false, overspeed_enabled: false, calls_enabled: true,
        strength_level: 2, cooldown_s: 15,
    });
    s_hap.start_trip(0).unwrap();
    s_hap.push_sensor_sample(fix(1_000, 10.7707, 106.7000, 8.0));
    assert_eq!(s_hap.get_trip_snapshot().cam_type, 1);
    let tx = s_hap.poll_next_tx_frame(1_000).unwrap();
    let UwpPacket::NavTelemetry(nav) = decode_packet(&tx.wire_bytes).unwrap() else { panic!() };
    assert_eq!(nav.haptic_code, 2, "M-5: TurnLeft must fire when SpeedCam is disabled");
    s_hap.ack_tx_frame(tx.seq, 1_010);

    // DriverFocus disables OffRoute -> when simultaneously off-route & near SpeedCam, SpeedCamAlert (5) must fire!
    let s_df = plan_with_body(single_step_body("A", &walk_pts, 1_000), TravelMode::Motorcycle);
    s_df.set_haptic_settings(HapticSettings {
        preset: HapticPreset::DriverFocus, master_enabled: true, turns_enabled: true,
        speedcam_enabled: true, overspeed_enabled: true, calls_enabled: true,
        strength_level: 2, cooldown_s: 15,
    });
    s_df.start_trip(0).unwrap();
    s_df.push_sensor_sample(fix(1_000, 10.7700, 106.7010, 10.0)); // off-route > 100m
    s_df.ack_tx_frame(s_df.poll_next_tx_frame(1_000).unwrap().seq, 1_010);
    s_df.add_personal_pin(PersonalPinInput {
        lat: 10.7720, lon: 106.7010, cam_type: 2, speed_limit_kph: Some(50), heading_deg: Some(0),
    });
    s_df.push_sensor_sample(fix(4_000, 10.7710, 106.7010, 10.0)); // triggers OffRoute + SpeedCamAlert
    let df_tx = s_df.poll_next_tx_frame(4_000).unwrap();
    let UwpPacket::NavTelemetry(df_nav) = decode_packet(&df_tx.wire_bytes).unwrap() else { panic!() };
    assert_eq!(df_nav.haptic_code, 5, "M-5: DriverFocus must fall back from disabled OffRoute to SpeedCamAlert");
}
