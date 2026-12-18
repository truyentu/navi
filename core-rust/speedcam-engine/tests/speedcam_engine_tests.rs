//! TDD tests for `M04 speedcam-engine`: packed R-Tree `< 500 KB` `0 ms`,
//! 3-layer false-positive filter, Personal Pin merge & offline `P.131b/c` + peak-hour check.

use std::time::Instant;

use speedcam_engine::{
    check_route_regulations, vn_local_datetime, PersonalPinInput, RegulationRule,
    RegulationZoneKind, RiderQuery, SpeedCamEngine, SpeedCamError, SpeedCamRecord, StaticRTree,
    TimeWindowMinutes, MAX_PACK_BYTES, ZONE_FLAG_ODD_EVEN_BAN, ZONE_FLAG_PEAK_HOUR_BAN,
};

fn cam(id: u32, lat: f64, lon: f64, cam_type: u8, lim: u8, hdg: u16, z: i8) -> SpeedCamRecord {
    SpeedCamRecord {
        id,
        lat_e6: (lat * 1e6).round() as i32,
        lon_e6: (lon * 1e6).round() as i32,
        cam_type,
        speed_limit_kph: lim,
        heading_deg: hdg,
        road_level_z: z,
        verified: true,
        bidirectional: false,
        is_personal: false,
    }
}

fn encode_poly6_local(pts: &[(f64, f64)]) -> String {
    let mut out = String::new();
    let (mut prev_lat, mut prev_lon) = (0i64, 0i64);
    for &(lat, lon) in pts {
        let cur_lat = (lat * 1e6).round() as i64;
        let cur_lon = (lon * 1e6).round() as i64;
        for delta in [cur_lat - prev_lat, cur_lon - prev_lon] {
            let mut v = if delta < 0 { !((delta as u64) << 1) } else { (delta as u64) << 1 };
            while v >= 0x20 {
                out.push((((0x20 | (v & 0x1F)) + 63) as u8) as char);
                v >>= 5;
            }
            out.push(((v + 63) as u8) as char);
        }
        prev_lat = cur_lat;
        prev_lon = cur_lon;
    }
    out
}

#[test]
fn packed_rtree_fits_under_500kb_for_10000_vn_cams_and_queries_in_0ms() {
    let records: Vec<SpeedCamRecord> = (0..10_000u32)
        .map(|i| {
            let lat = 10.0 + ((i % 100) as f64) * 0.012;
            let lon = 105.0 + ((i / 100) as f64) * 0.012;
            cam(i + 1, lat, lon, ((i % 4) + 1) as u8, 50, ((i * 37) % 360) as u16, 0)
        })
        .collect();
    let tree = StaticRTree::build(records);
    assert_eq!(tree.len(), 10_000);

    let bytes = tree.to_bytes().unwrap();
    assert!(
        bytes.len() <= MAX_PACK_BYTES,
        "10k VN speedcam pack {}B exceeded 500KB budget",
        bytes.len()
    );

    let loaded = StaticRTree::from_bytes(&bytes).unwrap();
    assert_eq!(loaded.len(), 10_000);

    let start = Instant::now();
    let hits = loaded.query_bbox(10_495_000, 105_595_000, 10_525_000, 105_625_000);
    let elapsed_us = start.elapsed().as_micros();
    assert!(!hits.is_empty());
    assert!(elapsed_us < 10_000, "R-Tree bbox query too slow: {elapsed_us}us");

    // Corrupt checksum / bad magic / oversized pack rejected cleanly.
    let mut bad = bytes.clone();
    *bad.last_mut().unwrap() ^= 0xFF;
    assert!(matches!(StaticRTree::from_bytes(&bad), Err(SpeedCamError::CorruptPack(_))));
    assert!(matches!(StaticRTree::from_bytes(b"NOPE"), Err(SpeedCamError::CorruptPack(_))));
    assert!(matches!(
        StaticRTree::from_bytes(&vec![0u8; MAX_PACK_BYTES + 1]),
        Err(SpeedCamError::CorruptPack(_))
    ));
}

#[test]
fn three_layer_false_positive_filter_and_instant_personal_pin_merge() {
    // Rider heading East (90 deg) at (10.7700, 106.7000) -> ~150m East is lon + 0.00137.
    let recs = vec![
        // Wrong heading (270 deg opposite lane) -> suppressed by Layer 2.
        cam(1, 10.7700, 106.7013, 2, 50, 270, 0),
        // Wrong vertical level (ground z=0 while rider on overpass z=1) -> suppressed by Layer 3.
        cam(2, 10.7700, 106.7014, 1, 60, 90, 0),
        // Parallel frontage road 45m north -> suppressed by Layer 2 corridor <= 20m.
        cam(3, 10.77041, 106.7013, 1, 50, 90, 1),
        // Valid matching camera on overpass z=1, 160m ahead, heading 95 deg.
        cam(4, 10.7700, 106.70146, 2, 50, 95, 1),
    ];
    let mut engine = SpeedCamEngine::new(StaticRTree::build(recs));

    assert_eq!(SpeedCamEngine::dynamic_warn_radius_m(10.0), 200.0);
    assert_eq!(SpeedCamEngine::dynamic_warn_radius_m(25.0), 300.0);

    let hit = engine
        .query_nearest_alert(&RiderQuery {
            lat: 10.7700,
            lon: 106.7000,
            heading_deg: 90,
            speed_mps: 12.0,
            road_level_z: 1,
        })
        .expect("valid overpass camera must match");
    assert_eq!(hit.id, 4);
    assert_eq!(hit.cam_type, 2);
    assert!(!hit.is_personal);

    // Personal Pin added by user on QL20 takes effect IMMEDIATELY for that user.
    let pin_id = engine
        .add_personal_pin(PersonalPinInput {
            lat: 10.7700,
            lon: 106.7009, // ~98m ahead (closer than cam #4)
            cam_type: 1,
            speed_limit_kph: Some(60),
            heading_deg: Some(90),
        })
        .unwrap();
    assert_eq!(engine.personal_pin_count(), 1);

    let pin_hit = engine
        .query_nearest_alert(&RiderQuery {
            lat: 10.7700,
            lon: 106.7000,
            heading_deg: 90,
            speed_mps: 12.0,
            road_level_z: 0,
        })
        .expect("personal pin must trigger immediately");
    assert_eq!(pin_hit.id, pin_id);
    assert!(pin_hit.is_personal);
    assert_eq!(pin_hit.speed_limit_kph, 60);

    // Invalid pin rejected.
    assert!(engine
        .add_personal_pin(PersonalPinInput {
            lat: 99.0,
            lon: 106.7,
            cam_type: 1,
            speed_limit_kph: None,
            heading_deg: None,
        })
        .is_err());
}

#[test]
fn offline_route_regulations_check_p131b_p131c_and_peak_hours_in_vn_time() {
    // 2026-12-18 07:30:00+07:00 (UTC 2026-12-18 00:30:00) -> even day (18), morning peak!
    let even_peak_epoch: i64 = 1_797_553_800;
    let dt_even = vn_local_datetime(even_peak_epoch);
    assert_eq!((dt_even.year, dt_even.month, dt_even.day, dt_even.hour, dt_even.minute), (2026, 12, 18, 7, 30));

    // +1 day + 5 hours -> 2026-12-19 12:30:00+07:00 -> odd day (19), off-peak!
    let odd_offpeak_epoch = even_peak_epoch + 86_400 + 5 * 3_600;
    let dt_odd = vn_local_datetime(odd_offpeak_epoch);
    assert_eq!((dt_odd.day, dt_odd.hour), (19, 12));

    let poly = encode_poly6_local(&[(21.0285, 105.8542), (21.0295, 105.8510)]);
    let rules = vec![
        RegulationRule {
            code: "P131B_ODD_BAN".into(),
            severity: 2,
            summary_vi: "Cấm đỗ xe ngày lẻ theo biển P.131b".into(),
            lat: 21.0290,
            lon: 105.8526,
            radius_m: 150.0,
            kind: RegulationZoneKind::OddDayParkingBanP131b,
        },
        RegulationRule {
            code: "P131C_EVEN_BAN".into(),
            severity: 2,
            summary_vi: "Cấm đỗ xe ngày chẵn theo biển P.131c".into(),
            lat: 21.0290,
            lon: 105.8526,
            radius_m: 150.0,
            kind: RegulationZoneKind::EvenDayParkingBanP131c,
        },
        RegulationRule {
            code: "PEAK_HOUR_CAR_BAN".into(),
            severity: 3,
            summary_vi: "Cấm ô tô khung giờ cao điểm sáng 06:00-09:00".into(),
            lat: 21.0290,
            lon: 105.8526,
            radius_m: 150.0,
            kind: RegulationZoneKind::PeakHourCarBan(TimeWindowMinutes {
                start_min: 6 * 60,
                end_min: 9 * 60,
            }),
        },
    ];

    let (even_notices, even_flags) = check_route_regulations(&poly, even_peak_epoch, &rules);
    assert_eq!(even_notices.len(), 3);
    assert!(!even_notices.iter().find(|n| n.code == "P131B_ODD_BAN").unwrap().active_now);
    assert!(even_notices.iter().find(|n| n.code == "P131C_EVEN_BAN").unwrap().active_now);
    assert!(even_notices.iter().find(|n| n.code == "PEAK_HOUR_CAR_BAN").unwrap().active_now);
    assert_eq!(even_flags & ZONE_FLAG_ODD_EVEN_BAN, ZONE_FLAG_ODD_EVEN_BAN);
    assert_eq!(even_flags & ZONE_FLAG_PEAK_HOUR_BAN, ZONE_FLAG_PEAK_HOUR_BAN);

    let (odd_notices, odd_flags) = check_route_regulations(&poly, odd_offpeak_epoch, &rules);
    assert!(odd_notices.iter().find(|n| n.code == "P131B_ODD_BAN").unwrap().active_now);
    assert!(!odd_notices.iter().find(|n| n.code == "P131C_EVEN_BAN").unwrap().active_now);
    assert!(!odd_notices.iter().find(|n| n.code == "PEAK_HOUR_CAR_BAN").unwrap().active_now);
    assert_eq!(odd_flags & ZONE_FLAG_ODD_EVEN_BAN, ZONE_FLAG_ODD_EVEN_BAN);
    assert_eq!(odd_flags & ZONE_FLAG_PEAK_HOUR_BAN, 0);
}

#[test]
fn r3_negative_guards_for_rtree_behind_cam_priority_and_overnight_windows() {
    // Empty R-Tree round-trips; header count overflow u32::MAX rejected with 0 OOM.
    let empty_bytes = StaticRTree::build(vec![]).to_bytes().unwrap();
    let empty_loaded = StaticRTree::from_bytes(&empty_bytes).unwrap();
    assert!(empty_loaded.is_empty());
    assert!(empty_loaded.query_bbox(0, 0, 10, 10).is_empty());
    let mut bomb = vec![b'N', b'V', b'S', b'C', 1, 0, 16, 0];
    bomb.extend_from_slice(&u32::MAX.to_le_bytes());
    bomb.extend_from_slice(&0u32.to_le_bytes());
    assert!(matches!(StaticRTree::from_bytes(&bomb), Err(SpeedCamError::CorruptPack(_))));

    // Camera BEHIND rider ignored; within 30m band RedLightCam(2) wins over SpeedCam(1).
    let recs = vec![
        cam(10, 10.7700, 106.6990, 1, 50, 90, 0),  // 110m West (behind rider heading East)
        cam(11, 10.7700, 106.7010, 1, 50, 90, 0),  // 109m ahead SpeedCam
        cam(12, 10.7700, 106.70115, 2, 50, 90, 0), // 125m ahead RedLightCam (within 30m band!)
    ];
    let mut engine = SpeedCamEngine::new(StaticRTree::build(recs));
    let hit = engine
        .query_nearest_alert(&RiderQuery { lat: 10.7700, lon: 106.7000, heading_deg: 90, speed_mps: 12.0, road_level_z: 0 })
        .unwrap();
    assert_eq!(hit.id, 12);
    // Bidirectional personal pin (heading_deg = None) triggers from opposite heading 270.
    engine.add_personal_pin(PersonalPinInput { lat: 10.7700, lon: 106.6992, cam_type: 4, speed_limit_kph: None, heading_deg: None }).unwrap();
    let back_hit = engine
        .query_nearest_alert(&RiderQuery { lat: 10.7700, lon: 106.7000, heading_deg: 270, speed_mps: 10.0, road_level_z: 0 })
        .unwrap();
    assert_eq!(back_hit.cam_type, 4);
    assert!(engine.query_nearest_alert(&RiderQuery { lat: f64::NAN, lon: 106.7, heading_deg: 90, speed_mps: 10.0, road_level_z: 0 }).is_none());

    // Overnight window 22:00-05:00 + leap day 2024-02-29 + malformed polyline6 safe.
    let overnight = TimeWindowMinutes { start_min: 22 * 60, end_min: 5 * 60 };
    assert!(overnight.contains(23 * 60 + 30));
    assert!(overnight.contains(2 * 60));
    assert!(!overnight.contains(12 * 60));
    let leap = vn_local_datetime(1_709_164_800); // 2024-02-29 07:00+07:00
    assert_eq!((leap.year, leap.month, leap.day, leap.hour), (2024, 2, 29, 7));
    assert_eq!(check_route_regulations("!!!", leap.year as i64, &[]), (vec![], 0));

    // R3 Code Review regressions:
    // 1. Default SpeedCamEngine must NOT issue personal pin ID 0 (must use 0x8000_0001+).
    let mut def_eng = SpeedCamEngine::default();
    let pid = def_eng.add_personal_pin(PersonalPinInput { lat: 10.77, lon: 106.70, cam_type: 1, speed_limit_kph: Some(50), heading_deg: Some(10) }).unwrap();
    assert!(pid >= 0x8000_0001);
    // Heading wrap 350 deg <-> 10 deg (delta = 20 deg <= 35 deg) must match.
    let wrap_hit = def_eng.query_nearest_alert(&RiderQuery { lat: 10.7690, lon: 106.7000, heading_deg: 350, speed_mps: 10.0, road_level_z: 0 });
    assert!(wrap_hit.is_some());

    // 2. 30m tie-band selection MUST be order-independent & anchored to min_dist_m.
    let c_pol = cam(20, 10.7700, 106.70073, 4, 50, 90, 0); // ~80m PoliceZone
    let c_spd = cam(21, 10.7700, 106.70091, 1, 50, 90, 0); // ~100m SpeedCam (within 80+30=110m)
    let c_red = cam(22, 10.7700, 106.70114, 2, 50, 90, 0); // ~125m RedLightCam (> 80+30=110m!)
    let q = RiderQuery { lat: 10.7700, lon: 106.7000, heading_deg: 90, speed_mps: 12.0, road_level_z: 0 };
    let h_a = SpeedCamEngine::new(StaticRTree::build(vec![c_pol, c_spd, c_red])).query_nearest_alert(&q).unwrap();
    let h_b = SpeedCamEngine::new(StaticRTree::build(vec![c_spd, c_red, c_pol])).query_nearest_alert(&q).unwrap();
    assert_eq!(h_a.id, 21);
    assert_eq!(h_b.id, 21);

    // 3. Duplicate rule.code (morning + afternoon peak) merges active_now instead of dropping active afternoon window!
    let poly = encode_poly6_local(&[(21.0285, 105.8542), (21.0295, 105.8510)]);
    let dup_rules = vec![
        RegulationRule {
            code: "PEAK_CAR_BAN".into(), severity: 2, summary_vi: "Cấm ô tô giờ cao điểm".into(),
            lat: 21.0290, lon: 105.8526, radius_m: 150.0,
            kind: RegulationZoneKind::PeakHourCarBan(TimeWindowMinutes { start_min: 6 * 60, end_min: 9 * 60 }),
        },
        RegulationRule {
            code: "PEAK_CAR_BAN".into(), severity: 3, summary_vi: "Cấm ô tô giờ cao điểm".into(),
            lat: 21.0290, lon: 105.8526, radius_m: 150.0,
            kind: RegulationZoneKind::PeakHourCarBan(TimeWindowMinutes { start_min: 16 * 60, end_min: 20 * 60 }),
        },
    ];
    let afternoon_peak = 1_797_553_800 + 10 * 3_600; // 17:30+07:00
    let (notices, zf) = check_route_regulations(&poly, afternoon_peak, &dup_rules);
    assert_eq!(notices.len(), 1);
    assert!(notices[0].active_now);
    assert_eq!(notices[0].severity, 3);
    assert_eq!(zf & ZONE_FLAG_PEAK_HOUR_BAN, ZONE_FLAG_PEAK_HOUR_BAN);
    assert_eq!(check_route_regulations("_\u{007f}a", afternoon_peak, &dup_rules), (vec![], 0));

    // 4. UTC -> UTC+7 midnight rollover (2026-12-18 17:30 UTC == 2026-12-19 00:30+07:00).
    let rollover = vn_local_datetime(1_797_615_000);
    assert_eq!((rollover.year, rollover.month, rollover.day, rollover.hour, rollover.minute), (2026, 12, 19, 0, 30));

    // 5. Oversized pack (> 500KB: 26,000 records) rejected by to_bytes.
    let too_many: Vec<SpeedCamRecord> = (0..26_000u32)
        .map(|i| cam(i + 1, 10.0, 106.0, 1, 50, 0, 0))
        .collect();
    assert!(matches!(StaticRTree::build(too_many).to_bytes(), Err(SpeedCamError::CorruptPack(_))));
}
