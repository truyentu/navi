//! Frozen 17-variant `NaviError` enum matching `contracts/uniffi/navi_core.udl`
//! and conversions from `M02..M07` domain errors.

use ble_v2_cleanroom::BleError;
use map_packer::MapPackError;
use nav_engine::NavError;
use speedcam_engine::SpeedCamError;
use thiserror::Error;
use uwp_codec_scheduler::UwpError;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
pub enum NaviError {
    #[error("ROUTE_NO_PATH")]
    RouteNoPath,
    #[error("NET_SERVER_ERROR")]
    NetServerError,
    #[error("NET_RATE_LIMITED")]
    NetRateLimited,
    #[error("NET_TIMEOUT")]
    NetTimeout,
    #[error("NET_TLS_OR_HTTP_ERROR")]
    NetTlsOrHttpError,
    #[error("BLE_AUTH_KEY_REJECTED")]
    BleAuthKeyRejected,
    #[error("BLE_AUTH_KEY_MASKED")]
    BleAuthKeyMasked,
    #[error("BLE_SESSION_HELD_BY_COMPANION")]
    BleSessionHeldByCompanion,
    #[error("BLE_QUEUE_FULL")]
    BleQueueFull,
    #[error("BLE_INSTALL_PREPARE_TIMEOUT")]
    BleInstallPrepareTimeout,
    #[error("WATCH_APP_OUTDATED")]
    WatchAppOutdated,
    #[error("WATCH_MAP_RENDER_ERROR")]
    WatchMapRenderError,
    #[error("INVALID_UWP_FRAME")]
    InvalidUwpFrame,
    #[error("INVALID_DEVICE_PROFILE")]
    InvalidDeviceProfile,
    #[error("INVALID_BLE_INPUT")]
    InvalidBleInput,
    #[error("OFFLINE_PACK_CORRUPT")]
    OfflinePackCorrupt,
    #[error("AUTH_SESSION_EXPIRED")]
    AuthSessionExpired,
}

impl From<UwpError> for NaviError {
    fn from(err: UwpError) -> Self {
        match err {
            UwpError::InvalidDeviceProfile(_) => Self::InvalidDeviceProfile,
            UwpError::WatchAppOutdated { .. } => Self::WatchAppOutdated,
            UwpError::QueueFull { .. } => Self::BleQueueFull,
            UwpError::UnsupportedPacketForProfile { .. } => Self::WatchMapRenderError,
            UwpError::Truncated { .. }
            | UwpError::Overflow { .. }
            | UwpError::LengthMismatch { .. }
            | UwpError::BadMagic { .. }
            | UwpError::InvalidMsgType(_)
            | UwpError::BadCrc8 { .. }
            | UwpError::InvalidUtf8 { .. }
            | UwpError::OutOfRange { .. }
            | UwpError::TransportMtuExceeded { .. } => Self::InvalidUwpFrame,
        }
    }
}

impl From<NavError> for NaviError {
    fn from(err: NavError) -> Self {
        match err {
            NavError::RouteNoPath => Self::RouteNoPath,
            NavError::NetServerError => Self::NetServerError,
            NavError::NetRateLimited => Self::NetRateLimited,
            NavError::NetTimeout => Self::NetTimeout,
            NavError::NetTlsOrHttpError => Self::NetTlsOrHttpError,
            NavError::OfflinePackCorrupt => Self::OfflinePackCorrupt,
        }
    }
}

impl From<MapPackError> for NaviError {
    fn from(err: MapPackError) -> Self {
        match err {
            MapPackError::UnsupportedRenderTier { .. }
            | MapPackError::PayloadTooLarge { .. }
            | MapPackError::InvalidPng(_) => Self::WatchMapRenderError,
            MapPackError::InvalidInput(_) => Self::InvalidUwpFrame,
            MapPackError::Uwp(u) => u.into(),
        }
    }
}

impl From<BleError> for NaviError {
    fn from(err: BleError) -> Self {
        match err {
            BleError::AuthKeyRejected | BleError::SessionNotAuthenticated => {
                Self::BleAuthKeyRejected
            }
            BleError::AuthKeyMasked => Self::BleAuthKeyMasked,
            BleError::InvalidBleInput(_)
            | BleError::CryptoError(_)
            | BleError::CapabilityForbidden(_)
            | BleError::InvalidMassFrame(_) => Self::InvalidBleInput,
        }
    }
}

impl From<SpeedCamError> for NaviError {
    fn from(err: SpeedCamError) -> Self {
        match err {
            SpeedCamError::CorruptPack(_) | SpeedCamError::InvalidPin(_) => {
                Self::OfflinePackCorrupt
            }
        }
    }
}
