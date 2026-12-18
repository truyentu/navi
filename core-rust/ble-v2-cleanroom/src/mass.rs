//! Clean-room SPP v2 segmentation/reassembly (`244B` GATT MTU) & MASS offline `.rpk` install/uninstall.

use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;

use crate::BleError;

pub const SPP_V2_MAGIC: [u8; 2] = [0x5A, 0xA5];
pub const DEFAULT_BLE_CHUNK_BYTES: usize = 244;
pub const MAX_RPK_BYTES: usize = 2 * 1024 * 1024;
pub const PREPARE_RETRY_BACKOFF_MS: [u64; 3] = [1_000, 2_000, 4_000];

const SPP_V2_HEADER_BYTES: usize = 8;
const MAX_SLOT_REASSEMBLY_BYTES: usize = 65_536;
const MAX_PACKAGE_ID_BYTES: usize = 64;
const MAX_MASS_CHUNK_BYTES: usize = 4_096;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum SppChannel {
    Auth = 0x01,
    AppMsg = 0x02,
    Mass = 0x03,
}

impl SppChannel {
    fn from_u8(val: u8) -> Result<Self, BleError> {
        match val {
            0x01 => Ok(Self::Auth),
            0x02 => Ok(Self::AppMsg),
            0x03 => Ok(Self::Mass),
            _ => Err(BleError::InvalidMassFrame(format!(
                "unknown SPP v2 channel 0x{val:02X}"
            ))),
        }
    }

    fn slot_idx(self) -> usize {
        match self {
            Self::Auth => 0,
            Self::AppMsg => 1,
            Self::Mass => 2,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum MassOpcode {
    GetInstalledList = 0x01,
    PrepareInstall = 0x02,
    TransferChunk = 0x03,
    CommitInstall = 0x04,
    UninstallApp = 0x05,
}

fn crc32_ieee(data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in data {
        crc ^= byte as u32;
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xEDB8_8320u32 & mask);
        }
    }
    !crc
}

pub fn encode_spp_v2_segments(
    channel: SppChannel,
    seq: u16,
    payload: &[u8],
    chunk_mtu: usize,
) -> Result<Vec<Vec<u8>>, BleError> {
    if chunk_mtu <= SPP_V2_HEADER_BYTES {
        return Err(BleError::InvalidMassFrame(format!(
            "SPP v2 chunk_mtu {chunk_mtu} must exceed {SPP_V2_HEADER_BYTES}B header"
        )));
    }
    if payload.is_empty() {
        return Err(BleError::InvalidMassFrame(
            "SPP v2 payload cannot be empty".into(),
        ));
    }

    let max_chunk_data = (chunk_mtu - SPP_V2_HEADER_BYTES).min(u8::MAX as usize);
    let slices: Vec<&[u8]> = payload.chunks(max_chunk_data).collect();
    let total = u8::try_from(slices.len()).map_err(|_| {
        BleError::InvalidMassFrame(format!(
            "SPP v2 payload requires {} segments (> 255)",
            slices.len()
        ))
    })?;

    let mut out = Vec::with_capacity(slices.len());
    for (idx, chunk) in slices.into_iter().enumerate() {
        let mut seg = Vec::with_capacity(SPP_V2_HEADER_BYTES + chunk.len());
        seg.extend_from_slice(&SPP_V2_MAGIC);
        seg.push(channel as u8);
        seg.extend_from_slice(&seq.to_le_bytes());
        seg.push(idx as u8);
        seg.push(total);
        seg.push(chunk.len() as u8);
        seg.extend_from_slice(chunk);
        out.push(seg);
    }
    Ok(out)
}

#[derive(Debug, Default, Clone)]
struct ChannelReasmSlot {
    active: bool,
    seq: u16,
    expected_total: u8,
    next_idx: u8,
    buf: Vec<u8>,
}

impl ChannelReasmSlot {
    fn clear(&mut self) {
        self.active = false;
        self.seq = 0;
        self.expected_total = 0;
        self.next_idx = 0;
        self.buf.clear();
    }
}

#[derive(Debug, Default, Clone)]
pub struct SppV2Reassembler {
    slots: [ChannelReasmSlot; 3],
}

impl SppV2Reassembler {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn reset(&mut self) {
        for slot in &mut self.slots {
            slot.clear();
        }
    }

    pub fn push_segment(
        &mut self,
        seg: &[u8],
    ) -> Result<Option<(SppChannel, u16, Vec<u8>)>, BleError> {
        if seg.len() <= SPP_V2_HEADER_BYTES || seg[0..2] != SPP_V2_MAGIC {
            return Err(BleError::InvalidMassFrame(
                "invalid SPP v2 magic or truncated segment".into(),
            ));
        }
        let channel = SppChannel::from_u8(seg[2])?;
        let seq = u16::from_le_bytes([seg[3], seg[4]]);
        let frag_idx = seg[5];
        let frag_total = seg[6];
        let chunk_len = seg[7] as usize;

        if frag_total == 0 || frag_idx >= frag_total || chunk_len == 0 {
            return Err(BleError::InvalidMassFrame(
                "invalid SPP v2 fragment metadata".into(),
            ));
        }
        if seg.len() != SPP_V2_HEADER_BYTES + chunk_len {
            return Err(BleError::InvalidMassFrame(format!(
                "SPP v2 segment length {} != header + {chunk_len}",
                seg.len()
            )));
        }

        let slot = &mut self.slots[channel.slot_idx()];
        if frag_idx == 0 {
            slot.active = true;
            slot.seq = seq;
            slot.expected_total = frag_total;
            slot.next_idx = 0;
            slot.buf.clear();
        } else {
            if !slot.active || slot.seq != seq || slot.expected_total != frag_total {
                // Stray/mismatched segment: reject without wiping an in-progress transfer.
                return Err(BleError::InvalidMassFrame(
                    "mismatched or unexpected SPP v2 segment".into(),
                ));
            }
            if frag_idx < slot.next_idx {
                // Duplicate BLE retry of an already-received fragment: ignore safely.
                return Ok(None);
            }
            if frag_idx > slot.next_idx {
                return Err(BleError::InvalidMassFrame(
                    "out-of-order SPP v2 fragment gap".into(),
                ));
            }
        }

        if slot.buf.len().saturating_add(chunk_len) > MAX_SLOT_REASSEMBLY_BYTES {
            slot.clear();
            return Err(BleError::InvalidMassFrame(
                "SPP v2 reassembled payload exceeds slot cap".into(),
            ));
        }
        slot.buf.extend_from_slice(&seg[SPP_V2_HEADER_BYTES..]);
        slot.next_idx = slot.next_idx.saturating_add(1);

        if slot.next_idx == slot.expected_total {
            let complete = std::mem::take(&mut slot.buf);
            slot.clear();
            return Ok(Some((channel, seq, complete)));
        }
        Ok(None)
    }
}

fn validate_package_id(package_id: &str) -> Result<&[u8], BleError> {
    if package_id.is_empty() || package_id.len() > MAX_PACKAGE_ID_BYTES {
        return Err(BleError::InvalidMassFrame(
            "package_id length must be in 1..=64 bytes".into(),
        ));
    }
    if !package_id.bytes().any(|b| b.is_ascii_alphabetic()) {
        return Err(BleError::InvalidMassFrame(
            "package_id must contain at least one ASCII letter".into(),
        ));
    }
    let labels: Vec<&str> = package_id.split('.').collect();
    if labels.len() < 2 {
        return Err(BleError::InvalidMassFrame(
            "package_id must use reverse-domain format (e.g. vn.navi.watch)".into(),
        ));
    }
    for label in labels {
        let bytes = label.as_bytes();
        let valid_ends = bytes.first().is_some_and(u8::is_ascii_alphanumeric)
            && bytes.last().is_some_and(u8::is_ascii_alphanumeric);
        let valid_chars = bytes
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'));
        if !valid_ends || !valid_chars {
            return Err(BleError::InvalidMassFrame(
                "package_id contains invalid label characters".into(),
            ));
        }
    }
    Ok(package_id.as_bytes())
}

#[derive(Debug, Default, Clone)]
pub struct MassInstallSession;

impl MassInstallSession {
    pub fn build_get_installed_list() -> Vec<u8> {
        vec![MassOpcode::GetInstalledList as u8, 0x00]
    }

    pub fn build_prepare_install(
        package_id: &str,
        rpk_bytes: &[u8],
        expected_sha256: &[u8; 32],
    ) -> Result<Vec<u8>, BleError> {
        let pkg = validate_package_id(package_id)?;
        if rpk_bytes.is_empty() || rpk_bytes.len() > MAX_RPK_BYTES {
            return Err(BleError::InvalidMassFrame(format!(
                "RPK size {}B out of bounds 1..={MAX_RPK_BYTES}B",
                rpk_bytes.len()
            )));
        }
        let actual: [u8; 32] = Sha256::digest(rpk_bytes).into();
        if !bool::from(actual.ct_eq(expected_sha256)) {
            return Err(BleError::InvalidMassFrame(
                "RPK SHA-256 digest mismatch".into(),
            ));
        }

        let rpk_len = rpk_bytes.len() as u32;
        let mut out = Vec::with_capacity(2 + pkg.len() + 4 + 32);
        out.push(MassOpcode::PrepareInstall as u8);
        out.push(pkg.len() as u8);
        out.extend_from_slice(pkg);
        out.extend_from_slice(&rpk_len.to_le_bytes());
        out.extend_from_slice(expected_sha256);
        Ok(out)
    }

    pub fn build_transfer_chunks(
        rpk_bytes: &[u8],
        chunk_size: usize,
    ) -> Result<Vec<Vec<u8>>, BleError> {
        if rpk_bytes.is_empty() || rpk_bytes.len() > MAX_RPK_BYTES {
            return Err(BleError::InvalidMassFrame(format!(
                "RPK size {}B out of bounds 1..={MAX_RPK_BYTES}B",
                rpk_bytes.len()
            )));
        }
        if chunk_size == 0 || chunk_size > MAX_MASS_CHUNK_BYTES {
            return Err(BleError::InvalidMassFrame(format!(
                "MASS chunk_size {chunk_size} out of bounds 1..={MAX_MASS_CHUNK_BYTES}"
            )));
        }

        let mut chunks = Vec::with_capacity(rpk_bytes.len().div_ceil(chunk_size));
        let mut offset = 0u32;
        for slice in rpk_bytes.chunks(chunk_size) {
            let crc = crc32_ieee(slice);
            let mut cmd = Vec::with_capacity(1 + 4 + 2 + 4 + slice.len());
            cmd.push(MassOpcode::TransferChunk as u8);
            cmd.extend_from_slice(&offset.to_le_bytes());
            cmd.extend_from_slice(&(slice.len() as u16).to_le_bytes());
            cmd.extend_from_slice(&crc.to_le_bytes());
            cmd.extend_from_slice(slice);
            chunks.push(cmd);
            offset = offset.saturating_add(slice.len() as u32);
        }
        Ok(chunks)
    }

    pub fn build_commit_install(sha256: &[u8; 32]) -> Result<Vec<u8>, BleError> {
        if sha256.iter().all(|&b| b == 0) {
            return Err(BleError::InvalidMassFrame(
                "commit SHA-256 digest cannot be all zeros".into(),
            ));
        }
        let mut out = Vec::with_capacity(33);
        out.push(MassOpcode::CommitInstall as u8);
        out.extend_from_slice(sha256);
        Ok(out)
    }

    pub fn build_uninstall_app(package_id: &str) -> Result<Vec<u8>, BleError> {
        let pkg = validate_package_id(package_id)?;
        let mut out = Vec::with_capacity(2 + pkg.len());
        out.push(MassOpcode::UninstallApp as u8);
        out.push(pkg.len() as u8);
        out.extend_from_slice(pkg);
        Ok(out)
    }
}
