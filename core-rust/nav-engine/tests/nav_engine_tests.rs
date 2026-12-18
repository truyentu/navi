//! TDD tests for `M02 nav-engine`: Pure RAM FSM, Anti-ZigZag, 3-Tier Anti-442,
//! `< 200ms` Online->Offline fallback, Share Link `/maps/dir/...`, VN query normalizer.

use std::sync::Mutex;

use nav_engine::{
    decode_polyline6, encode_polyline6, normalize_vn_query, parse_share_link, rank_candidates,
    EventBurstDebouncer, GeoPoint, HybridRouter, NavError, ProviderQuery, PureRamTripFsm,
    RouteCandidate, RouteProvider, RouteRequest, RouteStep, TravelMode, TripState,
    WatchEventEffect, MANEUVER_WALK_LAST_MILE,
};

fn sample_req(allow_offline: bool) -> RouteRequest {
    RouteRequest {
        origin: GeoPoint { lat: 10.8712, lon: 106.7689 },
        destination: GeoPoint { lat: 10.8748, lon: 106.7715 },
        via_points: vec![],
        mode: TravelMode::Motorcycle,
        prefer_main_roads: false,
        heading_deg: Some(60),
        allow_offline_fallback: allow_offline,
    }
}

fn sample_candidate(idx: u32, dist: u32, dur: u32, pts: &[GeoPoint], maneuvers: &[u8]) -> RouteCandidate {
    let steps = maneuvers
        .iter()
        .enumerate()
        .map(|(i, &m)| RouteStep {
            maneuver_id: m,
            roundabout_exit: 0,
            distance_m: 100,
            street_name: format!("Đường {i}"),
            location: pts.first().copied().unwrap_or(GeoPoint { lat: 10.87, lon: 106.77 }),
        })
        .collect();
    RouteCandidate {
        index: idx,
        distance_m: dist,
        duration_s: dur,
        polyline6: encode_polyline6(pts),
        steps,
        has_last_mile_walk: false,
        last_mile_walk_m: 0,
        used_offline_engine: false,
    }
}

type QueryFn = Box<dyn Fn(&ProviderQuery) -> Result<Vec<RouteCandidate>, NavError> + Send + Sync>;

struct StubProvider {
    seen_radii: Mutex<Vec<u16>>,
    behavior: QueryFn,
}

impl RouteProvider for StubProvider {
    fn query(&self, query: &ProviderQuery) -> Result<Vec<RouteCandidate>, NavError> {
        self.seen_radii.lock().unwrap().push(query.snap_radius_m);
        (self.behavior)(query)
    }
}

#[test]
fn pure_ram_trip_fsm_enforces_detach_fencing_and_arrival_hysteresis() {
    let mut fsm = PureRamTripFsm::new();
    assert_eq!(fsm.state(), TripState::Idle);
    assert_eq!(fsm.trip_id(), 0);

    let pts = vec![
        GeoPoint { lat: 10.8712, lon: 106.7689 },
        GeoPoint { lat: 10.8748, lon: 106.7715 },
    ];
    let tid = fsm.start_trip(sample_candidate(0, 420, 90, &pts, &[3, 14])).unwrap();
    assert_eq!(tid, 1);
    assert_eq!(fsm.state(), TripState::Navigating);

    // Stale trip_id MUST be dropped without mutating active trip.
    assert_eq!(fsm.handle_watch_event(999, 8), WatchEventEffect::StaleDropped);
    assert_eq!(fsm.state(), TripState::Navigating);
    assert_eq!(fsm.stale_events_dropped(), 1);

    // Detach != End Trip; Resync restores watch flag cleanly.
    assert_eq!(fsm.handle_watch_event(tid, 9), WatchEventEffect::WatchDetached);
    assert!(fsm.is_watch_detached());
    assert_eq!(fsm.state(), TripState::Navigating);
    assert_eq!(fsm.handle_watch_event(tid, 10), WatchEventEffect::ResyncRequested);
    assert!(!fsm.is_watch_detached());

    // Before departing, dwelling near destination does NOT trigger Arrived.
    assert!(!fsm.update_progress(10.0, 0.5, 0.0, 1_000).just_arrived);
    assert!(!fsm.update_progress(10.0, 0.5, 0.0, 5_000).just_arrived);

    // Depart at 30 km/h, then pass within 20m at 15 km/h -> premature arrival blocked!
    fsm.update_progress(200.0, 30.0, 150.0, 10_000);
    let pass_by = fsm.update_progress(18.0, 15.0, 400.0, 20_000);
    assert!(pass_by.premature_arrival_blocked);
    assert_eq!(pass_by.state, TripState::Navigating);

    // Enter < 25m at < 5 km/h: must dwell >= 3000ms continuously.
    assert_eq!(fsm.update_progress(10.0, 2.0, 415.0, 26_000).state, TripState::Navigating);
    assert_eq!(fsm.update_progress(6.0, 1.0, 418.0, 28_999).state, TripState::Navigating);
    let arrived = fsm.update_progress(4.0, 0.3, 420.0, 29_000);
    assert!(arrived.just_arrived);
    assert_eq!(arrived.state, TripState::Arrived);

    // Fresh instance simulates restart: Pure RAM never persists Arrived.
    assert_eq!(PureRamTripFsm::new().state(), TripState::Idle);
}

#[test]
fn heading_aware_reroute_and_0x02_event_burst_350ms_debounce() {
    let mut fsm = PureRamTripFsm::new();
    // Free-Ride has no active route -> check_off_route returns None.
    assert_eq!(fsm.start_free_ride(), 1);
    assert!(fsm.check_off_route(45.0, 25.0, 125, 1_000).is_none());
    assert!(fsm.check_off_route(45.0, 25.0, 125, 5_000).is_none());

    let pts = vec![GeoPoint { lat: 10.87, lon: 106.76 }, GeoPoint { lat: 10.88, lon: 106.77 }];
    let tid = fsm.start_trip(sample_candidate(0, 500, 90, &pts, &[1, 14])).unwrap();
    assert_eq!(tid, 2);

    assert!(fsm.check_off_route(40.0, 5.0, 120, 1_000).is_none()); // speed <= 8 km/h
    assert!(fsm.check_off_route(40.0, 25.0, 120, 2_000).is_none()); // dwell start
    assert!(fsm.check_off_route(42.0, 25.0, 120, 4_499).is_none()); // < 2.5s
    let hint = fsm.check_off_route(45.0, 25.0, 125, 4_500).expect("must emit heading-aware reroute");
    assert_eq!(hint.heading_deg, 125);
    assert_eq!(hint.heading_tolerance_deg, 60);

    let mut debouncer = EventBurstDebouncer::new(100); // floor clamped to >= 350ms
    assert!(debouncer.allow_burst(1_000, false));
    assert!(!debouncer.allow_burst(1_349, false));
    assert!(debouncer.allow_burst(1_350, false));
    assert!(debouncer.allow_burst(1_400, true)); // Arrived bypasses debounce
}

#[test]
fn anti_zigzag_ranker_prevents_slower_zigzag_alley_beating_main_road() {
    let zigzag_pts = vec![
        GeoPoint { lat: 22.4800, lon: 103.9700 },
        GeoPoint { lat: 22.4810, lon: 103.9700 },
        GeoPoint { lat: 22.4810, lon: 103.9710 },
        GeoPoint { lat: 22.4800, lon: 103.9710 },
        GeoPoint { lat: 22.4800, lon: 103.9720 },
    ];
    let smooth_pts = vec![
        GeoPoint { lat: 22.4800, lon: 103.9700 },
        GeoPoint { lat: 22.4800, lon: 103.9720 },
    ];
    let zigzag = sample_candidate(0, 1200, 240, &zigzag_pts, &[3, 6, 4, 7, 8, 3, 6, 14]);
    let main_road = sample_candidate(1, 1300, 200, &smooth_pts, &[1, 14]);

    let ranked = rank_candidates(vec![zigzag, main_road], true);
    assert_eq!(ranked[0].duration_s, 200);
    assert_eq!(ranked[0].index, 0);
    assert_eq!(ranked[1].index, 1);
}

#[test]
fn three_tier_anti_442_and_online_to_offline_under_200ms_fallback() {
    let dest = GeoPoint { lat: 10.8748, lon: 106.7715 };
    let near_alley_mouth = GeoPoint { lat: 10.8744, lon: 106.7712 }; // ~55m from dest

    // 1. 3-Tier Anti-442 escalates 35m -> 150m -> 400m and appends WalkLastMile (maneuver 15).
    let online_442 = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(move |q| {
            if q.snap_radius_m < 400 {
                Err(NavError::RouteNoPath)
            } else {
                Ok(vec![sample_candidate(0, 380, 75, &[q.request.origin, near_alley_mouth], &[3])])
            }
        }),
    };
    let router = HybridRouter::new(online_442, None::<StubProvider>);
    let out = router.plan_route(sample_req(true)).unwrap();
    assert!(!out.plan.served_offline);
    assert_eq!(out.anti_442_tier_used, 3);
    assert!(out.plan.candidates[0].has_last_mile_walk);
    assert!(out.plan.candidates[0].last_mile_walk_m >= 40);
    assert_eq!(out.plan.candidates[0].steps.last().unwrap().maneuver_id, MANEUVER_WALK_LAST_MILE);

    // 2. Network 503/429/Timeout falls back to offline pack in < 200ms; 442 NEVER falls back.
    let online_503 = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| Err(NavError::NetServerError)),
    };
    let offline_ok = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(move |q| {
            Ok(vec![sample_candidate(0, 420, 80, &[q.request.origin, dest], &[1, 14])])
        }),
    };
    let hybrid = HybridRouter::new(online_503, Some(offline_ok));
    let fb = hybrid.plan_route(sample_req(true)).unwrap();
    assert!(fb.plan.served_offline);
    assert!(fb.plan.candidates[0].used_offline_engine);
    assert!(fb.fallback_elapsed_ms.unwrap() < 200);

    let online_hard_442 = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| Err(NavError::RouteNoPath)),
    };
    let offline_should_not_run = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| panic!("442 RouteNoPath must NEVER trigger offline network fallback")),
    };
    let strict_442 = HybridRouter::new(online_hard_442, Some(offline_should_not_run));
    assert_eq!(strict_442.plan_route(sample_req(true)).unwrap_err(), NavError::RouteNoPath);
}

#[test]
fn parse_share_link_and_normalize_vn_query_and_polyline6() {
    let dir_pts = parse_share_link(
        "https://www.google.com/maps/dir/10.7769,106.7009/10.8231,106.6297/10.8712,106.7689",
    )
    .unwrap();
    assert_eq!(dir_pts.len(), 3);
    assert!((dir_pts[0].lat - 10.7769).abs() < 1e-6);
    assert!((dir_pts[2].lon - 106.7689).abs() < 1e-6);

    let query_dir = parse_share_link(
        "https://www.google.com/maps/dir/?api=1&origin=10.7769%2C106.7009&waypoints=10.80,106.72%7C10.82,106.74&destination=10.8712,106.7689",
    )
    .unwrap();
    assert_eq!(query_dir.len(), 4);

    let geo_pts = parse_share_link("geo:21.0285,105.8542?q=21.0285,105.8542(Hồ Hoàn Kiếm)").unwrap();
    assert_eq!(geo_pts.len(), 1);
    assert!((geo_pts[0].lat - 21.0285).abs() < 1e-6);

    let apple_pts = parse_share_link("https://maps.apple.com/?saddr=10.77,106.70&daddr=10.87,106.77").unwrap();
    assert_eq!(apple_pts.len(), 2);

    assert_eq!(parse_share_link("https://example.com/no-coords").unwrap_err(), NavError::RouteNoPath);
    assert_eq!(parse_share_link("geo:95.0,106.7").unwrap_err(), NavError::RouteNoPath);

    assert_eq!(
        normalize_vn_query("  189 / 11 Hoàng Cầm, Thủ Đức — Đắk Lắk  "),
        "189/11 hoang cam, thu duc - dak lak"
    );
    assert_eq!(normalize_vn_query("Đường Điện Biên Phủ"), "duong dien bien phu");

    let encoded = encode_polyline6(&dir_pts);
    let decoded = decode_polyline6(&encoded).unwrap();
    assert_eq!(decoded.len(), 3);
    assert!((decoded[1].lat - 10.8231).abs() < 1e-5);

    // Additional share link formats & malformed polyline/NFD negative guards.
    assert_eq!(parse_share_link("https://www.google.com/maps/place/X/@10.77,106.70,17z/data=!3d10.7712!4d106.7022").unwrap().len(), 1);
    assert_eq!(parse_share_link("https://www.google.com/maps/@10.77,106.70,17z").unwrap().len(), 1);
    assert_eq!(parse_share_link("").unwrap_err(), NavError::RouteNoPath);
    assert_eq!(normalize_vn_query("123 / 45 / 6 Đu\u{031B}o\u{031B}\u{0300}ng a\u{0301}"), "123/45/6 duong a");
    assert_eq!(decode_polyline6("!!!").unwrap_err(), NavError::RouteNoPath);
    assert_eq!(decode_polyline6("~".repeat(20).as_str()).unwrap_err(), NavError::RouteNoPath);
}

#[test]
fn r3_negative_edge_cases_for_fsm_and_hybrid_router() {
    let mut fsm = PureRamTripFsm::new();
    let empty_cand = sample_candidate(0, 0, 0, &[], &[]);
    assert_eq!(fsm.start_trip(empty_cand).unwrap_err(), NavError::RouteNoPath);

    let pts = vec![GeoPoint { lat: 10.87, lon: 106.76 }, GeoPoint { lat: 10.88, lon: 106.77 }];
    let tid = fsm.start_trip(sample_candidate(0, 500, 90, &pts, &[1, 14])).unwrap();
    // NaN / negative inputs ignored safely without panicking or changing state.
    let nan_upd = fsm.update_progress(f64::NAN, f64::INFINITY, -10.0, 1_000);
    assert_eq!(nan_upd.state, TripState::Navigating);
    assert!(!nan_upd.just_arrived);
    assert!(fsm.check_off_route(f64::NAN, 30.0, 90, 2_000).is_none());
    // StopNav (event 8) with matching trip_id ends trip.
    assert_eq!(fsm.handle_watch_event(tid, 8), WatchEventEffect::StopNavApplied);
    assert_eq!(fsm.state(), TripState::Idle);
    // Debouncer rejects non-monotonic clock regression.
    let mut deb = EventBurstDebouncer::new(350);
    assert!(deb.allow_burst(5_000, false));
    assert!(!deb.allow_burst(4_000, false));

    // Invalid request coords fail fast before calling provider.
    let mut bad_req = sample_req(true);
    bad_req.origin.lat = f64::NAN;
    let panic_prov = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| panic!("provider must not be called for invalid coords")),
    };
    assert_eq!(HybridRouter::new(panic_prov, None::<StubProvider>).plan_route(bad_req).unwrap_err(), NavError::RouteNoPath);

    // allow_offline_fallback=false returns NetTimeout without calling offline provider.
    let online_to = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| Err(NavError::NetTimeout)),
    };
    let offline_panic = StubProvider {
        seen_radii: Mutex::new(vec![]),
        behavior: Box::new(|_| panic!("offline must not run when allow_offline_fallback=false")),
    };
    assert_eq!(HybridRouter::new(online_to, Some(offline_panic)).plan_route(sample_req(false)).unwrap_err(), NavError::NetTimeout);

    // R3 Spec/Code Review regressions:
    // 1. trip_id fencing in Routing rejects both event(0) and stale StopNav(old_tid).
    let mut fsm2 = PureRamTripFsm::new();
    fsm2.begin_routing();
    assert_eq!(fsm2.handle_watch_event(0, 8), WatchEventEffect::StaleDropped);
    assert_eq!(fsm2.state(), TripState::Routing);
    let old_tid = fsm2.start_trip(sample_candidate(0, 500, 90, &pts, &[1, 14])).unwrap();
    fsm2.stop_trip();
    fsm2.begin_routing();
    assert_eq!(fsm2.handle_watch_event(old_tid, 8), WatchEventEffect::StaleDropped);
    assert_eq!(fsm2.state(), TripState::Routing);

    // 2. geo:0,0?q=... skips Null Island; ?api=1&query=...; @lat,lon/data=...; #fragment; negative coords; byte > 126.
    let geo0 = parse_share_link("GEO:0,0?q=10.7769,106.7009(Chợ Bến Thành)").unwrap();
    assert_eq!(geo0.len(), 1);
    assert!((geo0[0].lat - 10.7769).abs() < 1e-6);
    assert_eq!(parse_share_link("https://www.google.com/maps/search/?api=1&query=10.7769,106.7009").unwrap().len(), 1);
    assert_eq!(parse_share_link("https://www.google.com/maps/place/X/@-33.8688,151.2093/data=!4m2").unwrap().len(), 1);
    assert_eq!(parse_share_link("https://www.google.com/maps/dir/10.77,106.70/10.87,106.77#map").unwrap().len(), 2);
    assert_eq!(normalize_vn_query("189 / 11A / 2 Hoàng Cầm"), "189/11a/2 hoang cam");
    assert_eq!(decode_polyline6("_\u{007f}a").unwrap_err(), NavError::RouteNoPath);
    // Multi-byte Vietnamese text must never panic on UTF-8 boundary when checking "geo:" prefix.
    assert_eq!(parse_share_link("Quận 1, Chợ Bến Thành").unwrap_err(), NavError::RouteNoPath);
    assert_eq!(parse_share_link("Thủ Đức").unwrap_err(), NavError::RouteNoPath);
    assert_eq!(parse_share_link("Đắk Lắk").unwrap_err(), NavError::RouteNoPath);
    // Negative coordinates round-trip in polyline6 cleanly.
    let neg = vec![GeoPoint { lat: -33.8688, lon: -151.2093 }, GeoPoint { lat: -33.8700, lon: -151.2100 }];
    let dec_neg = decode_polyline6(&encode_polyline6(&neg)).unwrap();
    assert!((dec_neg[0].lat + 33.8688).abs() < 1e-5 && (dec_neg[0].lon + 151.2093).abs() < 1e-5);
}
