//! `M02` Vietnam Navigation Engine: Pure RAM Trip FSM, Anti-ZigZag Ranker,
//! 3-Tier Anti-442 & Online->Offline `< 200 ms` fallback, Share Link & VN query normalizer.

pub mod fallback;
pub mod ranker;
pub mod share_link;
pub mod trip_fsm;

use thiserror::Error;

pub use fallback::{HybridPlanOutcome, HybridRouter, ProviderQuery, RouteProvider};
pub use ranker::{rank_candidates, route_zigzag_score};
pub use share_link::{normalize_vn_query, parse_share_link};
pub use trip_fsm::{
    EventBurstDebouncer, PureRamTripFsm, RerouteHint, TripProgressUpdate, WatchEventEffect,
    ARRIVAL_DWELL_MS, ARRIVAL_MAX_SPEED_KPH, ARRIVAL_RADIUS_M, MIN_EVENT_BURST_DEBOUNCE_MS,
    OFF_ROUTE_DIST_M, OFF_ROUTE_DWELL_MS, REROUTE_HEADING_TOLERANCE_DEG,
};

pub const MANEUVER_ARRIVE: u8 = 14;
pub const MANEUVER_WALK_LAST_MILE: u8 = 15;
const EARTH_RADIUS_M: f64 = 6_371_000.0;

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum NavError {
    #[error("route has no valid path (442)")]
    RouteNoPath,
    #[error("network server error (5xx)")]
    NetServerError,
    #[error("network rate limited (429)")]
    NetRateLimited,
    #[error("network request timed out")]
    NetTimeout,
    #[error("network TLS or HTTP transport error")]
    NetTlsOrHttpError,
    #[error("offline navigation pack is corrupt")]
    OfflinePackCorrupt,
}

impl NavError {
    pub fn is_network_fallback_eligible(&self) -> bool {
        matches!(
            self,
            Self::NetServerError
                | Self::NetRateLimited
                | Self::NetTimeout
                | Self::NetTlsOrHttpError
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TravelMode {
    Motorcycle,
    Car,
    Walk,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TripState {
    Idle,
    Routing,
    Navigating,
    Arrived,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GeoPoint {
    pub lat: f64,
    pub lon: f64,
}

impl GeoPoint {
    pub fn is_valid(&self) -> bool {
        self.lat.is_finite()
            && self.lon.is_finite()
            && (-90.0..=90.0).contains(&self.lat)
            && (-180.0..=180.0).contains(&self.lon)
    }

    pub fn haversine_m(&self, other: &Self) -> f64 {
        if !self.is_valid() || !other.is_valid() {
            return 0.0;
        }
        let dlat = (other.lat - self.lat).to_radians();
        let dlon = (other.lon - self.lon).to_radians();
        let lat1 = self.lat.to_radians();
        let lat2 = other.lat.to_radians();
        let a = ((dlat * 0.5).sin().powi(2)
            + lat1.cos() * lat2.cos() * (dlon * 0.5).sin().powi(2))
        .clamp(0.0, 1.0);
        2.0 * EARTH_RADIUS_M * a.sqrt().atan2((1.0 - a).sqrt())
    }

    pub fn bearing_deg(&self, other: &Self) -> f64 {
        if !self.is_valid() || !other.is_valid() {
            return 0.0;
        }
        let lat1 = self.lat.to_radians();
        let lat2 = other.lat.to_radians();
        let dlon = (other.lon - self.lon).to_radians();
        let y = dlon.sin() * lat2.cos();
        let x = lat1.cos() * lat2.sin() - lat1.sin() * lat2.cos() * dlon.cos();
        (y.atan2(x).to_degrees() + 360.0) % 360.0
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct RouteStep {
    pub maneuver_id: u8,
    pub roundabout_exit: u8,
    pub distance_m: u32,
    pub street_name: String,
    pub location: GeoPoint,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RouteRequest {
    pub origin: GeoPoint,
    pub destination: GeoPoint,
    pub via_points: Vec<GeoPoint>,
    pub mode: TravelMode,
    pub prefer_main_roads: bool,
    pub heading_deg: Option<u16>,
    pub allow_offline_fallback: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RouteCandidate {
    pub index: u32,
    pub distance_m: u32,
    pub duration_s: u32,
    pub polyline6: String,
    pub steps: Vec<RouteStep>,
    pub has_last_mile_walk: bool,
    pub last_mile_walk_m: u16,
    pub used_offline_engine: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RoutePlanResult {
    pub candidates: Vec<RouteCandidate>,
    pub served_offline: bool,
}

fn decode_varint(bytes: &[u8], idx: &mut usize) -> Result<i64, NavError> {
    let mut result: u64 = 0;
    let mut shift: u32 = 0;
    loop {
        if *idx >= bytes.len() || shift >= 60 {
            return Err(NavError::RouteNoPath);
        }
        let b = bytes[*idx];
        *idx += 1;
        if !(63..=126).contains(&b) {
            return Err(NavError::RouteNoPath);
        }
        let chunk = (b - 63) as u64;
        result |= (chunk & 0x1F) << shift;
        shift += 5;
        if chunk < 0x20 {
            break;
        }
    }
    let signed = if (result & 1) != 0 {
        !((result >> 1) as i64)
    } else {
        (result >> 1) as i64
    };
    Ok(signed)
}

pub fn decode_polyline6(encoded: &str) -> Result<Vec<GeoPoint>, NavError> {
    let bytes = encoded.as_bytes();
    let mut idx = 0;
    let (mut lat, mut lon) = (0i64, 0i64);
    let mut out = Vec::new();
    while idx < bytes.len() {
        lat = lat
            .checked_add(decode_varint(bytes, &mut idx)?)
            .ok_or(NavError::RouteNoPath)?;
        lon = lon
            .checked_add(decode_varint(bytes, &mut idx)?)
            .ok_or(NavError::RouteNoPath)?;
        let pt = GeoPoint {
            lat: (lat as f64) * 1e-6,
            lon: (lon as f64) * 1e-6,
        };
        if !pt.is_valid() {
            return Err(NavError::RouteNoPath);
        }
        out.push(pt);
    }
    Ok(out)
}

fn encode_varint(delta: i64, out: &mut String) {
    let mut v = if delta < 0 {
        !((delta as u64) << 1)
    } else {
        (delta as u64) << 1
    };
    while v >= 0x20 {
        out.push((((0x20 | (v & 0x1F)) + 63) as u8) as char);
        v >>= 5;
    }
    out.push(((v + 63) as u8) as char);
}

pub fn encode_polyline6(points: &[GeoPoint]) -> String {
    let mut out = String::new();
    let (mut prev_lat, mut prev_lon) = (0i64, 0i64);
    for pt in points {
        if !pt.is_valid() {
            continue;
        }
        let cur_lat = (pt.lat * 1e6).round() as i64;
        let cur_lon = (pt.lon * 1e6).round() as i64;
        encode_varint(cur_lat - prev_lat, &mut out);
        encode_varint(cur_lon - prev_lon, &mut out);
        prev_lat = cur_lat;
        prev_lon = cur_lon;
    }
    out
}
