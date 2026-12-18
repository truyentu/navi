//! `M04` Local SpeedCam & Decree 168 Regulation Engine (`< 500 KB` R-Tree, `0 ms`,
//! 3-layer false-positive filter, Personal Pin instant merge, Odd/Even `P.131b/c` & peak hours).

pub mod regulations;
pub mod rtree;

use thiserror::Error;

pub use regulations::{
    check_route_regulations, vn_local_datetime, RegulationNotice, RegulationRule,
    RegulationZoneKind, TimeWindowMinutes, VnDateTime, ZONE_FLAG_NO_LEFT_TURN,
    ZONE_FLAG_NO_OVERTAKING, ZONE_FLAG_NO_RIGHT_TURN, ZONE_FLAG_ODD_EVEN_BAN,
    ZONE_FLAG_PEAK_HOUR_BAN, ZONE_FLAG_RESIDENTIAL,
};
pub use rtree::{SpeedCamRecord, StaticRTree, MAX_PACK_BYTES, PACK_MAGIC, PACK_VERSION};

pub const MIN_WARN_DIST_M: f64 = 200.0;
pub const MAX_WARN_DIST_M: f64 = 800.0;
pub const WARN_TIME_HORIZON_S: f64 = 12.0;
pub const MAX_HEADING_DELTA_DEG: f64 = 35.0;
pub const MAX_CORRIDOR_OFFSET_M: f64 = 20.0;
const METERS_PER_DEG_LAT: f64 = 111_320.0;
const PERSONAL_PIN_ID_BASE: u32 = 0x8000_0001;
const PRIORITY_TIE_BAND_M: f64 = 30.0;

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum SpeedCamError {
    #[error("corrupt or oversized speedcam pack: {0}")]
    CorruptPack(String),
    #[error("invalid personal pin input: {0}")]
    InvalidPin(String),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PersonalPinInput {
    pub lat: f64,
    pub lon: f64,
    pub cam_type: u8,
    pub speed_limit_kph: Option<u8>,
    pub heading_deg: Option<u16>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RiderQuery {
    pub lat: f64,
    pub lon: f64,
    pub heading_deg: u16,
    pub speed_mps: f32,
    pub road_level_z: i8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CamAlertMatch {
    pub id: u32,
    pub cam_type: u8,
    pub dist_m: u16,
    pub speed_limit_kph: u8,
    pub verified: bool,
    pub is_personal: bool,
}

#[derive(Debug, Clone)]
pub struct SpeedCamEngine {
    rtree: StaticRTree,
    personal_pins: Vec<SpeedCamRecord>,
    next_personal_id: u32,
}

impl Default for SpeedCamEngine {
    fn default() -> Self {
        Self::new(StaticRTree::default())
    }
}

fn heading_delta_deg(a: u16, b: u16) -> f64 {
    let diff = ((a % 360) as i32 - (b % 360) as i32).abs();
    diff.min(360 - diff) as f64
}

fn decree168_rank(cam_type: u8) -> u8 {
    match cam_type {
        2 => 0, // RedLightCam (highest priority)
        1 => 1, // SpeedCam
        3 => 2, // NoTurnOrLaneCam
        4 => 3, // PoliceZone
        _ => 4,
    }
}

impl SpeedCamEngine {
    pub fn new(rtree: StaticRTree) -> Self {
        Self {
            rtree,
            personal_pins: Vec::new(),
            next_personal_id: PERSONAL_PIN_ID_BASE,
        }
    }

    pub fn from_pack_bytes(raw: &[u8]) -> Result<Self, SpeedCamError> {
        Ok(Self::new(StaticRTree::from_bytes(raw)?))
    }

    pub fn add_personal_pin(&mut self, pin: PersonalPinInput) -> Result<u32, SpeedCamError> {
        if !pin.lat.is_finite()
            || !pin.lon.is_finite()
            || !(-90.0..=90.0).contains(&pin.lat)
            || !(-180.0..=180.0).contains(&pin.lon)
        {
            return Err(SpeedCamError::InvalidPin("coordinate out of bounds".into()));
        }
        if !(1..=4).contains(&pin.cam_type) {
            return Err(SpeedCamError::InvalidPin(format!("invalid cam_type {}", pin.cam_type)));
        }
        if let Some(hdg) = pin.heading_deg {
            if hdg >= 360 {
                return Err(SpeedCamError::InvalidPin(format!("invalid heading_deg {hdg}")));
            }
        }
        let id = self.next_personal_id;
        self.next_personal_id = self.next_personal_id.saturating_add(1);
        self.personal_pins.push(SpeedCamRecord {
            id,
            lat_e6: (pin.lat * 1e6).round() as i32,
            lon_e6: (pin.lon * 1e6).round() as i32,
            cam_type: pin.cam_type,
            speed_limit_kph: pin.speed_limit_kph.unwrap_or(0),
            heading_deg: pin.heading_deg.unwrap_or(0),
            road_level_z: 0,
            verified: true,
            bidirectional: pin.heading_deg.is_none(),
            is_personal: true,
        });
        Ok(id)
    }

    pub fn personal_pin_count(&self) -> usize {
        self.personal_pins.len()
    }

    pub fn dynamic_warn_radius_m(speed_mps: f32) -> f64 {
        if !speed_mps.is_finite() || speed_mps <= 0.0 {
            return MIN_WARN_DIST_M;
        }
        ((speed_mps as f64) * WARN_TIME_HORIZON_S).clamp(MIN_WARN_DIST_M, MAX_WARN_DIST_M)
    }

    /// 3-Layer False-Positive Filter with deterministic, order-independent priority selection:
    /// 1) Dynamic ahead radius `max(200m, v * 12s)`;
    /// 2) Heading alignment `<= +-35 deg` & lateral corridor `<= 20m`;
    /// 3) Barometer vertical level separation (`road_level_z`).
    pub fn query_nearest_alert(&self, rider: &RiderQuery) -> Option<CamAlertMatch> {
        if !rider.lat.is_finite()
            || !rider.lon.is_finite()
            || !(-90.0..=90.0).contains(&rider.lat)
            || !(-180.0..=180.0).contains(&rider.lon)
        {
            return None;
        }
        let warn_r = Self::dynamic_warn_radius_m(rider.speed_mps);
        let cos_lat = rider.lat.to_radians().cos().abs().max(0.05);
        let dlat_e6 = ((warn_r / METERS_PER_DEG_LAT) * 1e6).ceil() as i32 + 50;
        let dlon_e6 = ((warn_r / (METERS_PER_DEG_LAT * cos_lat)) * 1e6).ceil() as i32 + 50;
        let r_lat_e6 = (rider.lat * 1e6).round() as i32;
        let r_lon_e6 = (rider.lon * 1e6).round() as i32;

        let mut candidates = self.rtree.query_bbox(
            r_lat_e6.saturating_sub(dlat_e6),
            r_lon_e6.saturating_sub(dlon_e6),
            r_lat_e6.saturating_add(dlat_e6),
            r_lon_e6.saturating_add(dlon_e6),
        );
        candidates.extend_from_slice(&self.personal_pins);

        let hdg_rad = ((rider.heading_deg % 360) as f64).to_radians();
        let (sin_h, cos_h) = (hdg_rad.sin(), hdg_rad.cos());

        let mut matched: Vec<(f64, SpeedCamRecord)> = Vec::new();
        for rec in candidates {
            if rec.road_level_z != rider.road_level_z {
                continue;
            }
            if !rec.bidirectional
                && heading_delta_deg(rider.heading_deg, rec.heading_deg) > MAX_HEADING_DELTA_DEG
            {
                continue;
            }
            let cam_lat = (rec.lat_e6 as f64) * 1e-6;
            let cam_lon = (rec.lon_e6 as f64) * 1e-6;
            let dlon_deg = ((cam_lon - rider.lon) + 540.0).rem_euclid(360.0) - 180.0;
            let north_m = (cam_lat - rider.lat) * METERS_PER_DEG_LAT;
            let east_m = dlon_deg * METERS_PER_DEG_LAT * cos_lat;
            let along_m = east_m * sin_h + north_m * cos_h;
            let cross_m = (east_m * cos_h - north_m * sin_h).abs();
            let dist_m = east_m.hypot(north_m);

            if along_m < 0.0 || dist_m > warn_r || cross_m > MAX_CORRIDOR_OFFSET_M {
                continue;
            }
            matched.push((dist_m, rec));
        }

        let min_dist_m = matched
            .iter()
            .map(|(d, _)| *d)
            .min_by(f64::total_cmp)?;
        let band_limit = min_dist_m + PRIORITY_TIE_BAND_M;

        let (dist_m, rec) = matched
            .into_iter()
            .filter(|(d, _)| *d <= band_limit)
            .min_by(|(da, a), (db, b)| {
                decree168_rank(a.cam_type)
                    .cmp(&decree168_rank(b.cam_type))
                    .then_with(|| da.total_cmp(db))
                    .then_with(|| a.id.cmp(&b.id))
            })?;

        Some(CamAlertMatch {
            id: rec.id,
            cam_type: rec.cam_type,
            dist_m: dist_m.round().clamp(0.0, u16::MAX as f64) as u16,
            speed_limit_kph: rec.speed_limit_kph,
            verified: rec.verified,
            is_personal: rec.is_personal,
        })
    }
}
