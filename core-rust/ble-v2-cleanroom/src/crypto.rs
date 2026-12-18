//! Clean-room BLE V2 cryptography: HKDF-SHA256, constant-time HMAC-SHA256,
//! AES-128-CCM & Encrypt-then-MAC AES-128-CTR with anti-replay & auth-failure lockout.

use std::fmt;
use std::hint::black_box;

use aes::Aes128;
use ccm::aead::{Aead, KeyInit, Payload};
use ccm::{consts::{U12, U4}, Ccm};
use ctr::cipher::{KeyIvInit, StreamCipher};
use hkdf::Hkdf;
use hmac::{Hmac, Mac};
use sha2::Sha256;
use subtle::ConstantTimeEq;

use crate::BleError;

pub const NONCE_LEN: usize = 16;
pub const KEY_LEN: usize = 16;
pub const HMAC_LEN: usize = 32;
pub const CCM_TAG_LEN: usize = 4;
pub const CTR_MAC_LEN: usize = 8;
pub const MAX_CONSECUTIVE_AUTH_FAILS: u8 = 16;

const COUNTER_LEN: usize = 4;
const MAX_FRAME_PLAINTEXT: usize = 64 * 1024;
const HKDF_INFO: &[u8] = b"miwear-auth-v2";
const CTR_MAC_DOMAIN: &[u8] = b"miwear-ctr-mac-v2";

type HmacSha256 = Hmac<Sha256>;
type Aes128Ccm4 = Ccm<Aes128, U4, U12>;
type Aes128CtrBe = ctr::Ctr128BE<Aes128>;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CipherMode {
    Aes128Ccm,
    Aes128Ctr,
}

#[derive(Clone, PartialEq, Eq)]
pub struct SessionKeys {
    pub enc_key: [u8; KEY_LEN],
    pub dec_key: [u8; KEY_LEN],
    pub enc_iv: [u8; 4],
    pub dec_iv: [u8; 4],
}

impl fmt::Debug for SessionKeys {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SessionKeys")
            .field("enc_key", &"[REDACTED]")
            .field("dec_key", &"[REDACTED]")
            .field("enc_iv", &"[REDACTED]")
            .field("dec_iv", &"[REDACTED]")
            .finish()
    }
}

impl Drop for SessionKeys {
    fn drop(&mut self) {
        self.enc_key.fill(0);
        self.dec_key.fill(0);
        self.enc_iv.fill(0);
        self.dec_iv.fill(0);
        black_box((&self.enc_key, &self.dec_key, &self.enc_iv, &self.dec_iv));
    }
}

impl SessionKeys {
    /// Returns the peer-side view (enc <-> dec swapped) for symmetric watch/phone link simulation.
    pub fn swapped(&self) -> Self {
        Self {
            enc_key: self.dec_key,
            dec_key: self.enc_key,
            enc_iv: self.dec_iv,
            dec_iv: self.enc_iv,
        }
    }
}

fn is_all_zero(bytes: &[u8]) -> bool {
    bytes.iter().all(|&b| b == 0)
}

pub fn derive_session_keys(
    auth_key: &[u8; KEY_LEN],
    phone_nonce: &[u8; NONCE_LEN],
    watch_nonce: &[u8; NONCE_LEN],
) -> Result<SessionKeys, BleError> {
    if is_all_zero(auth_key) {
        return Err(BleError::AuthKeyMasked);
    }
    if is_all_zero(phone_nonce) || is_all_zero(watch_nonce) {
        return Err(BleError::InvalidBleInput("nonces must be non-zero".into()));
    }
    let mut salt = [0u8; NONCE_LEN * 2];
    salt[..NONCE_LEN].copy_from_slice(phone_nonce);
    salt[NONCE_LEN..].copy_from_slice(watch_nonce);

    let hk = Hkdf::<Sha256>::new(Some(&salt), auth_key);
    let mut okm = [0u8; KEY_LEN * 2 + 8];
    hk.expand(HKDF_INFO, &mut okm)
        .map_err(|_| BleError::CryptoError("HKDF-SHA256 expand failed".into()))?;

    let (mut dec_key, mut enc_key) = ([0u8; KEY_LEN], [0u8; KEY_LEN]);
    let (mut dec_iv, mut enc_iv) = ([0u8; 4], [0u8; 4]);
    dec_key.copy_from_slice(&okm[0..16]);
    enc_key.copy_from_slice(&okm[16..32]);
    dec_iv.copy_from_slice(&okm[32..36]);
    enc_iv.copy_from_slice(&okm[36..40]);
    okm.fill(0);
    black_box(&okm);
    Ok(SessionKeys { enc_key, dec_key, enc_iv, dec_iv })
}

pub fn compute_step2_hmac(
    dec_key: &[u8; KEY_LEN],
    phone_nonce: &[u8; NONCE_LEN],
    watch_nonce: &[u8; NONCE_LEN],
) -> [u8; HMAC_LEN] {
    match <HmacSha256 as Mac>::new_from_slice(dec_key) {
        Ok(mut mac) => {
            mac.update(watch_nonce);
            mac.update(phone_nonce);
            mac.finalize().into_bytes().into()
        }
        Err(_) => [0u8; HMAC_LEN],
    }
}

pub fn verify_step2_hmac_ct(expected: &[u8; HMAC_LEN], actual: &[u8; HMAC_LEN]) -> bool {
    bool::from(expected.ct_eq(actual))
}

fn compute_ctr_mac(
    key: &[u8; KEY_LEN],
    iv4: &[u8; 4],
    ctr_bytes: &[u8; 4],
    ct: &[u8],
) -> [u8; CTR_MAC_LEN] {
    let mut tag = [0u8; CTR_MAC_LEN];
    if let Ok(mut mac) = <HmacSha256 as Mac>::new_from_slice(key) {
        mac.update(CTR_MAC_DOMAIN);
        mac.update(iv4);
        mac.update(ctr_bytes);
        mac.update(ct);
        tag.copy_from_slice(&mac.finalize().into_bytes()[..CTR_MAC_LEN]);
    }
    tag
}

fn build_ccm_nonce(iv4: &[u8; 4], counter: u32) -> [u8; 12] {
    let mut nonce = [0u8; 12];
    nonce[0..4].copy_from_slice(iv4);
    nonce[8..12].copy_from_slice(&counter.to_le_bytes());
    nonce
}

fn build_ctr_iv(iv4: &[u8; 4], counter: u32) -> [u8; 16] {
    let mut iv = [0u8; 16];
    iv[0..4].copy_from_slice(iv4);
    iv[8..12].copy_from_slice(&counter.to_le_bytes());
    iv
}

#[derive(Clone)]
pub struct BleCipherSession {
    keys: SessionKeys,
    mode: CipherMode,
    tx_counter: u32,
    tx_exhausted: bool,
    rx_next_min_counter: u32,
    rx_exhausted: bool,
    consecutive_auth_fails: u8,
    auth_locked: bool,
}

impl fmt::Debug for BleCipherSession {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("BleCipherSession")
            .field("keys", &self.keys)
            .field("mode", &self.mode)
            .field("tx_counter", &self.tx_counter)
            .field("tx_exhausted", &self.tx_exhausted)
            .field("rx_next_min_counter", &self.rx_next_min_counter)
            .field("rx_exhausted", &self.rx_exhausted)
            .field("auth_locked", &self.auth_locked)
            .finish()
    }
}

impl BleCipherSession {
    pub fn new(keys: SessionKeys, mode: CipherMode) -> Self {
        Self {
            keys,
            mode,
            tx_counter: 0,
            tx_exhausted: false,
            rx_next_min_counter: 0,
            rx_exhausted: false,
            consecutive_auth_fails: 0,
            auth_locked: false,
        }
    }

    pub fn mode(&self) -> CipherMode {
        self.mode
    }

    pub fn tx_counter(&self) -> u32 {
        self.tx_counter
    }

    fn record_auth_failure(&mut self, msg: &'static str) -> BleError {
        self.consecutive_auth_fails = self.consecutive_auth_fails.saturating_add(1);
        if self.consecutive_auth_fails >= MAX_CONSECUTIVE_AUTH_FAILS {
            self.auth_locked = true;
        }
        BleError::CryptoError(msg.into())
    }

    pub fn encrypt_frame(&mut self, plaintext: &[u8]) -> Result<Vec<u8>, BleError> {
        if plaintext.is_empty() || plaintext.len() > MAX_FRAME_PLAINTEXT {
            return Err(BleError::InvalidBleInput(format!(
                "plaintext length {} out of bounds 1..={MAX_FRAME_PLAINTEXT}",
                plaintext.len()
            )));
        }
        if self.auth_locked {
            return Err(BleError::CryptoError("session locked after repeated auth failures".into()));
        }
        if self.tx_exhausted {
            return Err(BleError::CryptoError("TX nonce counter exhausted".into()));
        }

        let counter = self.tx_counter;
        let ctr_bytes = counter.to_le_bytes();
        let out = match self.mode {
            CipherMode::Aes128Ccm => {
                let cipher = <Aes128Ccm4 as KeyInit>::new_from_slice(&self.keys.enc_key)
                    .map_err(|_| BleError::CryptoError("invalid AES-128-CCM key".into()))?;
                let nonce = build_ccm_nonce(&self.keys.enc_iv, counter);
                let ct = cipher
                    .encrypt((&nonce).into(), Payload { msg: plaintext, aad: &ctr_bytes })
                    .map_err(|_| BleError::CryptoError("AES-128-CCM encryption failed".into()))?;
                let mut frame = Vec::with_capacity(COUNTER_LEN + ct.len());
                frame.extend_from_slice(&ctr_bytes);
                frame.extend_from_slice(&ct);
                frame
            }
            CipherMode::Aes128Ctr => {
                let iv = build_ctr_iv(&self.keys.enc_iv, counter);
                let mut cipher = Aes128CtrBe::new((&self.keys.enc_key).into(), (&iv).into());
                let mut frame = Vec::with_capacity(COUNTER_LEN + plaintext.len() + CTR_MAC_LEN);
                frame.extend_from_slice(&ctr_bytes);
                frame.extend_from_slice(plaintext);
                cipher.apply_keystream(&mut frame[COUNTER_LEN..]);
                let tag = compute_ctr_mac(&self.keys.enc_key, &self.keys.enc_iv, &ctr_bytes, &frame[COUNTER_LEN..]);
                frame.extend_from_slice(&tag);
                frame
            }
        };

        if let Some(next) = self.tx_counter.checked_add(1) {
            self.tx_counter = next;
        } else {
            self.tx_exhausted = true;
        }
        Ok(out)
    }

    pub fn decrypt_frame(&mut self, ciphertext: &[u8]) -> Result<Vec<u8>, BleError> {
        let tag_len = match self.mode {
            CipherMode::Aes128Ccm => CCM_TAG_LEN,
            CipherMode::Aes128Ctr => CTR_MAC_LEN,
        };
        let (min_len, max_len) = (COUNTER_LEN + 1 + tag_len, COUNTER_LEN + MAX_FRAME_PLAINTEXT + tag_len);
        if ciphertext.len() < min_len || ciphertext.len() > max_len {
            return Err(BleError::InvalidBleInput(format!(
                "ciphertext length {} out of bounds {min_len}..={max_len}",
                ciphertext.len()
            )));
        }
        if self.auth_locked {
            return Err(BleError::CryptoError("session locked after repeated auth failures".into()));
        }
        if self.rx_exhausted {
            return Err(BleError::CryptoError("RX counter window exhausted".into()));
        }

        let ctr_bytes = [ciphertext[0], ciphertext[1], ciphertext[2], ciphertext[3]];
        let counter = u32::from_le_bytes(ctr_bytes);
        if counter < self.rx_next_min_counter {
            return Err(BleError::CryptoError("replayed or out-of-order BLE frame counter".into()));
        }

        let body = &ciphertext[COUNTER_LEN..];
        let plaintext = match self.mode {
            CipherMode::Aes128Ccm => {
                let cipher = <Aes128Ccm4 as KeyInit>::new_from_slice(&self.keys.dec_key)
                    .map_err(|_| BleError::CryptoError("invalid AES-128-CCM key".into()))?;
                let nonce = build_ccm_nonce(&self.keys.dec_iv, counter);
                match cipher.decrypt((&nonce).into(), Payload { msg: body, aad: &ctr_bytes }) {
                    Ok(pt) => pt,
                    Err(_) => return Err(self.record_auth_failure("AES-128-CCM tag mismatch")),
                }
            }
            CipherMode::Aes128Ctr => {
                let (ct, recv_tag) = body.split_at(body.len() - CTR_MAC_LEN);
                let expected = compute_ctr_mac(&self.keys.dec_key, &self.keys.dec_iv, &ctr_bytes, ct);
                if !bool::from(expected.ct_eq(recv_tag)) {
                    return Err(self.record_auth_failure("AES-128-CTR MAC mismatch"));
                }
                let iv = build_ctr_iv(&self.keys.dec_iv, counter);
                let mut cipher = Aes128CtrBe::new((&self.keys.dec_key).into(), (&iv).into());
                let mut pt = ct.to_vec();
                cipher.apply_keystream(&mut pt);
                pt
            }
        };

        self.consecutive_auth_fails = 0;
        if let Some(next) = counter.checked_add(1) {
            self.rx_next_min_counter = next;
        } else {
            self.rx_exhausted = true;
        }
        Ok(plaintext)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tx_rx_counter_exhaustion_and_auth_lockout_fail_closed() {
        let keys = derive_session_keys(&[0xAB; 16], &[0x11; 16], &[0x22; 16]).unwrap();
        let mut tx = BleCipherSession::new(keys.clone(), CipherMode::Aes128Ccm);
        let mut rx = BleCipherSession::new(keys.swapped(), CipherMode::Aes128Ccm);
        tx.tx_counter = u32::MAX;
        rx.rx_next_min_counter = u32::MAX;
        let last_ct = tx.encrypt_frame(b"FINAL").unwrap();
        assert!(tx.encrypt_frame(b"OVERFLOW").is_err());
        assert_eq!(rx.decrypt_frame(&last_ct).unwrap(), b"FINAL");
        assert!(rx.decrypt_frame(&last_ct).is_err());

        let mut victim = BleCipherSession::new(keys.swapped(), CipherMode::Aes128Ccm);
        let mut peer = BleCipherSession::new(keys, CipherMode::Aes128Ccm);
        let valid = peer.encrypt_frame(b"OK").unwrap();
        let mut bad = valid.clone();
        *bad.last_mut().unwrap() ^= 0xFF;
        for _ in 0..MAX_CONSECUTIVE_AUTH_FAILS {
            assert!(victim.decrypt_frame(&bad).is_err());
        }
        assert!(victim.auth_locked && victim.decrypt_frame(&valid).is_err());
    }
}
