//! Compact packed STR R-Tree (`< 500 KB` binary pack, `0 ms` bbox queries).

use crate::SpeedCamError;

pub const PACK_MAGIC: [u8; 4] = *b"NVSC";
pub const PACK_VERSION: u8 = 1;
pub const MAX_PACK_BYTES: usize = 500 * 1024;
pub const HEADER_WIRE_BYTES: usize = 16;
pub const RECORD_WIRE_BYTES: usize = 20;
const LEAF_FANOUT: usize = 16;
const INTERNAL_FANOUT: usize = 16;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SpeedCamRecord {
    pub id: u32,
    pub lat_e6: i32,
    pub lon_e6: i32,
    pub cam_type: u8,
    pub speed_limit_kph: u8,
    pub heading_deg: u16,
    pub road_level_z: i8,
    pub verified: bool,
    pub bidirectional: bool,
    pub is_personal: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct BBox {
    min_lat: i32,
    min_lon: i32,
    max_lat: i32,
    max_lon: i32,
}

impl BBox {
    fn from_point(lat: i32, lon: i32) -> Self {
        Self { min_lat: lat, min_lon: lon, max_lat: lat, max_lon: lon }
    }

    fn union(self, other: Self) -> Self {
        Self {
            min_lat: self.min_lat.min(other.min_lat),
            min_lon: self.min_lon.min(other.min_lon),
            max_lat: self.max_lat.max(other.max_lat),
            max_lon: self.max_lon.max(other.max_lon),
        }
    }

    fn intersects(self, other: Self) -> bool {
        self.min_lat <= other.max_lat
            && self.max_lat >= other.min_lat
            && self.min_lon <= other.max_lon
            && self.max_lon >= other.min_lon
    }
}

#[derive(Debug, Clone)]
struct TreeNode {
    bbox: BBox,
    is_leaf: bool,
    start: usize,
    end: usize,
}

#[derive(Debug, Default, Clone)]
pub struct StaticRTree {
    records: Vec<SpeedCamRecord>,
    nodes: Vec<TreeNode>,
    root_idx: Option<usize>,
}

fn crc32_ieee_parts(parts: &[&[u8]]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for part in parts {
        for &b in *part {
            crc ^= b as u32;
            for _ in 0..8 {
                crc = if (crc & 1) != 0 {
                    (crc >> 1) ^ 0xEDB8_8320
                } else {
                    crc >> 1
                };
            }
        }
    }
    !crc
}

fn validate_record(rec: &SpeedCamRecord) -> Result<(), SpeedCamError> {
    if !(-90_000_000..=90_000_000).contains(&rec.lat_e6)
        || !(-180_000_000..=180_000_000).contains(&rec.lon_e6)
    {
        return Err(SpeedCamError::CorruptPack("record coordinate out of range".into()));
    }
    if !(1..=4).contains(&rec.cam_type) {
        return Err(SpeedCamError::CorruptPack(format!("invalid cam_type {}", rec.cam_type)));
    }
    if rec.heading_deg >= 360 {
        return Err(SpeedCamError::CorruptPack(format!("invalid heading {}", rec.heading_deg)));
    }
    Ok(())
}

impl StaticRTree {
    /// Bulk-loads records using Sort-Tile-Recursive (STR) packing for fast bbox pruning.
    pub fn build(mut records: Vec<SpeedCamRecord>) -> Self {
        if records.is_empty() {
            return Self::default();
        }
        // STR sort: partition into vertical strips aligned to LEAF_FANOUT, then sort each strip by lon.
        records.sort_unstable_by_key(|r| r.lat_e6);
        let leaf_count = records.len().div_ceil(LEAF_FANOUT);
        let strips = ((leaf_count as f64).sqrt().ceil() as usize).max(1);
        let strip_len = strips.saturating_mul(LEAF_FANOUT).max(LEAF_FANOUT);
        for strip in records.chunks_mut(strip_len) {
            strip.sort_unstable_by_key(|r| r.lon_e6);
        }

        let mut nodes = Vec::new();
        let mut level_start = 0usize;
        let mut i = 0usize;
        while i < records.len() {
            let end = (i + LEAF_FANOUT).min(records.len());
            let mut bbox = BBox::from_point(records[i].lat_e6, records[i].lon_e6);
            for r in &records[i + 1..end] {
                bbox = bbox.union(BBox::from_point(r.lat_e6, r.lon_e6));
            }
            nodes.push(TreeNode { bbox, is_leaf: true, start: i, end });
            i = end;
        }
        let mut level_end = nodes.len();

        while level_end - level_start > 1 {
            let next_start = nodes.len();
            let mut idx = level_start;
            while idx < level_end {
                let end = (idx + INTERNAL_FANOUT).min(level_end);
                let mut bbox = nodes[idx].bbox;
                for child in &nodes[idx + 1..end] {
                    bbox = bbox.union(child.bbox);
                }
                nodes.push(TreeNode { bbox, is_leaf: false, start: idx, end });
                idx = end;
            }
            level_start = next_start;
            level_end = nodes.len();
        }

        let root_idx = if nodes.is_empty() { None } else { Some(nodes.len() - 1) };
        Self { records, nodes, root_idx }
    }

    pub fn len(&self) -> usize {
        self.records.len()
    }

    pub fn is_empty(&self) -> bool {
        self.records.is_empty()
    }

    pub fn to_bytes(&self) -> Result<Vec<u8>, SpeedCamError> {
        let payload_len = self
            .records
            .len()
            .checked_mul(RECORD_WIRE_BYTES)
            .ok_or_else(|| SpeedCamError::CorruptPack("record count overflow".into()))?;
        let total = HEADER_WIRE_BYTES
            .checked_add(payload_len)
            .ok_or_else(|| SpeedCamError::CorruptPack("pack size overflow".into()))?;
        if total > MAX_PACK_BYTES {
            return Err(SpeedCamError::CorruptPack(format!(
                "pack size {total}B exceeds {MAX_PACK_BYTES}B budget"
            )));
        }
        let mut payload = Vec::with_capacity(payload_len);
        for r in &self.records {
            validate_record(r)?;
            let flags = (r.verified as u8)
                | ((r.bidirectional as u8) << 1)
                | ((r.is_personal as u8) << 2);
            payload.extend_from_slice(&r.id.to_le_bytes());
            payload.extend_from_slice(&r.lat_e6.to_le_bytes());
            payload.extend_from_slice(&r.lon_e6.to_le_bytes());
            payload.extend_from_slice(&[r.cam_type, r.speed_limit_kph]);
            payload.extend_from_slice(&r.heading_deg.to_le_bytes());
            payload.extend_from_slice(&[r.road_level_z as u8, flags, 0, 0]);
        }
        let mut header12 = [0u8; 12];
        header12[0..4].copy_from_slice(&PACK_MAGIC);
        header12[4] = PACK_VERSION;
        header12[5] = 0;
        header12[6..8].copy_from_slice(&(LEAF_FANOUT as u16).to_le_bytes());
        header12[8..12].copy_from_slice(&(self.records.len() as u32).to_le_bytes());
        let crc = crc32_ieee_parts(&[&header12, &payload]);
        let mut out = Vec::with_capacity(total);
        out.extend_from_slice(&header12);
        out.extend_from_slice(&crc.to_le_bytes());
        out.extend_from_slice(&payload);
        Ok(out)
    }

    pub fn from_bytes(raw: &[u8]) -> Result<Self, SpeedCamError> {
        if raw.len() > MAX_PACK_BYTES {
            return Err(SpeedCamError::CorruptPack(format!(
                "pack size {}B exceeds {MAX_PACK_BYTES}B",
                raw.len()
            )));
        }
        if raw.len() < HEADER_WIRE_BYTES {
            return Err(SpeedCamError::CorruptPack("truncated pack header".into()));
        }
        if raw[0..4] != PACK_MAGIC || raw[4] != PACK_VERSION {
            return Err(SpeedCamError::CorruptPack("invalid magic or version".into()));
        }
        let count = u32::from_le_bytes([raw[8], raw[9], raw[10], raw[11]]) as usize;
        let expected_crc = u32::from_le_bytes([raw[12], raw[13], raw[14], raw[15]]);
        let expected_len = count
            .checked_mul(RECORD_WIRE_BYTES)
            .and_then(|n| n.checked_add(HEADER_WIRE_BYTES))
            .ok_or_else(|| SpeedCamError::CorruptPack("count arithmetic overflow".into()))?;
        if raw.len() != expected_len {
            return Err(SpeedCamError::CorruptPack(format!(
                "length mismatch: expected {expected_len}B, got {}B",
                raw.len()
            )));
        }
        let payload = &raw[HEADER_WIRE_BYTES..];
        if crc32_ieee_parts(&[&raw[0..12], payload]) != expected_crc {
            return Err(SpeedCamError::CorruptPack("CRC-32 mismatch".into()));
        }
        let mut records = Vec::with_capacity(count);
        for chunk in payload.as_chunks::<RECORD_WIRE_BYTES>().0 {
            let flags = chunk[17];
            let rec = SpeedCamRecord {
                id: u32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]),
                lat_e6: i32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]),
                lon_e6: i32::from_le_bytes([chunk[8], chunk[9], chunk[10], chunk[11]]),
                cam_type: chunk[12],
                speed_limit_kph: chunk[13],
                heading_deg: u16::from_le_bytes([chunk[14], chunk[15]]),
                road_level_z: chunk[16] as i8,
                verified: (flags & 0x01) != 0,
                bidirectional: (flags & 0x02) != 0,
                is_personal: (flags & 0x04) != 0,
            };
            validate_record(&rec)?;
            records.push(rec);
        }
        Ok(Self::build(records))
    }

    pub fn query_bbox(
        &self,
        min_lat_e6: i32,
        min_lon_e6: i32,
        max_lat_e6: i32,
        max_lon_e6: i32,
    ) -> Vec<SpeedCamRecord> {
        let Some(root) = self.root_idx else {
            return Vec::new();
        };
        if min_lat_e6 > max_lat_e6 || min_lon_e6 > max_lon_e6 {
            return Vec::new();
        }
        let query = BBox {
            min_lat: min_lat_e6,
            min_lon: min_lon_e6,
            max_lat: max_lat_e6,
            max_lon: max_lon_e6,
        };
        let mut hits = Vec::new();
        let mut stack = vec![root];
        while let Some(node_idx) = stack.pop() {
            let node = &self.nodes[node_idx];
            if !node.bbox.intersects(query) {
                continue;
            }
            if node.is_leaf {
                for rec in &self.records[node.start..node.end] {
                    if rec.lat_e6 >= min_lat_e6
                        && rec.lat_e6 <= max_lat_e6
                        && rec.lon_e6 >= min_lon_e6
                        && rec.lon_e6 <= max_lon_e6
                    {
                        hits.push(*rec);
                    }
                }
            } else {
                for child_idx in node.start..node.end {
                    stack.push(child_idx);
                }
            }
        }
        hits
    }
}
