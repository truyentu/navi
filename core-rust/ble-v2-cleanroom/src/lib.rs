//! `M07` 100% Clean-Room Xiaomi BLE V2 State Machine:
//! SPP v2 framing, HKDF-SHA256, Local Step-2 HMAC-SHA256 (`< 1 ms`),
//! Least-Privilege capability guard, authenticated AES-128-CCM/CTR, Auto-Yield BLE `30s`, MASS offline install/uninstall.

pub mod auth_verify;
pub mod crypto;
pub mod handshake;
pub mod mass;

use thiserror::Error;

pub use crypto::{
    compute_step2_hmac, derive_session_keys, verify_step2_hmac_ct, BleCipherSession, CipherMode,
    SessionKeys, CCM_TAG_LEN, CTR_MAC_LEN, HMAC_LEN, KEY_LEN, MAX_CONSECUTIVE_AUTH_FAILS,
    NONCE_LEN,
};
pub use handshake::{
    detect_masked_auth_key, validate_least_privilege_mask, verify_step2_candidates_stateless,
    BleV2Session, BleV2State, BleV2Step2Verification, AUTO_YIELD_IDLE_MS, CAP_BIT_CALL_ALERT,
    CAP_BIT_MASS_SYNC, CAP_BIT_NAV_NOTIFY, CAP_BIT_WEAR_APP_MSG, LEAST_PRIVILEGE_DEFAULT_MASK,
};
pub use mass::{
    encode_spp_v2_segments, MassInstallSession, MassOpcode, SppChannel, SppV2Reassembler,
    DEFAULT_BLE_CHUNK_BYTES, MAX_RPK_BYTES, PREPARE_RETRY_BACKOFF_MS, SPP_V2_MAGIC,
};

#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum BleError {
    #[error("invalid BLE V2 input: {0}")]
    InvalidBleInput(String),
    #[error("BLE auth key rejected")]
    AuthKeyRejected,
    #[error("BLE auth key appears masked or redacted")]
    AuthKeyMasked,
    #[error("BLE V2 session is not authenticated")]
    SessionNotAuthenticated,
    #[error("BLE V2 cryptographic failure: {0}")]
    CryptoError(String),
    #[error("forbidden capability mask: {0}")]
    CapabilityForbidden(String),
    #[error("invalid MASS or SPP v2 frame: {0}")]
    InvalidMassFrame(String),
}
