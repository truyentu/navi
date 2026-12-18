//! Clean-room BLE V2 handshake state machine and `Auto-Yield BLE 30s`.

use std::fmt;

pub use crate::auth_verify::{
    detect_masked_auth_key, validate_least_privilege_mask, verify_step2_candidates_stateless,
    BleV2Step2Verification, CAP_BIT_CALL_ALERT, CAP_BIT_MASS_SYNC, CAP_BIT_NAV_NOTIFY,
    CAP_BIT_WEAR_APP_MSG, LEAST_PRIVILEGE_DEFAULT_MASK,
};
use crate::auth_verify::{match_step2_candidates_inner, parse_fixed_slice};
use crate::crypto::{BleCipherSession, CipherMode, HMAC_LEN, NONCE_LEN};
use crate::BleError;

pub const AUTO_YIELD_IDLE_MS: u64 = 30_000;
const AUTH_PROTO_V2: u8 = 0x01;
const AUTH_STEP1_REQ: u8 = 0x01;
const AUTH_STEP3_CONFIRM: u8 = 0x03;
const MAX_PHONE_NAME_BYTES: usize = 32;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BleV2State {
    Disconnected,
    Step1Sent,
    Step2Verified,
    Authenticated,
}

fn truncate_utf8_bytes(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = 0usize;
    for (idx, ch) in s.char_indices() {
        let next = idx + ch.len_utf8();
        if next > max_bytes {
            break;
        }
        end = next;
    }
    &s[..end]
}

#[derive(Clone)]
pub struct BleV2Session {
    mode: CipherMode,
    state: BleV2State,
    phone_nonce: Option<[u8; NONCE_LEN]>,
    watch_nonce: Option<[u8; NONCE_LEN]>,
    cipher: Option<BleCipherSession>,
    trip_active: bool,
    idle_since_ms: Option<u64>,
}

impl fmt::Debug for BleV2Session {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("BleV2Session")
            .field("mode", &self.mode)
            .field("state", &self.state)
            .field("cipher", &self.cipher)
            .field("trip_active", &self.trip_active)
            .field("idle_since_ms", &self.idle_since_ms)
            .finish()
    }
}

impl Default for BleV2Session {
    fn default() -> Self {
        Self::new(CipherMode::Aes128Ccm)
    }
}

impl BleV2Session {
    pub fn new(mode: CipherMode) -> Self {
        Self {
            mode,
            state: BleV2State::Disconnected,
            phone_nonce: None,
            watch_nonce: None,
            cipher: None,
            trip_active: false,
            idle_since_ms: None,
        }
    }

    pub fn state(&self) -> BleV2State {
        self.state
    }

    /// Disconnects BLE session and clears stale idle timer while preserving `trip_active` (`Detach != End Trip`).
    pub fn disconnect(&mut self) {
        self.state = BleV2State::Disconnected;
        self.phone_nonce = None;
        self.watch_nonce = None;
        self.cipher = None;
        self.idle_since_ms = None;
    }

    pub fn start_auth(&mut self, phone_nonce_16: &[u8]) -> Result<Vec<u8>, BleError> {
        let nonce = parse_fixed_slice::<NONCE_LEN>(phone_nonce_16, "phone_nonce")?;
        if nonce.iter().all(|&b| b == 0) {
            return Err(BleError::InvalidBleInput("phone_nonce cannot be all zeros".into()));
        }
        self.phone_nonce = Some(nonce);
        self.watch_nonce = None;
        self.cipher = None;
        self.idle_since_ms = None;
        self.state = BleV2State::Step1Sent;

        let mut frame = Vec::with_capacity(2 + NONCE_LEN);
        frame.push(AUTH_PROTO_V2);
        frame.push(AUTH_STEP1_REQ);
        frame.extend_from_slice(&nonce);
        Ok(frame)
    }

    pub fn verify_step2_candidates(
        &mut self,
        phone_nonce_16: &[u8],
        watch_nonce_16: &[u8],
        watch_hmac_32: &[u8],
        candidate_keys: &[Vec<u8>],
    ) -> Result<BleV2Step2Verification, BleError> {
        if self.state != BleV2State::Step1Sent {
            return Err(BleError::InvalidBleInput(
                "verify_step2_candidates requires active Step1Sent session (call start_auth first)"
                    .into(),
            ));
        }
        let p_nonce = parse_fixed_slice::<NONCE_LEN>(phone_nonce_16, "phone_nonce")?;
        let w_nonce = parse_fixed_slice::<NONCE_LEN>(watch_nonce_16, "watch_nonce")?;
        let w_hmac = parse_fixed_slice::<HMAC_LEN>(watch_hmac_32, "watch_hmac")?;

        if p_nonce.iter().all(|&b| b == 0) || w_nonce.iter().all(|&b| b == 0) {
            return Err(BleError::InvalidBleInput("nonces cannot be all zeros".into()));
        }
        if self.phone_nonce != Some(p_nonce) {
            return Err(BleError::InvalidBleInput(
                "phone_nonce does not match active Step-1 session".into(),
            ));
        }

        match match_step2_candidates_inner(&p_nonce, &w_nonce, &w_hmac, candidate_keys)? {
            Some((matched_idx, keys)) => {
                let enc_vec = keys.enc_key.to_vec();
                let dec_vec = keys.dec_key.to_vec();
                self.watch_nonce = Some(w_nonce);
                self.cipher = Some(BleCipherSession::new(keys, self.mode));
                self.idle_since_ms = None;
                self.state = BleV2State::Step2Verified;
                Ok(BleV2Step2Verification {
                    matched: true,
                    matched_candidate_idx: Some(matched_idx),
                    session_enc_key: Some(enc_vec),
                    session_dec_key: Some(dec_vec),
                })
            }
            None => Ok(BleV2Step2Verification {
                matched: false,
                matched_candidate_idx: None,
                session_enc_key: None,
                session_dec_key: None,
            }),
        }
    }

    pub fn build_step3(
        &mut self,
        capability_mask: u32,
        phone_name: &str,
    ) -> Result<Vec<u8>, BleError> {
        if self.state == BleV2State::Authenticated {
            return Err(BleError::InvalidBleInput(
                "Step-3 already completed; call start_auth before re-authenticating".into(),
            ));
        }
        if self.state != BleV2State::Step2Verified {
            return Err(BleError::SessionNotAuthenticated);
        }
        let validated_mask = validate_least_privilege_mask(capability_mask)?;
        let trimmed = phone_name.trim();
        if trimmed.is_empty() {
            return Err(BleError::InvalidBleInput("phone_name must not be empty".into()));
        }
        let clipped = truncate_utf8_bytes(trimmed, MAX_PHONE_NAME_BYTES);
        if clipped.is_empty() {
            return Err(BleError::InvalidBleInput(
                "phone_name could not fit within 32 UTF-8 bytes".into(),
            ));
        }

        let mut step3_plain = Vec::with_capacity(7 + clipped.len());
        step3_plain.push(AUTH_PROTO_V2);
        step3_plain.push(AUTH_STEP3_CONFIRM);
        step3_plain.extend_from_slice(&validated_mask.to_le_bytes());
        step3_plain.push(clipped.len() as u8);
        step3_plain.extend_from_slice(clipped.as_bytes());

        let cipher = self.cipher.as_mut().ok_or(BleError::SessionNotAuthenticated)?;
        let encrypted = cipher.encrypt_frame(&step3_plain)?;
        self.state = BleV2State::Authenticated;
        Ok(encrypted)
    }

    pub fn encrypt_frame(&mut self, plaintext: &[u8]) -> Result<Vec<u8>, BleError> {
        if self.state != BleV2State::Authenticated {
            return Err(BleError::SessionNotAuthenticated);
        }
        self.cipher
            .as_mut()
            .ok_or(BleError::SessionNotAuthenticated)?
            .encrypt_frame(plaintext)
    }

    pub fn decrypt_frame(&mut self, ciphertext: &[u8]) -> Result<Vec<u8>, BleError> {
        if self.state != BleV2State::Authenticated {
            return Err(BleError::SessionNotAuthenticated);
        }
        self.cipher
            .as_mut()
            .ok_or(BleError::SessionNotAuthenticated)?
            .decrypt_frame(ciphertext)
    }

    pub fn mark_trip_active(&mut self) {
        self.trip_active = true;
        self.idle_since_ms = None;
    }

    pub fn mark_trip_idle(&mut self, now_ms: u64) {
        self.trip_active = false;
        if self.idle_since_ms.is_none() {
            self.idle_since_ms = Some(now_ms);
        }
    }

    pub fn should_yield_idle(&self, now_ms: u64) -> bool {
        if self.trip_active {
            return false;
        }
        match self.idle_since_ms {
            Some(since) if now_ms >= since => (now_ms - since) >= AUTO_YIELD_IDLE_MS,
            _ => false,
        }
    }
}
