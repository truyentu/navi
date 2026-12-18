//! `M08` UniFFI SDK Producer matching `contracts/uniffi/navi_core.udl` 100%
//! (4 top-level functions + 1 constructor + 24 `NaviCoreSession` methods + 17 `NaviError`).

#[forbid(unsafe_code)]
pub mod error;
#[forbid(unsafe_code)]
mod http_wire;
#[forbid(unsafe_code)]
mod offline_pack;
#[forbid(unsafe_code)]
mod route_progress;
#[forbid(unsafe_code)]
mod routing;
#[forbid(unsafe_code)]
pub mod session;
#[forbid(unsafe_code)]
mod session_io;
#[forbid(unsafe_code)]
mod session_watch_ble;
#[forbid(unsafe_code)]
pub mod types;

use uwp_codec_scheduler::{decode_raw_frame, encode_raw_frame, RawUwpFrame};

pub use error::NaviError;
pub use session::NaviCoreSession;
pub use types::{
    BleV2Step2Verification, CallAlertInput, GeoPoint, HapticPreset, HapticSettings,
    PersonalPinInput, RegulationNotice, RouteCandidate, RoutePlanResult, RouteRequest, RouteStep,
    SensorSample, SessionConfig, TravelMode, TripSnapshot, TripState, TxPacket, TxPriority,
    UwpFrame, WatchAction,
};

#[forbid(unsafe_code)]
pub fn encode_uwp_frame(frame: UwpFrame) -> Result<Vec<u8>, NaviError> {
    let raw = RawUwpFrame {
        msg_type: frame.msg_type,
        seq: frame.seq,
        flags: frame.flags,
        payload: frame.payload,
    };
    Ok(encode_raw_frame(&raw)?)
}

#[forbid(unsafe_code)]
pub fn decode_uwp_frame(raw: Vec<u8>) -> Result<UwpFrame, NaviError> {
    let decoded = decode_raw_frame(&raw)?;
    Ok(UwpFrame {
        msg_type: decoded.msg_type,
        seq: decoded.seq,
        flags: decoded.flags,
        payload: decoded.payload,
    })
}

#[forbid(unsafe_code)]
pub fn parse_share_link(raw_url: String) -> Result<Vec<GeoPoint>, NaviError> {
    let pts = nav_engine::parse_share_link(&raw_url)?;
    Ok(pts.into_iter().map(Into::into).collect())
}

#[forbid(unsafe_code)]
pub fn normalize_vn_query(raw_query: String) -> String {
    nav_engine::normalize_vn_query(&raw_query)
}

#[allow(unsafe_code)]
mod uniffi_scaffolding {
    use super::*;
    uniffi::include_scaffolding!("navi_core");
}
pub use uniffi_scaffolding::UniFfiTag;
