//! UWP-NAV v1 wire encoder/decoder (`0x01..0x06`, Little-Endian, CRC-8/CCITT).

use crate::packets::{
    msg_len_bounds, validate_packet, CallAlertPacket, DeviceCapabilitiesPacket,
    MicroBitmapChunkPacket, NavTelemetryPacket, RawUwpFrame, SideSegment, UwpPacket, VectorPoi,
    VectorPoint, VectorPolylineFramePacket, WatchEventPacket, FIXED_01_BYTES, FIXED_05_BYTES,
    MAX_02_STREET_BYTES, MAX_06_CALLER_BYTES, MIN_02_BYTES, MIN_03_BYTES, MIN_06_BYTES,
    MSG_CALL_ALERT, MSG_DEVICE_CAPABILITIES, MSG_MICRO_BITMAP, MSG_NAV_TELEMETRY,
    MSG_VECTOR_POLYLINE, MSG_WATCH_EVENT, UWP_MAGIC_V1,
};
use crate::UwpError;

/// CRC-8/CCITT (SMBUS): poly=0x07, init=0x00, refin=false, refout=false, xorout=0x00.
pub fn crc8_ccitt(data: &[u8]) -> u8 {
    let mut crc: u8 = 0x00;
    for &byte in data {
        crc ^= byte;
        for _ in 0..8 {
            crc = if (crc & 0x80) != 0 { (crc << 1) ^ 0x07 } else { crc << 1 };
        }
    }
    crc
}

/// Safely truncates UTF-8 text to at most `max_bytes` without splitting a codepoint.
pub fn truncate_utf8(text: &str, max_bytes: usize) -> &str {
    if text.len() <= max_bytes {
        return text;
    }
    let mut end = max_bytes;
    while end > 0 && !text.is_char_boundary(end) {
        end -= 1;
    }
    &text[..end]
}

pub fn encode_semver_u32(major: u8, minor: u8, patch: u8) -> u32 {
    ((major as u32) << 16) | ((minor as u32) << 8) | (patch as u32)
}

pub fn decode_semver_u32(raw: u32) -> (u8, u8, u8) {
    (((raw >> 16) & 0xFF) as u8, ((raw >> 8) & 0xFF) as u8, (raw & 0xFF) as u8)
}

fn read_u16_le(buf: &[u8], off: usize) -> u16 {
    u16::from_le_bytes([buf[off], buf[off + 1]])
}

fn read_i16_le(buf: &[u8], off: usize) -> i16 {
    i16::from_le_bytes([buf[off], buf[off + 1]])
}

fn read_u32_le(buf: &[u8], off: usize) -> u32 {
    u32::from_le_bytes([buf[off], buf[off + 1], buf[off + 2], buf[off + 3]])
}

fn seal(mut body: Vec<u8>) -> Vec<u8> {
    let crc = crc8_ccitt(&body);
    body.push(crc);
    body
}

fn check_len_bounds(msg_type: u8, actual: usize, min: usize, max: usize) -> Result<(), UwpError> {
    if actual < min {
        return Err(UwpError::Truncated { expected_min: min, actual });
    }
    if actual > max {
        return Err(UwpError::Overflow { msg_type, max_bytes: max, actual });
    }
    Ok(())
}

pub fn encode_packet(pkt: &UwpPacket) -> Result<Vec<u8>, UwpError> {
    validate_packet(pkt)?;
    let mut body = Vec::new();
    match pkt {
        UwpPacket::DeviceCapabilities(p) => {
            body.reserve(FIXED_01_BYTES);
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_DEVICE_CAPABILITIES, p.seq, p.flags]);
            body.extend_from_slice(&[p.vendor_id, p.form_factor]);
            body.extend_from_slice(&p.screen_w.to_le_bytes());
            body.extend_from_slice(&p.screen_h.to_le_bytes());
            body.push(p.corner_radius_px);
            body.extend_from_slice(&p.max_app_ram_kb.to_le_bytes());
            body.extend_from_slice(&p.max_msg_bytes.to_le_bytes());
            body.extend_from_slice(&p.cap_flags.to_le_bytes());
            body.extend_from_slice(&[p.color_depth_bits, p.max_vector_pts]);
            body.extend_from_slice(&p.watch_app_ver.to_le_bytes());
        }
        UwpPacket::NavTelemetry(p) => {
            let st = p.street_utf8.as_bytes();
            body.reserve(MIN_02_BYTES + st.len());
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_NAV_TELEMETRY, p.seq, p.flags]);
            body.extend_from_slice(&p.trip_id.to_le_bytes());
            body.extend_from_slice(&p.ts_delta_ms.to_le_bytes());
            body.extend_from_slice(&p.speed_kph_x10.to_le_bytes());
            body.extend_from_slice(&[p.speed_limit_kph, p.cam_type]);
            body.extend_from_slice(&p.cam_dist_m.to_le_bytes());
            body.extend_from_slice(&[p.maneuver_id, p.roundabout_exit]);
            body.extend_from_slice(&p.maneuver_dist_m.to_le_bytes());
            body.extend_from_slice(&p.eta_min.to_le_bytes());
            body.extend_from_slice(&p.total_rem_hm.to_le_bytes());
            body.extend_from_slice(&p.heading_deg.to_le_bytes());
            body.extend_from_slice(&[p.haptic_code, p.next_maneuver_id, p.zone_flags, st.len() as u8]);
            body.extend_from_slice(st);
        }
        UwpPacket::VectorPolylineFrame(p) => {
            body.reserve(MIN_03_BYTES + 2 * p.route_pts.len() + 4 * p.side_segs.len() + 3 * p.pois.len());
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_VECTOR_POLYLINE, p.seq, p.flags]);
            body.extend_from_slice(&p.scale_cm_per_unit.to_le_bytes());
            body.extend_from_slice(&p.origin_dx_m.to_le_bytes());
            body.extend_from_slice(&p.origin_dy_m.to_le_bytes());
            body.extend_from_slice(&[p.route_pts.len() as u8, p.side_segs.len() as u8, p.pois.len() as u8]);
            for pt in &p.route_pts {
                body.extend_from_slice(&[pt.x as u8, pt.y as u8]);
            }
            for s in &p.side_segs {
                body.extend_from_slice(&[s.x1 as u8, s.y1 as u8, s.x2 as u8, s.y2 as u8]);
            }
            for poi in &p.pois {
                body.extend_from_slice(&[poi.x as u8, poi.y as u8, poi.cam_type]);
            }
        }
        UwpPacket::MicroBitmapChunk(p) => {
            body.reserve(13 + p.chunk_data.len());
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_MICRO_BITMAP, p.seq, p.flags]);
            body.extend_from_slice(&p.trip_id.to_le_bytes());
            body.extend_from_slice(&[p.bitmap_id, p.chunk_idx, p.chunk_total, p.width, p.height, p.fmt]);
            body.extend_from_slice(&p.chunk_data);
        }
        UwpPacket::WatchEvent(p) => {
            body.reserve(FIXED_05_BYTES);
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_WATCH_EVENT, p.seq, p.flags]);
            body.extend_from_slice(&p.trip_id.to_le_bytes());
            body.push(p.event_type);
            body.extend_from_slice(&p.param1.to_le_bytes());
            body.extend_from_slice(&p.param2.to_le_bytes());
            body.extend_from_slice(&[p.watch_bat_pct, p.rssi_neg]);
        }
        UwpPacket::CallAlert(p) => {
            let caller = p.caller_utf8.as_bytes();
            body.reserve(MIN_06_BYTES + caller.len());
            body.extend_from_slice(&[UWP_MAGIC_V1, MSG_CALL_ALERT, p.seq, p.flags]);
            body.extend_from_slice(&p.call_id.to_le_bytes());
            body.extend_from_slice(&[p.app_id, caller.len() as u8]);
            body.extend_from_slice(caller);
        }
    }
    Ok(seal(body))
}

pub fn decode_packet(raw: &[u8]) -> Result<UwpPacket, UwpError> {
    if raw.len() < 5 {
        return Err(UwpError::Truncated { expected_min: 5, actual: raw.len() });
    }
    if raw[0] != UWP_MAGIC_V1 {
        return Err(UwpError::BadMagic { expected: UWP_MAGIC_V1, actual: raw[0] });
    }
    let (msg_type, seq, flags) = (raw[1], raw[2], raw[3]);
    let (min_len, max_len) = msg_len_bounds(msg_type)?;
    let expected_crc = crc8_ccitt(&raw[..raw.len() - 1]);
    let actual_crc = raw[raw.len() - 1];
    if expected_crc != actual_crc {
        return Err(UwpError::BadCrc8 { expected: expected_crc, actual: actual_crc });
    }
    check_len_bounds(msg_type, raw.len(), min_len, max_len)?;

    let pkt = match msg_type {
        MSG_DEVICE_CAPABILITIES => UwpPacket::DeviceCapabilities(DeviceCapabilitiesPacket {
            seq, flags, vendor_id: raw[4], form_factor: raw[5],
            screen_w: read_u16_le(raw, 6), screen_h: read_u16_le(raw, 8),
            corner_radius_px: raw[10], max_app_ram_kb: read_u16_le(raw, 11),
            max_msg_bytes: read_u16_le(raw, 13), cap_flags: read_u16_le(raw, 15),
            color_depth_bits: raw[17], max_vector_pts: raw[18],
            watch_app_ver: read_u32_le(raw, 19),
        }),
        MSG_NAV_TELEMETRY => {
            let street_len = raw[29] as usize;
            let expected = MIN_02_BYTES + street_len;
            if street_len > MAX_02_STREET_BYTES || raw.len() != expected {
                return Err(UwpError::LengthMismatch { msg_type, expected, actual: raw.len() });
            }
            let street_utf8 = std::str::from_utf8(&raw[30..30 + street_len])
                .map_err(|_| UwpError::InvalidUtf8 { field: "street_utf8" })?
                .to_owned();
            UwpPacket::NavTelemetry(NavTelemetryPacket {
                seq, flags, trip_id: read_u16_le(raw, 4), ts_delta_ms: read_u16_le(raw, 6),
                speed_kph_x10: read_u16_le(raw, 8), speed_limit_kph: raw[10], cam_type: raw[11],
                cam_dist_m: read_u16_le(raw, 12), maneuver_id: raw[14], roundabout_exit: raw[15],
                maneuver_dist_m: read_u32_le(raw, 16), eta_min: read_u16_le(raw, 20),
                total_rem_hm: read_u16_le(raw, 22), heading_deg: read_u16_le(raw, 24),
                haptic_code: raw[26], next_maneuver_id: raw[27], zone_flags: raw[28], street_utf8,
            })
        }
        MSG_VECTOR_POLYLINE => {
            let (n_r, n_s, n_p) = (raw[10] as usize, raw[11] as usize, raw[12] as usize);
            let expected = MIN_03_BYTES + 2 * n_r + 4 * n_s + 3 * n_p;
            if raw.len() != expected {
                return Err(UwpError::LengthMismatch { msg_type, expected, actual: raw.len() });
            }
            let mut off = 13;
            let route_pts = (0..n_r)
                .map(|i| VectorPoint { x: raw[off + 2 * i] as i8, y: raw[off + 2 * i + 1] as i8 })
                .collect();
            off += 2 * n_r;
            let side_segs = (0..n_s)
                .map(|i| SideSegment {
                    x1: raw[off + 4 * i] as i8, y1: raw[off + 4 * i + 1] as i8,
                    x2: raw[off + 4 * i + 2] as i8, y2: raw[off + 4 * i + 3] as i8,
                })
                .collect();
            off += 4 * n_s;
            let pois = (0..n_p)
                .map(|i| VectorPoi {
                    x: raw[off + 3 * i] as i8, y: raw[off + 3 * i + 1] as i8, cam_type: raw[off + 3 * i + 2],
                })
                .collect();
            UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
                seq, flags, scale_cm_per_unit: read_u16_le(raw, 4),
                origin_dx_m: read_i16_le(raw, 6), origin_dy_m: read_i16_le(raw, 8),
                route_pts, side_segs, pois,
            })
        }
        MSG_MICRO_BITMAP => UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
            seq, flags, trip_id: read_u16_le(raw, 4), bitmap_id: raw[6], chunk_idx: raw[7],
            chunk_total: raw[8], width: raw[9], height: raw[10], fmt: raw[11],
            chunk_data: raw[12..raw.len() - 1].to_vec(),
        }),
        MSG_WATCH_EVENT => UwpPacket::WatchEvent(WatchEventPacket {
            seq, flags, trip_id: read_u16_le(raw, 4), event_type: raw[6],
            param1: read_u16_le(raw, 7), param2: read_u16_le(raw, 9),
            watch_bat_pct: raw[11], rssi_neg: raw[12],
        }),
        MSG_CALL_ALERT => {
            let caller_len = raw[7] as usize;
            let expected = MIN_06_BYTES + caller_len;
            if caller_len > MAX_06_CALLER_BYTES || raw.len() != expected {
                return Err(UwpError::LengthMismatch { msg_type, expected, actual: raw.len() });
            }
            let caller_utf8 = std::str::from_utf8(&raw[8..8 + caller_len])
                .map_err(|_| UwpError::InvalidUtf8 { field: "caller_utf8" })?
                .to_owned();
            UwpPacket::CallAlert(CallAlertPacket {
                seq, flags, call_id: read_u16_le(raw, 4), app_id: raw[6], caller_utf8,
            })
        }
        _ => return Err(UwpError::InvalidMsgType(msg_type)),
    };
    validate_packet(&pkt)?;
    Ok(pkt)
}

pub fn encode_raw_frame(frame: &RawUwpFrame) -> Result<Vec<u8>, UwpError> {
    let (min_len, max_len) = msg_len_bounds(frame.msg_type)?;
    let total_len = 5usize.saturating_add(frame.payload.len());
    check_len_bounds(frame.msg_type, total_len, min_len, max_len)?;
    let mut body = Vec::with_capacity(total_len);
    body.extend_from_slice(&[UWP_MAGIC_V1, frame.msg_type, frame.seq, frame.flags]);
    body.extend_from_slice(&frame.payload);
    let wire = seal(body);
    decode_packet(&wire)?;
    Ok(wire)
}

pub fn decode_raw_frame(raw: &[u8]) -> Result<RawUwpFrame, UwpError> {
    decode_packet(raw)?;
    Ok(RawUwpFrame {
        msg_type: raw[1],
        seq: raw[2],
        flags: raw[3],
        payload: raw[4..raw.len() - 1].to_vec(),
    })
}
