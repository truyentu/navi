//! TDD Regression Tests (Part 1) for R3 Review Findings: B-1, B-2, M-1.

use std::fs;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::{Arc, Barrier};
use std::thread;
use std::time::Duration;

use ble_v2_cleanroom::{compute_step2_hmac, derive_session_keys, LEAST_PRIVILEGE_DEFAULT_MASK};
use navi_core::{
    CallAlertInput, GeoPoint, NaviCoreSession, NaviError, RouteRequest, SensorSample,
    SessionConfig, TravelMode, TripState, TxPriority,
};
use nav_engine::{encode_polyline6, GeoPoint as NavGeoPoint};
use uwp_codec_scheduler::{
    decode_packet, encode_packet, nav_flags, watch_events, UwpPacket, WatchEventPacket,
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

fn req_moto() -> RouteRequest {
    RouteRequest {
        origin: GeoPoint { lat: 10.7769, lon: 106.7009 },
        destination: GeoPoint { lat: 10.7810, lon: 106.7009 },
        via_points: vec![],
        mode: TravelMode::Motorcycle,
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

fn plan_with_body(body: String) -> NaviCoreSession {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = l.local_addr().unwrap();
    let srv = thread::spawn(move || {
        let (mut s, _) = l.accept().unwrap();
        read_req(&mut s);
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len());
        let _ = s.write_all(resp.as_bytes());
    });
    let sess = new_session(&format!("http://{addr}"), "tok-reg");
    sess.plan_route(req_moto()).unwrap();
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
fn b1_overlapping_plan_route_failure_rolls_back_and_arrived_to_routing_clears_telemetry() {
    let pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ];
    let body_a = single_step_body("Tuyến A", &pts, 455);

    // 1. Overlapping plan_route: A enters Routing; B enters while Routing and fails -> must roll back to Idle.
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = l.local_addr().unwrap();
    let seen = Arc::new(Barrier::new(2));
    let release = Arc::new(Barrier::new(2));
    let (s_seen, s_rel) = (Arc::clone(&seen), Arc::clone(&release));
    let srv = thread::spawn(move || {
        let (mut s1, _) = l.accept().unwrap();
        read_req(&mut s1);
        s_seen.wait();
        s_rel.wait();
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body_a}", body_a.len());
        let _ = s1.write_all(resp.as_bytes());
    });

    let sess = Arc::new(new_session(&format!("http://{addr}"), "tok-b1"));
    let sa = Arc::clone(&sess);
    let th_a = thread::spawn(move || sa.plan_route(req_moto()));
    seen.wait();
    assert_eq!(sess.get_trip_snapshot().state, TripState::Routing);

    let mut bad_b = req_moto();
    bad_b.origin.lat = f64::NAN;
    assert_eq!(sess.plan_route(bad_b).unwrap_err(), NaviError::RouteNoPath);
    assert_eq!(sess.get_trip_snapshot().state, TripState::Idle, "B-1: must not stick in Routing");

    release.wait();
    let _ = th_a.join().unwrap();
    srv.join().unwrap();
    assert_eq!(sess.get_trip_snapshot().state, TripState::Idle);
    assert_eq!(sess.start_trip(0).unwrap_err(), NaviError::RouteNoPath, "stale A must not populate candidates");

    // 2. Arrived -> Routing clears stale street_name and maneuver_id=14 while in Routing.
    let l2 = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr2 = l2.local_addr().unwrap();
    let body2 = single_step_body("Lê Lợi", &pts, 455);
    let seen2 = Arc::new(Barrier::new(2));
    let rel2 = Arc::new(Barrier::new(2));
    let (s_seen2, s_rel2) = (Arc::clone(&seen2), Arc::clone(&rel2));
    let srv2 = thread::spawn(move || {
        let (mut s1, _) = l2.accept().unwrap();
        read_req(&mut s1);
        let r1 = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body2}", body2.len());
        let _ = s1.write_all(r1.as_bytes());
        let (mut s2, _) = l2.accept().unwrap();
        read_req(&mut s2);
        s_seen2.wait();
        s_rel2.wait();
        let _ = s2.write_all(b"HTTP/1.1 503 Service Unavailable\r\nContent-Length: 2\r\n\r\n{}");
    });

    let s_arr = Arc::new(new_session(&format!("http://{addr2}"), "tok-arr"));
    s_arr.plan_route(req_moto()).unwrap();
    s_arr.start_trip(0).unwrap();
    s_arr.push_sensor_sample(fix(1_000, 10.7785, 106.7009, 8.0));
    s_arr.push_sensor_sample(fix(5_000, 10.78098, 106.7009, 0.2));
    s_arr.push_sensor_sample(fix(8_500, 10.78099, 106.7009, 0.1));
    assert_eq!(s_arr.get_trip_snapshot().state, TripState::Arrived);

    let sc = Arc::clone(&s_arr);
    let th_c = thread::spawn(move || sc.plan_route(req_moto()));
    seen2.wait();
    let routing_snap = s_arr.get_trip_snapshot();
    assert_eq!(routing_snap.state, TripState::Routing);
    assert_eq!(routing_snap.maneuver_id, 0, "Arrived->Routing must clear MANEUVER_ARRIVE");
    assert!(routing_snap.street_name.is_empty(), "Arrived->Routing must clear stale street_name");
    rel2.wait();
    assert_eq!(th_c.join().unwrap().unwrap_err(), NaviError::NetServerError);
    srv2.join().unwrap();
}

#[test]
fn b2_arrived_purges_stale_p1_keeps_call_allows_resync_and_arms_ble_auto_yield() {
    let pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ];
    let sess = plan_with_body(single_step_body("Nguyễn Huệ", &pts, 455));

    // Authenticate BLE V2 session before trip.
    let (p_nonce, w_nonce, real_key) = ([0x21u8; 16], [0x43u8; 16], [0xA5u8; 16]);
    let derived = derive_session_keys(&real_key, &p_nonce, &w_nonce).unwrap();
    let w_hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);
    sess.ble_v2_start_auth(p_nonce.to_vec()).unwrap();
    sess.ble_v2_verify_step2_candidates(
        p_nonce.to_vec(), w_nonce.to_vec(), w_hmac.to_vec(), vec![real_key.to_vec()],
    ).unwrap();
    sess.ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone".into()).unwrap();

    let tid = sess.start_trip(0).unwrap();
    // Leave P1 NAV_ACTIVE unpolled in scheduler, also enqueue P0 CallAlert, then reach Arrived!
    sess.push_sensor_sample(fix(1_000, 10.7785, 106.7009, 8.0));
    sess.push_sensor_sample(fix(5_000, 10.78098, 106.7009, 0.2));
    sess.push_incoming_call(CallAlertInput {
        call_id: 9, app_id: 1, caller_name: "An".into(),
        is_ringing: true, is_ended: false, is_video_call: false,
    });
    sess.push_sensor_sample(fix(8_500, 10.78099, 106.7009, 0.1));
    assert_eq!(sess.get_trip_snapshot().state, TripState::Arrived);

    let f1 = sess.poll_next_tx_frame(8_500).expect("P0 CallAlert must be preserved");
    assert_eq!(f1.priority, TxPriority::P0Critical);
    assert!(matches!(decode_packet(&f1.wire_bytes).unwrap(), UwpPacket::CallAlert(_)));
    sess.ack_tx_frame(f1.seq, 8_510);

    let f2 = sess.poll_next_tx_frame(8_520).expect("P0 ARRIVED must emit");
    assert_eq!(f2.priority, TxPriority::P0Critical);
    let UwpPacket::NavTelemetry(arr) = decode_packet(&f2.wire_bytes).unwrap() else { panic!() };
    assert_ne!(arr.flags & nav_flags::ARRIVED, 0);
    assert_eq!(arr.flags & nav_flags::NAV_ACTIVE, 0);
    sess.ack_tx_frame(f2.seq, 8_530);

    assert!(
        sess.poll_next_tx_frame(8_540).is_none(),
        "B-2: stale P1 NAV_ACTIVE must NEVER emit after P0 ARRIVED"
    );

    // Watch RESYNC_TRIP while Arrived must still emit P0 ARRIVED (never dropped).
    let resync = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
        seq: 10, flags: 0, trip_id: tid, event_type: watch_events::RESYNC_TRIP,
        param1: 0, param2: 0, watch_bat_pct: 80, rssi_neg: 60,
    })).unwrap();
    assert!(sess.handle_watch_bytes(resync).unwrap().is_some());
    let f_resync = sess.poll_next_tx_frame(9_000).expect("RESYNC_TRIP while Arrived must emit 0x02 ARRIVED");
    let UwpPacket::NavTelemetry(res_nav) = decode_packet(&f_resync.wire_bytes).unwrap() else { panic!() };
    assert_ne!(res_nav.flags & nav_flags::ARRIVED, 0);
    sess.ack_tx_frame(f_resync.seq, 9_010);
    assert!(sess.poll_next_tx_frame(9_020).is_none());

    // Remaining in Arrived (without stop_trip) MUST arm BLE Auto-Yield 30s (armed at arrival t=8_500).
    assert!(!sess.ble_v2_should_yield_idle(38_499));
    assert!(sess.ble_v2_should_yield_idle(38_500), "B-2: Arrived must auto-yield BLE after 30s");

    // Watch-detached arrival (no poll_next_tx_frame) AND Arrived -> Routing (plan_route Ok without start_trip)
    // MUST STILL auto-yield BLE at exact 30s from arrival (never delayed to 60s or stuck false forever).
    let l_re = TcpListener::bind("127.0.0.1:0").unwrap();
    let a_re = l_re.local_addr().unwrap();
    let body_re = single_step_body("Nguyễn Huệ", &pts, 455);
    let srv_re = thread::spawn(move || {
        for _ in 0..2 {
            let (mut s, _) = l_re.accept().unwrap();
            read_req(&mut s);
            let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body_re}", body_re.len());
            let _ = s.write_all(resp.as_bytes());
        }
    });
    let s_det = new_session(&format!("http://{a_re}"), "tok-arr-yield");
    s_det.ble_v2_start_auth(p_nonce.to_vec()).unwrap();
    s_det.ble_v2_verify_step2_candidates(
        p_nonce.to_vec(), w_nonce.to_vec(), w_hmac.to_vec(), vec![real_key.to_vec()],
    ).unwrap();
    s_det.ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone".into()).unwrap();
    s_det.plan_route(req_moto()).unwrap();
    s_det.start_trip(0).unwrap();
    s_det.push_sensor_sample(fix(1_000, 10.7785, 106.7009, 8.0));
    s_det.push_sensor_sample(fix(5_000, 10.78098, 106.7009, 0.2));
    s_det.push_sensor_sample(fix(8_500, 10.78099, 106.7009, 0.1));
    assert_eq!(s_det.get_trip_snapshot().state, TripState::Arrived);
    // Transition Arrived -> Routing (no poll_next_tx_frame, no start_trip): MUST yield at t=38_500!
    s_det.plan_route(req_moto()).unwrap();
    srv_re.join().unwrap();
    assert_eq!(s_det.get_trip_snapshot().state, TripState::Routing);
    assert!(!s_det.ble_v2_should_yield_idle(38_499));
    assert!(
        s_det.ble_v2_should_yield_idle(38_500),
        "Arrived (no poll) and Arrived->Routing without start_trip must still Auto-Yield BLE at 30s"
    );

    // BLE Step-3 auth completed while in Routing (never starting trip) must also Auto-Yield at 30s.
    s_det.ble_v2_start_auth(p_nonce.to_vec()).unwrap();
    s_det.ble_v2_verify_step2_candidates(
        p_nonce.to_vec(), w_nonce.to_vec(), w_hmac.to_vec(), vec![real_key.to_vec()],
    ).unwrap();
    s_det.ble_v2_build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone".into()).unwrap();
    assert!(!s_det.ble_v2_should_yield_idle(50_000));
    assert!(!s_det.ble_v2_should_yield_idle(79_999));
    assert!(s_det.ble_v2_should_yield_idle(80_000), "Routing without active trip must Auto-Yield at 30s");
}

#[test]
fn m1_plan_generation_fencing_for_start_trip_start_free_ride_and_watch_stop_nav() {
    let pts = [
        NavGeoPoint { lat: 10.7769, lon: 106.7009 },
        NavGeoPoint { lat: 10.7810, lon: 106.7009 },
    ];
    let run_fenced_case = |stale_name: &str, act: fn(&NaviCoreSession, u16)| -> NaviCoreSession {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = l.local_addr().unwrap();
        let body = single_step_body(stale_name, &pts, 455);
        let seen = Arc::new(Barrier::new(2));
        let rel = Arc::new(Barrier::new(2));
        let (s_seen, s_rel) = (Arc::clone(&seen), Arc::clone(&rel));
        let srv = thread::spawn(move || {
            let (mut s, _) = l.accept().unwrap();
            read_req(&mut s);
            s_seen.wait();
            s_rel.wait();
            let resp = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len());
            let _ = s.write_all(resp.as_bytes());
        });
        let sess = Arc::new(new_session(&format!("http://{addr}"), "tok-m1"));
        let tid = if stale_name == "StaleWatchStop" { sess.start_free_ride() } else { 0 };
        let s_bg = Arc::clone(&sess);
        let th = thread::spawn(move || s_bg.plan_route(req_moto()).unwrap());
        seen.wait();
        act(&sess, tid);
        rel.wait();
        let _ = th.join().unwrap();
        srv.join().unwrap();
        Arc::try_unwrap(sess).ok().unwrap()
    };

    // 1. start_free_ride fences in-flight plan_route.
    let s1 = run_fenced_case("StaleFreeRide", |s, _| { s.start_free_ride(); });
    assert_eq!(s1.start_trip(0).unwrap_err(), NaviError::RouteNoPath);

    // 2. Watch 0x05 STOP_NAV fences in-flight plan_route.
    let s2 = run_fenced_case("StaleWatchStop", |s, tid| {
        let stop = encode_packet(&UwpPacket::WatchEvent(WatchEventPacket {
            seq: 1, flags: 0, trip_id: tid, event_type: watch_events::STOP_NAV,
            param1: 0, param2: 0, watch_bat_pct: 80, rssi_neg: 60,
        })).unwrap();
        assert!(s.handle_watch_bytes(stop).unwrap().is_some());
    });
    assert_eq!(s2.start_trip(0).unwrap_err(), NaviError::RouteNoPath);

    // 3. start_trip fences in-flight plan_route (preserves already selected candidate list).
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = l.local_addr().unwrap();
    let b_good = single_step_body("Tuyến Chuẩn", &pts, 455);
    let b_stale = single_step_body("Tuyến Cũ Bị Chặn", &pts, 455);
    let seen = Arc::new(Barrier::new(2));
    let rel = Arc::new(Barrier::new(2));
    let (s_seen, s_rel) = (Arc::clone(&seen), Arc::clone(&rel));
    let srv = thread::spawn(move || {
        let (mut s1, _) = l.accept().unwrap();
        read_req(&mut s1);
        let _ = s1.write_all(format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{b_good}", b_good.len()).as_bytes());
        let (mut s2, _) = l.accept().unwrap();
        read_req(&mut s2);
        s_seen.wait();
        s_rel.wait();
        let _ = s2.write_all(format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{b_stale}", b_stale.len()).as_bytes());
    });
    let s3 = Arc::new(new_session(&format!("http://{addr}"), "tok-m1c"));
    s3.plan_route(req_moto()).unwrap();
    let s3_bg = Arc::clone(&s3);
    let th = thread::spawn(move || s3_bg.plan_route(req_moto()).unwrap());
    seen.wait();
    s3.start_trip(0).unwrap();
    rel.wait();
    let _ = th.join().unwrap();
    srv.join().unwrap();
    s3.start_trip(0).unwrap();
    assert_eq!(s3.get_trip_snapshot().street_name, "Tuyến Chuẩn");
}
