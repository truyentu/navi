//! `M06` Map Packer: Douglas-Peucker Int8 `0x03` Vector frames (`200-600 B`),
//! Partial Viewport 4/16-color indexed PNG `0x04` (`<= 2.5 KB`), and Long-Straight Freeze `> 800m`.

pub mod bitmap;
pub mod geometry;
pub mod png;
pub mod vector;

use thiserror::Error;
use uwp_codec_scheduler::{DeviceProfile, TransportEncoding, UwpError};

pub use bitmap::{pack_micro_bitmap, DEFAULT_MAX_PNG_BYTES};
pub use png::{crc32_ieee, encode_indexed_png, validate_png_header, IndexedColorDepth};
pub use vector::{
    decode_polyline6, douglas_peucker, pack_vector_frame, pack_vector_frame_simple,
    simplify_to_max_points, GeoSegment, LatLon,
};

pub const ECO_UNFREEZE_DIST_M: u32 = 500;

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum MapPackError {
    #[error("invalid map packer input: {0}")]
    InvalidInput(String),
    #[error("render tier {actual} unsupported (expected {expected})")]
    UnsupportedRenderTier {
        expected: &'static str,
        actual: &'static str,
    },
    #[error("payload size {actual}B exceeds maximum {max}B")]
    PayloadTooLarge { actual: usize, max: usize },
    #[error("invalid PNG data: {0}")]
    InvalidPng(String),
    #[error("UWP codec error: {0}")]
    Uwp(#[from] UwpError),
}

/// Long-Straight Freeze hysteresis controller (`> freeze_m` pauses map TX -> `0 B/s`; `< 500m` resumes).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LongStraightFreezePolicy {
    freeze_m: u32,
    unfreeze_m: u32,
    frozen: bool,
}

impl LongStraightFreezePolicy {
    pub fn from_profile(profile: &DeviceProfile) -> Self {
        let freeze_m = profile.effective_long_straight_freeze_m();
        Self {
            freeze_m,
            unfreeze_m: ECO_UNFREEZE_DIST_M.min(freeze_m),
            frozen: false,
        }
    }

    pub fn update(&mut self, maneuver_dist_m: u32) -> bool {
        if !self.frozen && maneuver_dist_m > self.freeze_m {
            self.frozen = true;
        } else if self.frozen && maneuver_dist_m < self.unfreeze_m {
            self.frozen = false;
        }
        self.frozen
    }

    pub fn is_frozen(&self) -> bool {
        self.frozen
    }

    pub fn reset(&mut self) {
        self.frozen = false;
    }
}

pub fn should_freeze_map(profile: &DeviceProfile, maneuver_dist_m: u32) -> bool {
    maneuver_dist_m > profile.effective_long_straight_freeze_m()
}

pub(crate) fn max_raw_wire_bytes(profile: &DeviceProfile) -> usize {
    let max_msg = profile.transport.max_msg_bytes as usize;
    match profile.effective_encoding() {
        TransportEncoding::RawBinary => max_msg,
        TransportEncoding::Base64Wrap => {
            let cap = profile
                .transport
                .base64_max_chars
                .map(|v| v as usize)
                .unwrap_or(max_msg);
            (cap / 4).saturating_mul(3)
        }
        TransportEncoding::FlatInt32Array => (max_msg / 4).saturating_sub(1).saturating_mul(4),
    }
}
