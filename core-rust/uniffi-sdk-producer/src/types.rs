//! Frozen UniFFI enum and dictionary types matching `contracts/uniffi/navi_core.udl`
//! and bidirectional conversions with `M02..M07` crates.

use std::fmt;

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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TxPriority {
    P0Critical,
    P1LatestTelemetry,
    P2PreemptibleMap,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HapticPreset {
    Off,
    Full,
    DriverFocus,
    SpeedCamOnly,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GeoPoint {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UwpFrame {
    pub msg_type: u8,
    pub seq: u8,
    pub flags: u8,
    pub payload: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TxPacket {
    pub priority: TxPriority,
    pub seq: u8,
    pub wire_bytes: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SessionConfig {
    pub api_base_url: String,
    pub device_token: String,
    pub device_profile_json: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WatchAction {
    pub trip_id: u16,
    pub event_type: u8,
    pub param1: u16,
    pub param2: u16,
    pub watch_bat_pct: u8,
    pub rssi_neg: u8,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RegulationNotice {
    pub code: String,
    pub severity: u8,
    pub summary_vi: String,
    pub active_now: bool,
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
    pub regulations: Vec<RegulationNotice>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RoutePlanResult {
    pub candidates: Vec<RouteCandidate>,
    pub served_offline: bool,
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

#[derive(Debug, Clone, PartialEq)]
pub struct TripSnapshot {
    pub state: TripState,
    pub trip_id: u16,
    pub snapped_lat: f64,
    pub snapped_lon: f64,
    pub heading_deg: u16,
    pub speed_kph_x10: u16,
    pub speed_limit_kph: u8,
    pub speed_limit_verified: bool,
    pub cam_type: u8,
    pub cam_dist_m: u16,
    pub zone_flags: u8,
    pub maneuver_id: u8,
    pub maneuver_dist_m: u32,
    pub eta_min: u16,
    pub total_rem_hm: u16,
    pub street_name: String,
    pub watch_detached: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallAlertInput {
    pub call_id: u16,
    pub app_id: u8,
    pub caller_name: String,
    pub is_ringing: bool,
    pub is_ended: bool,
    pub is_video_call: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HapticSettings {
    pub preset: HapticPreset,
    pub master_enabled: bool,
    pub turns_enabled: bool,
    pub speedcam_enabled: bool,
    pub overspeed_enabled: bool,
    pub calls_enabled: bool,
    pub strength_level: u8,
    pub cooldown_s: u8,
}

#[derive(Clone, PartialEq, Eq)]
pub struct BleV2Step2Verification {
    pub matched: bool,
    pub matched_candidate_idx: Option<u32>,
    pub session_enc_key: Option<Vec<u8>>,
    pub session_dec_key: Option<Vec<u8>>,
}

impl fmt::Debug for BleV2Step2Verification {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("BleV2Step2Verification")
            .field("matched", &self.matched)
            .field("matched_candidate_idx", &self.matched_candidate_idx)
            .field(
                "session_enc_key",
                &self.session_enc_key.as_ref().map(|_| "[REDACTED]"),
            )
            .field(
                "session_dec_key",
                &self.session_dec_key.as_ref().map(|_| "[REDACTED]"),
            )
            .finish()
    }
}

impl From<TravelMode> for nav_engine::TravelMode {
    fn from(m: TravelMode) -> Self {
        match m {
            TravelMode::Motorcycle => Self::Motorcycle,
            TravelMode::Car => Self::Car,
            TravelMode::Walk => Self::Walk,
        }
    }
}

impl From<nav_engine::TripState> for TripState {
    fn from(s: nav_engine::TripState) -> Self {
        match s {
            nav_engine::TripState::Idle => Self::Idle,
            nav_engine::TripState::Routing => Self::Routing,
            nav_engine::TripState::Navigating => Self::Navigating,
            nav_engine::TripState::Arrived => Self::Arrived,
        }
    }
}

impl From<uwp_codec_scheduler::TxPriority> for TxPriority {
    fn from(p: uwp_codec_scheduler::TxPriority) -> Self {
        match p {
            uwp_codec_scheduler::TxPriority::P0Critical => Self::P0Critical,
            uwp_codec_scheduler::TxPriority::P1LatestTelemetry => Self::P1LatestTelemetry,
            uwp_codec_scheduler::TxPriority::P2PreemptibleMap => Self::P2PreemptibleMap,
        }
    }
}

impl From<uwp_codec_scheduler::TxPacket> for TxPacket {
    fn from(pkt: uwp_codec_scheduler::TxPacket) -> Self {
        Self {
            priority: pkt.priority.into(),
            seq: pkt.seq,
            wire_bytes: pkt.wire_bytes,
        }
    }
}

impl From<HapticPreset> for uwp_codec_scheduler::HapticPreset {
    fn from(p: HapticPreset) -> Self {
        match p {
            HapticPreset::Off => Self::Off,
            HapticPreset::Full => Self::Full,
            HapticPreset::DriverFocus => Self::DriverFocus,
            HapticPreset::SpeedCamOnly => Self::SpeedCamOnly,
        }
    }
}

impl From<HapticSettings> for uwp_codec_scheduler::HapticSettings {
    fn from(h: HapticSettings) -> Self {
        Self {
            preset: h.preset.into(),
            master_enabled: h.master_enabled,
            turns_enabled: h.turns_enabled,
            speedcam_enabled: h.speedcam_enabled,
            overspeed_enabled: h.overspeed_enabled,
            calls_enabled: h.calls_enabled,
            strength_level: h.strength_level,
            cooldown_s: h.cooldown_s,
        }
    }
}

impl From<GeoPoint> for nav_engine::GeoPoint {
    fn from(p: GeoPoint) -> Self {
        Self {
            lat: p.lat,
            lon: p.lon,
        }
    }
}

impl From<nav_engine::GeoPoint> for GeoPoint {
    fn from(p: nav_engine::GeoPoint) -> Self {
        Self {
            lat: p.lat,
            lon: p.lon,
        }
    }
}

impl From<nav_engine::RouteStep> for RouteStep {
    fn from(s: nav_engine::RouteStep) -> Self {
        Self {
            maneuver_id: s.maneuver_id,
            roundabout_exit: s.roundabout_exit,
            distance_m: s.distance_m,
            street_name: s.street_name,
            location: s.location.into(),
        }
    }
}

impl From<RouteRequest> for nav_engine::RouteRequest {
    fn from(r: RouteRequest) -> Self {
        Self {
            origin: r.origin.into(),
            destination: r.destination.into(),
            via_points: r.via_points.into_iter().map(Into::into).collect(),
            mode: r.mode.into(),
            prefer_main_roads: r.prefer_main_roads,
            heading_deg: r.heading_deg,
            allow_offline_fallback: r.allow_offline_fallback,
        }
    }
}

impl From<speedcam_engine::RegulationNotice> for RegulationNotice {
    fn from(n: speedcam_engine::RegulationNotice) -> Self {
        Self {
            code: n.code,
            severity: n.severity,
            summary_vi: n.summary_vi,
            active_now: n.active_now,
        }
    }
}

impl From<PersonalPinInput> for speedcam_engine::PersonalPinInput {
    fn from(p: PersonalPinInput) -> Self {
        Self {
            lat: p.lat,
            lon: p.lon,
            cam_type: p.cam_type,
            speed_limit_kph: p.speed_limit_kph,
            heading_deg: p.heading_deg,
        }
    }
}

impl From<SensorSample> for gnss_fusion::SensorSample {
    fn from(s: SensorSample) -> Self {
        Self {
            timestamp_ms: s.timestamp_ms,
            lat: s.lat,
            lon: s.lon,
            accuracy_m: s.accuracy_m,
            doppler_speed_mps: s.doppler_speed_mps,
            bearing_deg: s.bearing_deg,
            accel_var: s.accel_var,
            gyro_norm: s.gyro_norm,
            pressure_hpa: s.pressure_hpa,
        }
    }
}

impl From<ble_v2_cleanroom::BleV2Step2Verification> for BleV2Step2Verification {
    fn from(v: ble_v2_cleanroom::BleV2Step2Verification) -> Self {
        Self {
            matched: v.matched,
            matched_candidate_idx: v.matched_candidate_idx,
            session_enc_key: v.session_enc_key,
            session_dec_key: v.session_dec_key,
        }
    }
}
