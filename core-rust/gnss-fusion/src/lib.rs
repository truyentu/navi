//! `M03` GNSS Sensor Fusion: Rotation-invariant ZUPT, Barometer level classifier,
//! Doppler speed filtering, and Dual-Stream (`10 Hz` UI / `1 Hz` Watch).

pub mod baro;
pub mod zupt;

pub use baro::{BaroLevelClassifier, BaroState};
pub use zupt::{
    compute_rotation_invariant_accel_var, vec3_norm, ZuptDetector, ZUPT_MAX_ACCEL_VAR,
    ZUPT_MAX_DOPPLER_MPS, ZUPT_MAX_GYRO_NORM,
};

pub const WATCH_STREAM_INTERVAL_MS: u64 = 1_000;
pub const UI_EXTRAPOLATE_MAX_MS: u64 = 1_000;
pub const GPS_WEAK_ACCURACY_M: f32 = 30.0;
const MAX_PHYSICAL_DOPPLER_MPS: f32 = 90.0; // 324 km/h cap against GNSS spikes
const WATCH_IMMEDIATE_SPEED_DELTA_KPH: f32 = 3.0;
const METERS_PER_DEG_LAT: f64 = 111_320.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpeedDisplayMode {
    TrueGps,
    EceR39Plus5Pct,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SensorSample {
    pub timestamp_ms: u64,
    pub lat: f64,
    pub lon: f64,
    pub accuracy_m: f32,
    pub doppler_speed_mps: Option<f32>,
    pub bearing_deg: Option<f32>,
    pub accel_var: Option<f32>,
    pub gyro_norm: Option<f32>,
    pub pressure_hpa: Option<f32>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FusedUiFix {
    pub timestamp_ms: u64,
    pub lat: f64,
    pub lon: f64,
    pub heading_deg: u16,
    pub speed_kph: f32,
    pub zupt_locked: bool,
    pub road_level_z: i8,
    pub in_tunnel: bool,
    pub gps_weak: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FusedWatchFix {
    pub timestamp_ms: u64,
    pub speed_kph_x10: u16,
    pub heading_deg: u16,
    pub zupt_locked: bool,
    pub road_level_z: i8,
    pub in_tunnel: bool,
    pub gps_weak: bool,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FusionOutput {
    pub ui_fix: FusedUiFix,
    pub watch_fix: Option<FusedWatchFix>,
}

#[derive(Debug, Clone)]
pub struct GnssFusionEngine {
    mode: SpeedDisplayMode,
    zupt: ZuptDetector,
    baro: BaroLevelClassifier,
    last_ui_fix: Option<FusedUiFix>,
    last_true_speed_mps: f32,
    last_watch_fix: Option<FusedWatchFix>,
}

impl Default for GnssFusionEngine {
    fn default() -> Self {
        Self::new(SpeedDisplayMode::TrueGps)
    }
}

fn normalize_heading_deg(raw: Option<f32>, fallback: u16) -> u16 {
    match raw {
        Some(b) if b.is_finite() => (b.rem_euclid(360.0).round() as u16) % 360,
        _ => fallback % 360,
    }
}

fn wrap_lon_deg(lon: f64) -> f64 {
    let wrapped = (lon + 180.0).rem_euclid(360.0) - 180.0;
    if wrapped == -180.0 && lon > 0.0 {
        180.0
    } else {
        wrapped
    }
}

impl GnssFusionEngine {
    pub fn new(mode: SpeedDisplayMode) -> Self {
        Self {
            mode,
            zupt: ZuptDetector::new(),
            baro: BaroLevelClassifier::new(),
            last_ui_fix: None,
            last_true_speed_mps: 0.0,
            last_watch_fix: None,
        }
    }

    pub fn set_speed_mode(&mut self, mode: SpeedDisplayMode) {
        self.mode = mode;
    }

    pub fn push_sample(&mut self, sample: &SensorSample) -> Option<FusionOutput> {
        if !sample.lat.is_finite()
            || !sample.lon.is_finite()
            || !(-90.0..=90.0).contains(&sample.lat)
            || !(-180.0..=180.0).contains(&sample.lon)
            || !sample.accuracy_m.is_finite()
            || sample.accuracy_m < 0.0
        {
            return None;
        }
        // Reject out-of-order / non-monotonic timestamps before mutating any state.
        if self
            .last_ui_fix
            .is_some_and(|last| sample.timestamp_ms < last.timestamp_ms)
        {
            return None;
        }

        let raw_doppler = sample
            .doppler_speed_mps
            .filter(|v| v.is_finite() && *v >= 0.0)
            .map(|v| v.min(MAX_PHYSICAL_DOPPLER_MPS))
            .unwrap_or(0.0);

        let zupt_locked = self
            .zupt
            .is_stationary(sample.accel_var, sample.gyro_norm, raw_doppler);
        let true_speed_mps = if zupt_locked { 0.0 } else { raw_doppler };
        let base_kph = true_speed_mps * 3.6;
        let speed_kph = match self.mode {
            SpeedDisplayMode::TrueGps => base_kph,
            SpeedDisplayMode::EceR39Plus5Pct => base_kph * 1.05,
        };

        let baro_state = self.baro.update(sample.pressure_hpa, sample.accuracy_m);
        let heading_deg = match self.last_ui_fix {
            Some(prev) if zupt_locked => prev.heading_deg,
            Some(prev) => normalize_heading_deg(sample.bearing_deg, prev.heading_deg),
            None => normalize_heading_deg(sample.bearing_deg, 0),
        };
        let gps_weak = sample.accuracy_m > GPS_WEAK_ACCURACY_M;

        let ui_fix = FusedUiFix {
            timestamp_ms: sample.timestamp_ms,
            lat: sample.lat,
            lon: sample.lon,
            heading_deg,
            speed_kph,
            zupt_locked,
            road_level_z: baro_state.road_level_z,
            in_tunnel: baro_state.in_tunnel,
            gps_weak,
        };

        let speed_kph_x10 = (speed_kph * 10.0).round().clamp(0.0, u16::MAX as f32) as u16;
        let emit_watch = match self.last_watch_fix {
            None => true,
            Some(prev) => {
                let elapsed_ok = sample.timestamp_ms >= prev.timestamp_ms
                    && (sample.timestamp_ms - prev.timestamp_ms) >= WATCH_STREAM_INTERVAL_MS;
                let state_changed =
                    prev.zupt_locked != zupt_locked || prev.in_tunnel != baro_state.in_tunnel;
                let speed_jump = ((speed_kph_x10 as i32 - prev.speed_kph_x10 as i32).abs() as f32)
                    >= WATCH_IMMEDIATE_SPEED_DELTA_KPH * 10.0;
                elapsed_ok || state_changed || speed_jump
            }
        };

        let watch_fix = if emit_watch {
            let wf = FusedWatchFix {
                timestamp_ms: sample.timestamp_ms,
                speed_kph_x10,
                heading_deg,
                zupt_locked,
                road_level_z: baro_state.road_level_z,
                in_tunnel: baro_state.in_tunnel,
                gps_weak,
            };
            self.last_watch_fix = Some(wf);
            Some(wf)
        } else {
            None
        };

        self.last_ui_fix = Some(ui_fix);
        self.last_true_speed_mps = true_speed_mps;
        Some(FusionOutput { ui_fix, watch_fix })
    }

    /// Smooth `10 Hz` UI puck extrapolation bounded to `<= 1000 ms` using true physical speed.
    pub fn extrapolate_ui(&self, now_ms: u64) -> Option<FusedUiFix> {
        let last = self.last_ui_fix?;
        if now_ms <= last.timestamp_ms || last.zupt_locked || self.last_true_speed_mps <= 0.14 {
            return Some(last);
        }
        let dt_ms = (now_ms - last.timestamp_ms).min(UI_EXTRAPOLATE_MAX_MS);
        let dist_m = (self.last_true_speed_mps as f64) * ((dt_ms as f64) / 1_000.0);
        let rad = (last.heading_deg as f64).to_radians();
        let dlat = (dist_m * rad.cos()) / METERS_PER_DEG_LAT;
        let cos_lat = last.lat.to_radians().cos().abs().max(0.05);
        let dlon = (dist_m * rad.sin()) / (METERS_PER_DEG_LAT * cos_lat);
        Some(FusedUiFix {
            timestamp_ms: now_ms,
            lat: (last.lat + dlat).clamp(-90.0, 90.0),
            lon: wrap_lon_deg(last.lon + dlon),
            ..last
        })
    }

    pub fn zupt_clamped_count(&self) -> u64 {
        self.zupt.clamped_count()
    }
}
