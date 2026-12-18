//! Immutable Watch DeviceProfile data model and capability accessors.

use serde::{Deserialize, Serialize};

use crate::haptic::MIN_COOLDOWN_S;
use crate::packets::{cap_flags, UwpPacket, MSG_MICRO_BITMAP, MSG_VECTOR_POLYLINE};
use crate::profile_validate::{bad_profile, parse_semver, reject_json_nulls, validate_profile};
use crate::UwpError;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Vendor {
    XiaomiVela,
    HuaweiLite,
    HuaweiFull,
    AmazfitZeppos,
    GarminCiq,
    Wearos,
}

impl Vendor {
    pub fn wire_id(self) -> u8 {
        match self {
            Self::XiaomiVela => 1,
            Self::AmazfitZeppos => 2,
            Self::HuaweiLite => 3,
            Self::HuaweiFull => 4,
            Self::GarminCiq => 5,
            Self::Wearos => 6,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Archetype {
    Round,
    Rect,
    RectNarrow,
    Capsule,
    LandscapeMount,
}

impl Archetype {
    pub fn form_factor_id(self) -> u8 {
        match self {
            Self::Round => 0,
            Self::Rect | Self::RectNarrow | Self::LandscapeMount => 1,
            Self::Capsule => 2,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Platform {
    Ios,
    Android,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum TransportEncoding {
    RawBinary,
    Base64Wrap,
    FlatInt32Array,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum RenderTier {
    TextOnly,
    VectorCanvas,
    MicroBitmapPartial,
}

impl RenderTier {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::TextOnly => "TEXT_ONLY",
            Self::VectorCanvas => "VECTOR_CANVAS",
            Self::MicroBitmapPartial => "MICRO_BITMAP_PARTIAL",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SleepMode {
    AlwaysOn,
    AutoEco,
    DimSleep,
    TrueBlackOled,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum HapticDriver {
    HwSequence,
    SettimeoutEmulation,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TransportConfig {
    pub max_msg_bytes: u16,
    pub ble_chunk_bytes: Option<u16>,
    pub force_unlock_ms: u16,
    pub ack_window: Option<u8>,
    pub encoding: Option<TransportEncoding>,
    pub base64_max_chars: Option<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RenderConfig {
    pub tier: RenderTier,
    pub partial_viewport_portrait: Option<[u16; 2]>,
    pub partial_viewport_landscape: Option<[u16; 2]>,
    pub max_png_bytes: Option<u16>,
    pub long_straight_freeze_m: Option<u16>,
    pub active_map_refresh_s: Option<u8>,
    pub max_vector_pts: Option<u8>,
    pub vector_refresh_hz: Option<u8>,
    pub supports_landscape_mount: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PowerConfig {
    pub default_sleep_mode: SleepMode,
    pub keep_screen_on: bool,
    pub accel_wake_interval_ms: Option<u16>,
    pub zepp_drop_wrist_duration_ms: Option<u32>,
    pub backlight_timeout_s: Option<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HapticConfig {
    pub driver: HapticDriver,
    pub cooldown_s: Option<u8>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DeviceQuirks {
    pub single_ble_session_conflict_mifitness: Option<bool>,
    pub cn_fw_ascii_fallback_opt: Option<bool>,
    pub ios_ble_v2_supported: Option<bool>,
    pub has_gyro: Option<bool>,
    pub screen_window: Option<String>,
    pub zepp_device_source: Option<u32>,
    pub garmin_low_mem: Option<bool>,
    pub huawei_lite_es5_only: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DeviceProfile {
    pub model_id: String,
    pub vendor: Vendor,
    pub archetype: Archetype,
    pub resolution: [u16; 2],
    pub corner_radius_px: u16,
    pub dpr: Option<f32>,
    pub ram_budget_kb: Option<u32>,
    pub supported_platforms: Option<Vec<Platform>>,
    pub min_map_app_ver: String,
    pub artifact_target: Option<String>,
    pub pinned_rpk_sha256: Option<String>,
    pub pinned_artifact_sha256: Option<String>,
    pub transport: TransportConfig,
    pub render: RenderConfig,
    pub power: PowerConfig,
    pub haptic: HapticConfig,
    pub quirks: DeviceQuirks,
}

impl DeviceProfile {
    pub fn from_json(raw: &str) -> Result<Self, UwpError> {
        let value: serde_json::Value =
            serde_json::from_str(raw).map_err(|e| bad_profile(format!("json parse: {e}")))?;
        reject_json_nulls(&value)?;
        let profile: Self =
            serde_json::from_value(value).map_err(|e| bad_profile(format!("json decode: {e}")))?;
        profile.validate()?;
        Ok(profile)
    }

    pub fn validate(&self) -> Result<(), UwpError> {
        validate_profile(self)
    }

    pub fn effective_haptic_cooldown_s(&self) -> u8 {
        self.haptic
            .cooldown_s
            .unwrap_or(MIN_COOLDOWN_S)
            .max(MIN_COOLDOWN_S)
    }

    pub fn effective_encoding(&self) -> TransportEncoding {
        self.transport.encoding.unwrap_or(TransportEncoding::RawBinary)
    }

    pub fn effective_long_straight_freeze_m(&self) -> u32 {
        self.render.long_straight_freeze_m.unwrap_or(800) as u32
    }

    pub fn check_transport_fit(&self, raw_wire_len: usize) -> Result<(), UwpError> {
        let max_msg = self.transport.max_msg_bytes as usize;
        let (encoded_len, limit) = match self.effective_encoding() {
            TransportEncoding::RawBinary => (raw_wire_len, max_msg),
            TransportEncoding::Base64Wrap => {
                let b64_len = raw_wire_len.div_ceil(3).saturating_mul(4);
                let cap = self
                    .transport
                    .base64_max_chars
                    .map(|v| v as usize)
                    .unwrap_or(max_msg);
                (b64_len, cap)
            }
            TransportEncoding::FlatInt32Array => (
                1usize
                    .saturating_add(raw_wire_len.div_ceil(4))
                    .saturating_mul(4),
                max_msg,
            ),
        };
        if encoded_len > limit {
            return Err(UwpError::TransportMtuExceeded {
                wire_bytes: raw_wire_len,
                encoded_len,
                limit,
            });
        }
        Ok(())
    }

    pub fn check_packet_supported(&self, msg_type: u8) -> Result<(), UwpError> {
        match (msg_type, self.render.tier) {
            (MSG_MICRO_BITMAP, RenderTier::MicroBitmapPartial)
            | (MSG_VECTOR_POLYLINE, RenderTier::VectorCanvas) => Ok(()),
            (MSG_MICRO_BITMAP, tier) | (MSG_VECTOR_POLYLINE, tier) => {
                Err(UwpError::UnsupportedPacketForProfile {
                    msg_type,
                    render_tier: tier.as_str(),
                })
            }
            _ => Ok(()),
        }
    }

    pub fn check_packet_limits(&self, pkt: &UwpPacket) -> Result<(), UwpError> {
        self.check_packet_supported(pkt.msg_type())?;
        if let UwpPacket::VectorPolylineFrame(vec_pkt) = pkt {
            if let Some(max_pts) = self.render.max_vector_pts {
                if vec_pkt.route_pts.len() > max_pts as usize {
                    return Err(UwpError::OutOfRange {
                        field: "max_vector_pts",
                        detail: format!(
                            "{} exceeds profile max_vector_pts {max_pts}",
                            vec_pkt.route_pts.len()
                        ),
                    });
                }
            }
        }
        Ok(())
    }

    pub fn check_watch_app_version(&self, watch_app_ver: u32) -> Result<(), UwpError> {
        let (maj, min, pat) = (
            watch_app_ver >> 16,
            (watch_app_ver >> 8) & 0xFF,
            watch_app_ver & 0xFF,
        );
        let min_req = parse_semver(&self.min_map_app_ver)
            .ok_or_else(|| bad_profile(format!("invalid min_map_app_ver '{}'", self.min_map_app_ver)))?;
        if (maj, min, pat) < min_req {
            return Err(UwpError::WatchAppOutdated {
                watch_ver: format!("{maj}.{min}.{pat}"),
                min_required: self.min_map_app_ver.clone(),
            });
        }
        Ok(())
    }

    pub fn capabilities_flags(&self) -> u16 {
        let mut flags =
            cap_flags::VN_UTF8_NATIVE | cap_flags::BI_DIR_ACTION | cap_flags::AOD_SAFE_WAKE;
        match self.render.tier {
            RenderTier::VectorCanvas => flags |= cap_flags::VECTOR_CANVAS,
            RenderTier::MicroBitmapPartial => flags |= cap_flags::MICRO_BITMAP,
            RenderTier::TextOnly => {}
        }
        if self.haptic.driver == HapticDriver::HwSequence {
            flags |= cap_flags::HW_HAPTIC_SEQ;
        }
        if self.power.keep_screen_on {
            flags |= cap_flags::KEEP_SCREEN_ON;
        }
        if self.render.supports_landscape_mount.unwrap_or(false)
            || self.render.partial_viewport_landscape.is_some()
        {
            flags |= cap_flags::LANDSCAPE_MOUNT;
        }
        flags
    }
}
