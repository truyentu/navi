//! UWP-NAV v1 wire codec, immutable DeviceProfile validator, Haptic Matrix,
//! and 3-Tier Latest-Only Single-In-Flight TX scheduler (`M05`).

pub mod codec;
pub mod haptic;
pub mod packets;
pub mod profile;
mod profile_validate;
pub mod scheduler;

use thiserror::Error;

pub use codec::{
    crc8_ccitt, decode_packet, decode_raw_frame, decode_semver_u32, encode_packet,
    encode_raw_frame, encode_semver_u32, truncate_utf8,
};
pub use haptic::{
    HapticCode, HapticController, HapticPreset, HapticRequest, HapticSettings, MIN_COOLDOWN_S,
};
pub use packets::{
    call_flags, cap_flags, nav_flags, watch_events, zone_flags, CallAlertPacket,
    DeviceCapabilitiesPacket, MicroBitmapChunkPacket, NavTelemetryPacket, RawUwpFrame, SideSegment,
    UwpPacket, VectorPoi, VectorPoint, VectorPolylineFramePacket, WatchEventPacket, FIXED_01_BYTES,
    FIXED_05_BYTES, MAX_02_BYTES, MAX_02_STREET_BYTES, MAX_03_BYTES, MAX_03_POIS, MAX_03_ROUTE_PTS,
    MAX_03_SIDE_SEGS, MAX_04_BYTES, MAX_04_CHUNK_BYTES, MAX_06_BYTES, MAX_06_CALLER_BYTES,
    MIN_02_BYTES, MIN_03_BYTES, MIN_04_BYTES, MIN_06_BYTES, MSG_CALL_ALERT,
    MSG_DEVICE_CAPABILITIES, MSG_MICRO_BITMAP, MSG_NAV_TELEMETRY, MSG_VECTOR_POLYLINE,
    MSG_WATCH_EVENT, UWP_MAGIC_V1,
};
pub use profile::{
    Archetype, DeviceProfile, DeviceQuirks, HapticConfig, HapticDriver, Platform, PowerConfig,
    RenderConfig, RenderTier, SleepMode, TransportConfig, TransportEncoding, Vendor,
};
pub use scheduler::{
    SchedulerActivity, SchedulerStats, TxPacket, TxPriority, TxScheduler, DEFAULT_P0_CAPACITY,
};

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum UwpError {
    #[error("truncated frame: expected at least {expected_min}B, got {actual}B")]
    Truncated { expected_min: usize, actual: usize },

    #[error("overflow frame for msg_type 0x{msg_type:02X}: {actual}B > {max_bytes}B")]
    Overflow {
        msg_type: u8,
        max_bytes: usize,
        actual: usize,
    },

    #[error("length mismatch for msg_type 0x{msg_type:02X}: expected {expected}B, got {actual}B")]
    LengthMismatch {
        msg_type: u8,
        expected: usize,
        actual: usize,
    },

    #[error("bad magic byte: expected 0x{expected:02X}, got 0x{actual:02X}")]
    BadMagic { expected: u8, actual: u8 },

    #[error("invalid msg_type: 0x{0:02X}")]
    InvalidMsgType(u8),

    #[error("bad crc8: expected 0x{expected:02X}, got 0x{actual:02X}")]
    BadCrc8 { expected: u8, actual: u8 },

    #[error("invalid utf8 in field {field}")]
    InvalidUtf8 { field: &'static str },

    #[error("out of range {field}: {detail}")]
    OutOfRange { field: &'static str, detail: String },

    #[error("invalid device profile: {0}")]
    InvalidDeviceProfile(String),

    #[error("packet 0x{msg_type:02X} unsupported for render tier {render_tier}")]
    UnsupportedPacketForProfile {
        msg_type: u8,
        render_tier: &'static str,
    },

    #[error("transport MTU exceeded: wire={wire_bytes}B, encoded={encoded_len} > limit={limit}")]
    TransportMtuExceeded {
        wire_bytes: usize,
        encoded_len: usize,
        limit: usize,
    },

    #[error("TX P0 queue full (capacity {capacity})")]
    QueueFull { capacity: usize },

    #[error("watch app version {watch_ver} is below required {min_required}")]
    WatchAppOutdated {
        watch_ver: String,
        min_required: String,
    },
}
