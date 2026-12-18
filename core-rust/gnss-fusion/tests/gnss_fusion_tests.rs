//! TDD unit & property tests for `M03 gnss-fusion`: rotation-invariant ZUPT,
//! Barometer overpass/tunnel classifier, Doppler display modes & Dual-Stream `10Hz / 1Hz`.

use gnss_fusion::{
    compute_rotation_invariant_accel_var, vec3_norm, BaroLevelClassifier, GnssFusionEngine,
    SensorSample, SpeedDisplayMode, ZuptDetector,
};

fn rotate_so3(v: [f32; 3], yaw: f32, pitch: f32, roll: f32) -> [f32; 3] {
    let (cy, sy) = (yaw.cos(), yaw.sin());
    let (cp, sp) = (pitch.cos(), pitch.sin());
    let (cr, sr) = (roll.cos(), roll.sin());
    let x1 = cy * v[0] - sy * v[1];
    let y1 = sy * v[0] + cy * v[1];
    let z1 = v[2];
    let x2 = cp * x1 + sp * z1;
    let y2 = y1;
    let z2 = -sp * x1 + cp * z1;
    [x2, cr * y2 - sr * z2, sr * y2 + cr * z2]
}

fn sample(ts: u64, spd: f32, av: Option<f32>, gn: Option<f32>, p: Option<f32>, acc: f32) -> SensorSample {
    SensorSample {
        timestamp_ms: ts,
        lat: 10.7701,
        lon: 106.7042,
        accuracy_m: acc,
        doppler_speed_mps: Some(spd),
        bearing_deg: Some(90.0),
        accel_var: av,
        gyro_norm: gn,
        pressure_hpa: p,
    }
}

#[test]
fn zupt_property_is_strictly_invariant_under_arbitrary_3d_phone_rotations() {
    let raw_accel = [
        [0.02, -0.01, 9.81],
        [-0.01, 0.03, 9.80],
        [0.01, 0.00, 9.82],
        [0.00, -0.02, 9.81],
    ];
    let raw_gyro = [0.012, -0.008, 0.005];
    let base_var = compute_rotation_invariant_accel_var(&raw_accel);
    let base_gn = vec3_norm(raw_gyro);

    for i in 0..12 {
        let angle = (i as f32) * 0.53;
        let rotated: Vec<[f32; 3]> = raw_accel
            .iter()
            .map(|&v| rotate_so3(v, angle, angle * 0.7, angle * 1.3))
            .collect();
        let rot_var = compute_rotation_invariant_accel_var(&rotated);
        let rot_gn = vec3_norm(rotate_so3(raw_gyro, angle, angle * 0.7, angle * 1.3));
        assert!((rot_var - base_var).abs() < 1e-4, "accel_var drifted under SO(3) rotation");
        assert!((rot_gn - base_gn).abs() < 1e-5, "gyro_norm drifted under SO(3) rotation");

        let mut zupt = ZuptDetector::new();
        assert!(zupt.is_stationary(Some(rot_var), Some(rot_gn), 0.35));
        assert!(!zupt.is_stationary(Some(rot_var), Some(rot_gn), 2.5));
    }

    // Missing or NaN IMU never falsely clamps moving vehicle to 0 km/h.
    let mut zupt = ZuptDetector::new();
    assert!(!zupt.is_stationary(None, Some(0.01), 0.3));
    assert!(!zupt.is_stationary(Some(f32::NAN), Some(0.01), 0.3));
}

#[test]
fn barometer_classifies_saigon_overpass_and_thu_thiem_tunnel() {
    let mut baro = BaroLevelClassifier::new();
    // Establish ground baseline ~1012.2 hPa.
    let g0 = baro.update(Some(1012.2), 6.0);
    assert_eq!(g0.road_level_z, 0);
    assert!(!g0.in_tunnel);

    // Saigon Bridge overpass: pressure drops -0.6 hPa (~+5m) -> level +1.
    let ov = baro.update(Some(1011.6), 6.0);
    assert_eq!(ov.road_level_z, 1);
    assert!(!ov.in_tunnel);

    // Thu Thiem tunnel: pressure rises +1.2 hPa (~-10m) & accuracy degrades to 85m -> level -1, in_tunnel.
    let tun = baro.update(Some(1013.4), 85.0);
    assert_eq!(tun.road_level_z, -1);
    assert!(tun.in_tunnel);

    // Exit back to Mai Chi Tho ground 1012.2 hPa -> returns cleanly to level 0.
    let g1 = baro.update(Some(1012.2), 7.0);
    assert_eq!(g1.road_level_z, 0);
    assert!(!g1.in_tunnel);
}

#[test]
fn dual_stream_emits_10hz_ui_and_1hz_watch_with_zupt_and_ece_r39_mode() {
    let mut engine = GnssFusionEngine::new(SpeedDisplayMode::TrueGps);

    // Tick 0ms: emits both UI and Watch fix at 10 m/s = 36.0 km/h.
    let out0 = engine.push_sample(&sample(1_000, 10.0, Some(0.3), Some(0.1), Some(1012.2), 6.0)).unwrap();
    assert!((out0.ui_fix.speed_kph - 36.0).abs() < 0.05);
    assert_eq!(out0.watch_fix.unwrap().speed_kph_x10, 360);

    // 100ms later (10 Hz UI update, steady speed): UI updates, Watch throttled (< 1000ms).
    let out1 = engine.push_sample(&sample(1_100, 10.1, Some(0.3), Some(0.1), Some(1012.2), 6.0)).unwrap();
    assert!((out1.ui_fix.speed_kph - 36.36).abs() < 0.1);
    assert!(out1.watch_fix.is_none());

    // Extrapolate UI smoothly at +200ms (bounded).
    let ext = engine.extrapolate_ui(1_300).unwrap();
    assert!(ext.lon > out1.ui_fix.lon);

    // 1000ms later: Watch emits 1 Hz fix cleanly.
    let out2 = engine.push_sample(&sample(2_000, 10.0, Some(0.3), Some(0.1), Some(1012.2), 6.0)).unwrap();
    assert_eq!(out2.watch_fix.unwrap().speed_kph_x10, 360);

    // Red-light stop: ZUPT locks speed instantaneously to 0.0 km/h and notifies watch immediately.
    let stop = engine.push_sample(&sample(2_300, 0.35, Some(0.01), Some(0.01), Some(1012.2), 12.0)).unwrap();
    assert!(stop.ui_fix.zupt_locked);
    assert_eq!(stop.ui_fix.speed_kph, 0.0);
    assert_eq!(stop.watch_fix.unwrap().speed_kph_x10, 0);
    assert_eq!(engine.zupt_clamped_count(), 1);

    // ECE R39 +5% display mode adds 5% when moving (10 m/s -> 37.8 km/h).
    engine.set_speed_mode(SpeedDisplayMode::EceR39Plus5Pct);
    let ece = engine.push_sample(&sample(4_000, 10.0, Some(0.3), Some(0.1), Some(1012.2), 6.0)).unwrap();
    assert!((ece.ui_fix.speed_kph - 37.8).abs() < 0.1);
    assert_eq!(ece.watch_fix.unwrap().speed_kph_x10, 378);
}

#[test]
fn r3_negative_guards_for_nan_spikes_hysteresis_and_weather_drift() {
    assert!(compute_rotation_invariant_accel_var(&[]).is_nan());
    assert!(compute_rotation_invariant_accel_var(&[[0.0, 0.0, 9.81]]).is_nan());
    assert!(compute_rotation_invariant_accel_var(&[[f32::NAN, 0.0, 9.81], [0.0, 0.0, 9.81]]).is_nan());

    let mut engine = GnssFusionEngine::new(SpeedDisplayMode::TrueGps);
    let mut bad = sample(1_000, 10.0, None, None, None, 5.0);
    bad.lat = f64::NAN;
    assert!(engine.push_sample(&bad).is_none());

    // Unphysical 500 m/s Doppler spike clamped safely; frozen UI extrapolation when ZUPT locked.
    let spike = engine.push_sample(&sample(1_000, 500.0, Some(0.3), Some(0.1), None, 5.0)).unwrap();
    assert!(spike.ui_fix.speed_kph <= 325.0);
    let stop = engine.push_sample(&sample(2_000, 0.2, Some(0.01), Some(0.01), None, 5.0)).unwrap();
    let ext_stop = engine.extrapolate_ui(2_500).unwrap();
    assert_eq!(ext_stop.lat, stop.ui_fix.lat);
    assert_eq!(ext_stop.lon, stop.ui_fix.lon);

    // Barometer rejects invalid/NaN readings and tracks slow 4h weather drift (-0.80 hPa) without false level change.
    let mut baro = BaroLevelClassifier::new();
    assert_eq!(baro.update(Some(f32::NAN), 5.0).road_level_z, 0);
    assert_eq!(baro.update(Some(1500.0), 5.0).road_level_z, 0);
    assert_eq!(baro.update(Some(1012.0), 6.0).road_level_z, 0);
    for i in 1..=240 {
        let p = 1012.0 - (i as f32) * 0.0033; // -0.79 hPa slow storm drop over 4h
        assert_eq!(baro.update(Some(p), 6.0).road_level_z, 0);
    }

    // R3 Code Review regressions:
    // 1. Missing pressure_hpa (None) while in tunnel/overpass MUST preserve road_level_z & in_tunnel.
    let mut b2 = BaroLevelClassifier::new();
    b2.update(Some(1012.2), 6.0);
    let in_tun = b2.update(Some(1013.4), 85.0);
    assert_eq!(in_tun.road_level_z, -1);
    assert!(in_tun.in_tunnel);
    let missing_baro = b2.update(None, 85.0);
    assert_eq!(missing_baro.road_level_z, -1);
    assert!(missing_baro.in_tunnel);

    // 2. Non-monotonic timestamp_ms rejected cleanly; heading wrap 359.8/-0.2 & ZUPT heading hold.
    let mut e2 = GnssFusionEngine::new(SpeedDisplayMode::EceR39Plus5Pct);
    let mut s_wrap = sample(5_000, 10.0, Some(0.3), Some(0.1), Some(1012.2), 6.0);
    s_wrap.bearing_deg = Some(359.8);
    let f_wrap = e2.push_sample(&s_wrap).unwrap();
    assert_eq!(f_wrap.ui_fix.heading_deg, 0);
    assert!(e2.push_sample(&sample(4_000, 2.0, Some(0.01), Some(0.01), Some(1013.4), 85.0)).is_none());
    // Extrapolation uses true physical speed (10 m/s), not +5% display speed (10.5 m/s).
    let ext = e2.extrapolate_ui(6_000).unwrap();
    let dlat_m = (ext.lat - f_wrap.ui_fix.lat) * 111_320.0;
    assert!((dlat_m - 10.0).abs() < 0.2, "extrapolation must use true speed, got {dlat_m}m");
}
