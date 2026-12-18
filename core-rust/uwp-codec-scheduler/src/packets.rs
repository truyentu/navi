//! UWP-NAV v1 packet types, wire constants, bitflags, and domain validation (`0x01..0x06`).

use crate::UwpError;

pub const UWP_MAGIC_V1: u8 = 0xA1;
pub const MSG_DEVICE_CAPABILITIES: u8 = 0x01;
pub const MSG_NAV_TELEMETRY: u8 = 0x02;
pub const MSG_VECTOR_POLYLINE: u8 = 0x03;
pub const MSG_MICRO_BITMAP: u8 = 0x04;
pub const MSG_WATCH_EVENT: u8 = 0x05;
pub const MSG_CALL_ALERT: u8 = 0x06;

pub const FIXED_01_BYTES: usize = 24;
pub const MIN_02_BYTES: usize = 31;
pub const MAX_02_BYTES: usize = 64;
pub const MAX_02_STREET_BYTES: usize = 33;
pub const MIN_03_BYTES: usize = 14;
pub const MAX_03_BYTES: usize = 600;
pub const MAX_03_ROUTE_PTS: usize = 90;
pub const MAX_03_SIDE_SEGS: usize = 40;
pub const MAX_03_POIS: usize = 6;
pub const MIN_04_BYTES: usize = 14;
pub const MAX_04_CHUNK_BYTES: usize = 680;
pub const MAX_04_BYTES: usize = 12 + MAX_04_CHUNK_BYTES + 1;
pub const FIXED_05_BYTES: usize = 14;
pub const MIN_06_BYTES: usize = 9;
pub const MAX_06_BYTES: usize = 56;
pub const MAX_06_CALLER_BYTES: usize = 47;

pub mod cap_flags {
    pub const VECTOR_CANVAS: u16 = 1 << 0;
    pub const MICRO_BITMAP: u16 = 1 << 1;
    pub const HW_HAPTIC_SEQ: u16 = 1 << 2;
    pub const KEEP_SCREEN_ON: u16 = 1 << 3;
    pub const VN_UTF8_NATIVE: u16 = 1 << 4;
    pub const BI_DIR_ACTION: u16 = 1 << 5;
    pub const AOD_SAFE_WAKE: u16 = 1 << 6;
    pub const LANDSCAPE_MOUNT: u16 = 1 << 7;
}

pub mod nav_flags {
    pub const NAV_ACTIVE: u8 = 1 << 0;
    pub const OFF_ROUTE: u8 = 1 << 1;
    pub const IN_TUNNEL: u8 = 1 << 2;
    pub const ARRIVED: u8 = 1 << 3;
    pub const SPEED_EXCEEDED: u8 = 1 << 4;
    pub const WAKE_SCREEN_NOW: u8 = 1 << 5;
    pub const GPS_WEAK: u8 = 1 << 6;
    pub const SPEED_LIMIT_VERIFIED: u8 = 1 << 7;
}

pub mod zone_flags {
    pub const RESIDENTIAL_ZONE: u8 = 1 << 0;
    pub const NO_LEFT_TURN: u8 = 1 << 1;
    pub const NO_RIGHT_TURN: u8 = 1 << 2;
    pub const NO_OVERTAKING: u8 = 1 << 3;
    pub const ODD_EVEN_PARKING_BAN: u8 = 1 << 4;
    pub const PEAK_HOUR_BAN: u8 = 1 << 5;
    pub const ECO_HUD_MODE: u8 = 1 << 6;
}

pub mod call_flags {
    pub const RINGING_LOOP: u8 = 1 << 0;
    pub const CALL_ENDED_OR_ANSWERED: u8 = 1 << 1;
    pub const IS_VIDEO_CALL: u8 = 1 << 2;
}

pub mod watch_events {
    pub const REPORT_SPEED_CAM: u8 = 1;
    pub const ZOOM_IN: u8 = 2;
    pub const ZOOM_OUT: u8 = 3;
    pub const TOGGLE_HEADING_UP: u8 = 4;
    pub const NEXT_STOP: u8 = 5;
    pub const ACK_BITMAP_CHUNK: u8 = 6;
    pub const PING: u8 = 7;
    pub const STOP_NAV: u8 = 8;
    pub const WATCH_DETACHED: u8 = 9;
    pub const RESYNC_TRIP: u8 = 10;
    pub const MEDIA_PLAY_PAUSE: u8 = 11;
    pub const MEDIA_NEXT: u8 = 12;
    pub const MEDIA_PREV: u8 = 13;
    pub const MEDIA_VOL_UP: u8 = 14;
    pub const MEDIA_VOL_DOWN: u8 = 15;
    pub const TOGGLE_MAP_HUD: u8 = 16;
    pub const MUTE_CALL_ALERT: u8 = 17;
    pub const SWITCH_WATCH_STYLE: u8 = 18;
    pub const MAP_RENDER_ERROR: u8 = 19;
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RawUwpFrame {
    pub msg_type: u8,
    pub seq: u8,
    pub flags: u8,
    pub payload: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceCapabilitiesPacket {
    pub seq: u8,
    pub flags: u8,
    pub vendor_id: u8,
    pub form_factor: u8,
    pub screen_w: u16,
    pub screen_h: u16,
    pub corner_radius_px: u8,
    pub max_app_ram_kb: u16,
    pub max_msg_bytes: u16,
    pub cap_flags: u16,
    pub color_depth_bits: u8,
    pub max_vector_pts: u8,
    pub watch_app_ver: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NavTelemetryPacket {
    pub seq: u8,
    pub flags: u8,
    pub trip_id: u16,
    pub ts_delta_ms: u16,
    pub speed_kph_x10: u16,
    pub speed_limit_kph: u8,
    pub cam_type: u8,
    pub cam_dist_m: u16,
    pub maneuver_id: u8,
    pub roundabout_exit: u8,
    pub maneuver_dist_m: u32,
    pub eta_min: u16,
    pub total_rem_hm: u16,
    pub heading_deg: u16,
    pub haptic_code: u8,
    pub next_maneuver_id: u8,
    pub zone_flags: u8,
    pub street_utf8: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VectorPoint {
    pub x: i8,
    pub y: i8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SideSegment {
    pub x1: i8,
    pub y1: i8,
    pub x2: i8,
    pub y2: i8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VectorPoi {
    pub x: i8,
    pub y: i8,
    pub cam_type: u8,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VectorPolylineFramePacket {
    pub seq: u8,
    pub flags: u8,
    pub scale_cm_per_unit: u16,
    pub origin_dx_m: i16,
    pub origin_dy_m: i16,
    pub route_pts: Vec<VectorPoint>,
    pub side_segs: Vec<SideSegment>,
    pub pois: Vec<VectorPoi>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MicroBitmapChunkPacket {
    pub seq: u8,
    pub flags: u8,
    pub trip_id: u16,
    pub bitmap_id: u8,
    pub chunk_idx: u8,
    pub chunk_total: u8,
    pub width: u8,
    pub height: u8,
    pub fmt: u8,
    pub chunk_data: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WatchEventPacket {
    pub seq: u8,
    pub flags: u8,
    pub trip_id: u16,
    pub event_type: u8,
    pub param1: u16,
    pub param2: u16,
    pub watch_bat_pct: u8,
    pub rssi_neg: u8,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallAlertPacket {
    pub seq: u8,
    pub flags: u8,
    pub call_id: u16,
    pub app_id: u8,
    pub caller_utf8: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UwpPacket {
    DeviceCapabilities(DeviceCapabilitiesPacket),
    NavTelemetry(NavTelemetryPacket),
    VectorPolylineFrame(VectorPolylineFramePacket),
    MicroBitmapChunk(MicroBitmapChunkPacket),
    WatchEvent(WatchEventPacket),
    CallAlert(CallAlertPacket),
}

impl UwpPacket {
    pub fn msg_type(&self) -> u8 {
        match self {
            Self::DeviceCapabilities(_) => MSG_DEVICE_CAPABILITIES,
            Self::NavTelemetry(_) => MSG_NAV_TELEMETRY,
            Self::VectorPolylineFrame(_) => MSG_VECTOR_POLYLINE,
            Self::MicroBitmapChunk(_) => MSG_MICRO_BITMAP,
            Self::WatchEvent(_) => MSG_WATCH_EVENT,
            Self::CallAlert(_) => MSG_CALL_ALERT,
        }
    }

    pub fn seq(&self) -> u8 {
        match self {
            Self::DeviceCapabilities(p) => p.seq,
            Self::NavTelemetry(p) => p.seq,
            Self::VectorPolylineFrame(p) => p.seq,
            Self::MicroBitmapChunk(p) => p.seq,
            Self::WatchEvent(p) => p.seq,
            Self::CallAlert(p) => p.seq,
        }
    }

    pub fn flags(&self) -> u8 {
        match self {
            Self::DeviceCapabilities(p) => p.flags,
            Self::NavTelemetry(p) => p.flags,
            Self::VectorPolylineFrame(p) => p.flags,
            Self::MicroBitmapChunk(p) => p.flags,
            Self::WatchEvent(p) => p.flags,
            Self::CallAlert(p) => p.flags,
        }
    }
}

pub fn msg_len_bounds(msg_type: u8) -> Result<(usize, usize), UwpError> {
    match msg_type {
        MSG_DEVICE_CAPABILITIES => Ok((FIXED_01_BYTES, FIXED_01_BYTES)),
        MSG_NAV_TELEMETRY => Ok((MIN_02_BYTES, MAX_02_BYTES)),
        MSG_VECTOR_POLYLINE => Ok((MIN_03_BYTES, MAX_03_BYTES)),
        MSG_MICRO_BITMAP => Ok((MIN_04_BYTES, MAX_04_BYTES)),
        MSG_WATCH_EVENT => Ok((FIXED_05_BYTES, FIXED_05_BYTES)),
        MSG_CALL_ALERT => Ok((MIN_06_BYTES, MAX_06_BYTES)),
        _ => Err(UwpError::InvalidMsgType(msg_type)),
    }
}

fn check_range<T: PartialOrd + std::fmt::Display>(
    field: &'static str,
    val: T,
    lo: T,
    hi: T,
) -> Result<(), UwpError> {
    if val < lo || val > hi {
        return Err(UwpError::OutOfRange {
            field,
            detail: format!("{val} not in [{lo}, {hi}]"),
        });
    }
    Ok(())
}

fn check_i8_127(field: &'static str, val: i8) -> Result<(), UwpError> {
    if val == i8::MIN {
        return Err(UwpError::OutOfRange {
            field,
            detail: "-128 not in [-127, 127]".into(),
        });
    }
    Ok(())
}

pub fn validate_packet(pkt: &UwpPacket) -> Result<(), UwpError> {
    match pkt {
        UwpPacket::DeviceCapabilities(p) => {
            check_range("vendor_id", p.vendor_id, 1, 6)?;
            check_range("form_factor", p.form_factor, 0, 2)?;
            check_range("screen_w", p.screen_w, 120, 4096)?;
            check_range("screen_h", p.screen_h, 120, 4096)?;
            if !matches!(p.color_depth_bits, 1 | 4 | 16) {
                return Err(UwpError::OutOfRange {
                    field: "color_depth_bits",
                    detail: format!("{} not in {{1, 4, 16}}", p.color_depth_bits),
                });
            }
            check_range("max_vector_pts", p.max_vector_pts as usize, 0, MAX_03_ROUTE_PTS)?;
        }
        UwpPacket::NavTelemetry(p) => {
            check_range("cam_type", p.cam_type, 0, 4)?;
            check_range("maneuver_id", p.maneuver_id, 0, 15)?;
            check_range("roundabout_exit", p.roundabout_exit, 0, 8)?;
            check_range("heading_deg", p.heading_deg, 0, 359)?;
            check_range("haptic_code", p.haptic_code, 0, 10)?;
            check_range("next_maneuver_id", p.next_maneuver_id, 0, 15)?;
            if p.street_utf8.len() > MAX_02_STREET_BYTES {
                return Err(UwpError::Overflow {
                    msg_type: MSG_NAV_TELEMETRY,
                    max_bytes: MAX_02_BYTES,
                    actual: MIN_02_BYTES + p.street_utf8.len(),
                });
            }
        }
        UwpPacket::VectorPolylineFrame(p) => {
            check_range("scale_cm_per_unit", p.scale_cm_per_unit, 1, u16::MAX)?;
            check_range("route_pt_count", p.route_pts.len(), 0, MAX_03_ROUTE_PTS)?;
            check_range("side_seg_count", p.side_segs.len(), 0, MAX_03_SIDE_SEGS)?;
            check_range("poi_count", p.pois.len(), 0, MAX_03_POIS)?;
            for pt in &p.route_pts {
                check_i8_127("route_pt", pt.x)?;
                check_i8_127("route_pt", pt.y)?;
            }
            for seg in &p.side_segs {
                for c in [seg.x1, seg.y1, seg.x2, seg.y2] {
                    check_i8_127("side_seg", c)?;
                }
            }
            for poi in &p.pois {
                check_i8_127("poi", poi.x)?;
                check_i8_127("poi", poi.y)?;
                check_range("poi_type", poi.cam_type, 0, 4)?;
            }
            let total =
                MIN_03_BYTES + 2 * p.route_pts.len() + 4 * p.side_segs.len() + 3 * p.pois.len();
            if total > MAX_03_BYTES {
                return Err(UwpError::Overflow {
                    msg_type: MSG_VECTOR_POLYLINE,
                    max_bytes: MAX_03_BYTES,
                    actual: total,
                });
            }
        }
        UwpPacket::MicroBitmapChunk(p) => {
            check_range("chunk_total", p.chunk_total, 1, u8::MAX)?;
            if p.chunk_idx >= p.chunk_total {
                return Err(UwpError::OutOfRange {
                    field: "chunk_idx",
                    detail: format!("{} >= {}", p.chunk_idx, p.chunk_total),
                });
            }
            check_range("width", p.width, 1, u8::MAX)?;
            check_range("height", p.height, 1, u8::MAX)?;
            check_range("fmt", p.fmt, 1, 3)?;
            if p.chunk_data.is_empty() {
                return Err(UwpError::Truncated {
                    expected_min: MIN_04_BYTES,
                    actual: MIN_04_BYTES - 1,
                });
            }
            if p.chunk_data.len() > MAX_04_CHUNK_BYTES {
                return Err(UwpError::Overflow {
                    msg_type: MSG_MICRO_BITMAP,
                    max_bytes: MAX_04_BYTES,
                    actual: 13 + p.chunk_data.len(),
                });
            }
        }
        UwpPacket::WatchEvent(p) => {
            check_range("event_type", p.event_type, 1, 19)?;
            check_range("watch_bat_pct", p.watch_bat_pct, 0, 100)?;
        }
        UwpPacket::CallAlert(p) => {
            check_range("app_id", p.app_id, 1, 6)?;
            if p.caller_utf8.len() > MAX_06_CALLER_BYTES {
                return Err(UwpError::Overflow {
                    msg_type: MSG_CALL_ALERT,
                    max_bytes: MAX_06_BYTES,
                    actual: MIN_06_BYTES + p.caller_utf8.len(),
                });
            }
        }
    }
    Ok(())
}
