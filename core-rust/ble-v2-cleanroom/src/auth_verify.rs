//! Clean-room Step-2 local candidate verification (`< 1ms`), masked-key detection,
//! and Least-Privilege capability validation.

use std::fmt;

use crate::crypto::{
    compute_step2_hmac, derive_session_keys, verify_step2_hmac_ct, SessionKeys, HMAC_LEN, KEY_LEN,
    NONCE_LEN,
};
use crate::BleError;

pub const CAP_BIT_NAV_NOTIFY: u32 = 1 << 0;
pub const CAP_BIT_WEAR_APP_MSG: u32 = 1 << 1;
pub const CAP_BIT_MASS_SYNC: u32 = 1 << 2;
pub const CAP_BIT_CALL_ALERT: u32 = 1 << 3;
pub const LEAST_PRIVILEGE_DEFAULT_MASK: u32 =
    CAP_BIT_NAV_NOTIFY | CAP_BIT_WEAR_APP_MSG | CAP_BIT_MASS_SYNC | CAP_BIT_CALL_ALERT;

const ALLOWED_LEAST_PRIVILEGE_BITS: u32 = LEAST_PRIVILEGE_DEFAULT_MASK;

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
            .field("session_enc_key", &self.session_enc_key.as_ref().map(|_| "[REDACTED]"))
            .field("session_dec_key", &self.session_dec_key.as_ref().map(|_| "[REDACTED]"))
            .finish()
    }
}

pub fn detect_masked_auth_key(raw: &[u8]) -> bool {
    if raw.is_empty() || raw.iter().all(|&b| b == 0) {
        return true;
    }
    if raw.iter().all(|&b| matches!(b, b'*' | b'x' | b'X' | b'#')) {
        return true;
    }
    if raw.windows(2).any(|w| w == b"**") {
        return true;
    }
    if let Ok(text) = std::str::from_utf8(raw) {
        if raw.iter().all(|&b| (0x20..=0x7E).contains(&b)) {
            let lower = text.to_ascii_lowercase();
            if lower.contains("redacted") || lower.contains("masked") || text.contains('*') {
                return true;
            }
            if raw.len() >= KEY_LEN && (raw.iter().all(|&b| b == b'0') || lower.contains("xxxx")) {
                return true;
            }
        }
    }
    false
}

pub fn validate_least_privilege_mask(mask: u32) -> Result<u32, BleError> {
    if mask == 0 {
        return Err(BleError::CapabilityForbidden(
            "capability mask must enable at least one least-privilege bit".into(),
        ));
    }
    if mask.count_zeros() == 0 {
        return Err(BleError::CapabilityForbidden(
            "full-privilege all-ones capability mask is strictly forbidden".into(),
        ));
    }
    if (mask & !ALLOWED_LEAST_PRIVILEGE_BITS) != 0 {
        return Err(BleError::CapabilityForbidden(format!(
            "capability mask 0x{mask:08X} includes forbidden non-navigation bits"
        )));
    }
    Ok(mask)
}

pub(crate) fn parse_fixed_slice<const N: usize>(
    input: &[u8],
    label: &str,
) -> Result<[u8; N], BleError> {
    if input.len() != N {
        return Err(BleError::InvalidBleInput(format!(
            "{label} length {} != {N}",
            input.len()
        )));
    }
    let mut arr = [0u8; N];
    arr.copy_from_slice(input);
    Ok(arr)
}

pub(crate) fn match_step2_candidates_inner(
    p_nonce: &[u8; NONCE_LEN],
    w_nonce: &[u8; NONCE_LEN],
    w_hmac: &[u8; HMAC_LEN],
    candidate_keys: &[Vec<u8>],
) -> Result<Option<(u32, SessionKeys)>, BleError> {
    if candidate_keys.is_empty() {
        return Err(BleError::InvalidBleInput(
            "candidate_keys must not be empty".into(),
        ));
    }

    // Pass 1: Verify HMAC for EVERY non-zero 16-byte candidate first -> 0% false positives.
    let mut valid_len_count = 0usize;
    for (idx, candidate) in candidate_keys.iter().enumerate() {
        if candidate.len() != KEY_LEN || candidate.iter().all(|&b| b == 0) {
            continue;
        }
        valid_len_count += 1;
        let mut key_arr = [0u8; KEY_LEN];
        key_arr.copy_from_slice(candidate);
        let keys = derive_session_keys(&key_arr, p_nonce, w_nonce)?;
        let expected = compute_step2_hmac(&keys.dec_key, p_nonce, w_nonce);
        if verify_step2_hmac_ct(&expected, w_hmac) {
            let matched_idx = u32::try_from(idx)
                .map_err(|_| BleError::InvalidBleInput("candidate index exceeds u32".into()))?;
            return Ok(Some((matched_idx, keys)));
        }
    }

    // Pass 2: Classify unmatched candidates (masked/redacted vs wrong unmasked keys).
    let masked_count = candidate_keys.iter().filter(|c| detect_masked_auth_key(c)).count();
    let unmasked_16b = candidate_keys
        .iter()
        .filter(|c| c.len() == KEY_LEN && !detect_masked_auth_key(c))
        .count();

    if masked_count > 0 && unmasked_16b == 0 {
        return Err(BleError::AuthKeyMasked);
    }
    if valid_len_count == 0 {
        return Err(BleError::InvalidBleInput(
            "no 16-byte unmasked candidate auth key provided".into(),
        ));
    }
    Ok(None)
}

/// Pure stateless Step-2 candidate verifier (does not mutate session state or allocate cipher keys).
pub fn verify_step2_candidates_stateless(
    phone_nonce_16: &[u8],
    watch_nonce_16: &[u8],
    watch_hmac_32: &[u8],
    candidate_keys: &[Vec<u8>],
) -> Result<BleV2Step2Verification, BleError> {
    let p_nonce = parse_fixed_slice::<NONCE_LEN>(phone_nonce_16, "phone_nonce")?;
    let w_nonce = parse_fixed_slice::<NONCE_LEN>(watch_nonce_16, "watch_nonce")?;
    let w_hmac = parse_fixed_slice::<HMAC_LEN>(watch_hmac_32, "watch_hmac")?;
    if p_nonce.iter().all(|&b| b == 0) || w_nonce.iter().all(|&b| b == 0) {
        return Err(BleError::InvalidBleInput("nonces cannot be all zeros".into()));
    }
    match match_step2_candidates_inner(&p_nonce, &w_nonce, &w_hmac, candidate_keys)? {
        Some((idx, keys)) => Ok(BleV2Step2Verification {
            matched: true,
            matched_candidate_idx: Some(idx),
            session_enc_key: Some(keys.enc_key.to_vec()),
            session_dec_key: Some(keys.dec_key.to_vec()),
        }),
        None => Ok(BleV2Step2Verification {
            matched: false,
            matched_candidate_idx: None,
            session_enc_key: None,
            session_dec_key: None,
        }),
    }
}
