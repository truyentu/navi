//! Pure-Rust indexed PNG encoder (4/16 colors) and strict ISO/IEC 15948 validator with zlib/OOM guards.

use miniz_oxide::deflate::compress_to_vec_zlib;
use miniz_oxide::inflate::decompress_to_vec_zlib_with_limit;

use crate::MapPackError;

const PNG_SIGNATURE: [u8; 8] = [0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A];
const MAX_INFLATED_PNG_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IndexedColorDepth {
    Colors4,
    Colors16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PngHeaderInfo {
    pub width: u32,
    pub height: u32,
    pub bit_depth: u8,
    pub color_type: u8,
    pub interlace: u8,
}

pub fn crc32_ieee(data: &[u8]) -> u32 {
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

fn push_png_chunk(out: &mut Vec<u8>, ctype: &[u8; 4], data: &[u8]) -> Result<(), MapPackError> {
    let len = u32::try_from(data.len())
        .map_err(|_| MapPackError::InvalidPng("PNG chunk length exceeds u32".into()))?;
    out.extend_from_slice(&len.to_be_bytes());
    let crc_start = out.len();
    out.extend_from_slice(ctype);
    out.extend_from_slice(data);
    let crc = crc32_ieee(&out[crc_start..]);
    out.extend_from_slice(&crc.to_be_bytes());
    Ok(())
}

pub fn encode_indexed_png(
    width: u8,
    height: u8,
    palette_rgb: &[[u8; 3]],
    indices: &[u8],
    depth: IndexedColorDepth,
) -> Result<Vec<u8>, MapPackError> {
    if width == 0 || height == 0 {
        return Err(MapPackError::InvalidInput(
            "bitmap width and height must be >= 1".into(),
        ));
    }
    let (bit_depth, max_colors) = match depth {
        IndexedColorDepth::Colors4 => (2u8, 4usize),
        IndexedColorDepth::Colors16 => (4u8, 16usize),
    };
    if palette_rgb.is_empty() || palette_rgb.len() > max_colors {
        return Err(MapPackError::InvalidInput(format!(
            "palette length {} out of bounds 1..={max_colors}",
            palette_rgb.len()
        )));
    }
    let (w, h) = (width as usize, height as usize);
    if indices.len() != w * h {
        return Err(MapPackError::InvalidInput(format!(
            "pixel index buffer length {} != {w}*{h}",
            indices.len()
        )));
    }
    let max_idx = palette_rgb.len() as u8;
    if let Some(&bad) = indices.iter().find(|&&px| px >= max_idx) {
        return Err(MapPackError::InvalidInput(format!(
            "pixel index {bad} >= palette size {max_idx}"
        )));
    }

    let row_bytes = (w * (bit_depth as usize)).div_ceil(8);
    let mut scanlines = Vec::with_capacity(h * (1 + row_bytes));
    for y in 0..h {
        scanlines.push(0u8); // PNG filter type 0 (None)
        let row = &indices[y * w..(y + 1) * w];
        match depth {
            IndexedColorDepth::Colors4 => {
                for chunk in row.chunks(4) {
                    let mut packed = 0u8;
                    for (i, &px) in chunk.iter().enumerate() {
                        packed |= (px & 0x03) << (6 - 2 * i);
                    }
                    scanlines.push(packed);
                }
            }
            IndexedColorDepth::Colors16 => {
                for chunk in row.chunks(2) {
                    let hi = (chunk[0] & 0x0F) << 4;
                    let lo = chunk.get(1).copied().unwrap_or(0) & 0x0F;
                    scanlines.push(hi | lo);
                }
            }
        }
    }

    let compressed = compress_to_vec_zlib(&scanlines, 9);
    let mut png = Vec::with_capacity(8 + 25 + 12 + palette_rgb.len() * 3 + 12 + compressed.len() + 12);
    png.extend_from_slice(&PNG_SIGNATURE);

    let mut ihdr = [0u8; 13];
    ihdr[0..4].copy_from_slice(&(width as u32).to_be_bytes());
    ihdr[4..8].copy_from_slice(&(height as u32).to_be_bytes());
    ihdr[8] = bit_depth;
    ihdr[9] = 3; // Indexed-color
    push_png_chunk(&mut png, b"IHDR", &ihdr)?;

    let mut plte = Vec::with_capacity(palette_rgb.len() * 3);
    for rgb in palette_rgb {
        plte.extend_from_slice(rgb);
    }
    push_png_chunk(&mut png, b"PLTE", &plte)?;
    push_png_chunk(&mut png, b"IDAT", &compressed)?;
    push_png_chunk(&mut png, b"IEND", &[])?;
    Ok(png)
}

fn color_channels(color_type: u8, bit_depth: u8) -> Option<usize> {
    match color_type {
        0 if matches!(bit_depth, 1 | 2 | 4 | 8 | 16) => Some(1),
        2 if matches!(bit_depth, 8 | 16) => Some(3),
        3 if matches!(bit_depth, 1 | 2 | 4 | 8) => Some(1),
        4 if matches!(bit_depth, 8 | 16) => Some(2),
        6 if matches!(bit_depth, 8 | 16) => Some(4),
        _ => None,
    }
}

fn verify_zlib_scanlines(info: PngHeaderInfo, idat_stream: &[u8]) -> Result<(), MapPackError> {
    let channels = color_channels(info.color_type, info.bit_depth)
        .ok_or_else(|| MapPackError::InvalidPng("invalid color_type/bit_depth".into()))?;
    if info.interlace != 0 {
        // Still require a bounded valid zlib stream for Adam7 headers.
        decompress_to_vec_zlib_with_limit(idat_stream, MAX_INFLATED_PNG_BYTES)
            .map_err(|_| MapPackError::InvalidPng("corrupt or oversized interlaced IDAT zlib".into()))?;
        return Ok(());
    }
    let bpp = channels
        .checked_mul(info.bit_depth as usize)
        .ok_or_else(|| MapPackError::InvalidPng("bits-per-pixel overflow".into()))?;
    let row_bits = (info.width as usize)
        .checked_mul(bpp)
        .ok_or_else(|| MapPackError::InvalidPng("scanline width overflow".into()))?;
    let row_bytes = row_bits.div_ceil(8);
    let stride = row_bytes
        .checked_add(1)
        .ok_or_else(|| MapPackError::InvalidPng("scanline stride overflow".into()))?;
    let expected_raw = (info.height as usize)
        .checked_mul(stride)
        .ok_or_else(|| MapPackError::InvalidPng("image byte size overflow".into()))?;
    if expected_raw > MAX_INFLATED_PNG_BYTES {
        return Err(MapPackError::InvalidPng("PNG raw scanline size exceeds safety cap".into()));
    }
    let raw = decompress_to_vec_zlib_with_limit(idat_stream, expected_raw)
        .map_err(|_| MapPackError::InvalidPng("corrupt IDAT zlib stream or zip-bomb".into()))?;
    if raw.len() != expected_raw {
        return Err(MapPackError::InvalidPng(format!(
            "inflated IDAT length {} != expected {expected_raw}",
            raw.len()
        )));
    }
    for y in 0..(info.height as usize) {
        if raw[y * stride] > 4 {
            return Err(MapPackError::InvalidPng("invalid PNG scanline filter byte".into()));
        }
    }
    Ok(())
}

pub(crate) fn validate_png_full(png_bytes: &[u8]) -> Result<PngHeaderInfo, MapPackError> {
    if png_bytes.len() < 45 || !png_bytes.starts_with(&PNG_SIGNATURE) {
        return Err(MapPackError::InvalidPng(
            "missing PNG signature or truncated file".into(),
        ));
    }

    let mut pos = 8usize;
    let mut ihdr: Option<PngHeaderInfo> = None;
    let mut seen_plte = false;
    let mut seen_any_idat = false;
    let mut idat_finished = false;
    let mut seen_iend = false;
    let mut idat_stream = Vec::new();

    while pos < png_bytes.len() {
        if seen_iend {
            return Err(MapPackError::InvalidPng("trailing bytes found after IEND chunk".into()));
        }
        let header_end = pos
            .checked_add(8)
            .ok_or_else(|| MapPackError::InvalidPng("chunk offset overflow".into()))?;
        if header_end > png_bytes.len() {
            return Err(MapPackError::InvalidPng("truncated PNG chunk header".into()));
        }
        let len = u32::from_be_bytes([
            png_bytes[pos],
            png_bytes[pos + 1],
            png_bytes[pos + 2],
            png_bytes[pos + 3],
        ]) as usize;
        let ctype = &png_bytes[pos + 4..pos + 8];
        if !ctype.iter().all(u8::is_ascii_alphabetic) {
            return Err(MapPackError::InvalidPng("non-ASCII PNG chunk type".into()));
        }
        let data_end = header_end
            .checked_add(len)
            .ok_or_else(|| MapPackError::InvalidPng("chunk length overflow".into()))?;
        let crc_end = data_end
            .checked_add(4)
            .ok_or_else(|| MapPackError::InvalidPng("chunk CRC overflow".into()))?;
        if crc_end > png_bytes.len() {
            return Err(MapPackError::InvalidPng("truncated PNG chunk payload/CRC".into()));
        }
        let stored_crc = u32::from_be_bytes([
            png_bytes[data_end],
            png_bytes[data_end + 1],
            png_bytes[data_end + 2],
            png_bytes[data_end + 3],
        ]);
        if stored_crc != crc32_ieee(&png_bytes[pos + 4..data_end]) {
            return Err(MapPackError::InvalidPng("PNG chunk CRC-32 mismatch".into()));
        }

        let data = &png_bytes[header_end..data_end];
        if let Some(info) = ihdr {
            if ctype != b"IDAT" && seen_any_idat {
                idat_finished = true;
            }
            match ctype {
                b"IHDR" => return Err(MapPackError::InvalidPng("duplicate IHDR chunk".into())),
                b"PLTE" => {
                    if matches!(info.color_type, 0 | 4) {
                        return Err(MapPackError::InvalidPng("PLTE forbidden on grayscale PNG".into()));
                    }
                    if seen_plte || seen_any_idat {
                        return Err(MapPackError::InvalidPng("duplicate PLTE or PLTE after IDAT".into()));
                    }
                    let max_entries = if info.color_type == 3 {
                        1usize << (info.bit_depth as usize)
                    } else {
                        256
                    };
                    if data.is_empty()
                        || !data.len().is_multiple_of(3)
                        || (data.len() / 3) > max_entries
                    {
                        return Err(MapPackError::InvalidPng("invalid PLTE chunk length".into()));
                    }
                    seen_plte = true;
                }
                b"IDAT" => {
                    if idat_finished {
                        return Err(MapPackError::InvalidPng("non-consecutive IDAT chunks".into()));
                    }
                    seen_any_idat = true;
                    idat_stream.extend_from_slice(data);
                }
                b"IEND" => {
                    if !data.is_empty() {
                        return Err(MapPackError::InvalidPng("IEND chunk must be empty".into()));
                    }
                    seen_iend = true;
                }
                other => {
                    if (other[0] & 0x20) == 0 {
                        return Err(MapPackError::InvalidPng("unknown critical PNG chunk".into()));
                    }
                }
            }
        } else {
            if ctype != b"IHDR" || data.len() != 13 {
                return Err(MapPackError::InvalidPng("first chunk must be 13-byte IHDR".into()));
            }
            let width = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
            let height = u32::from_be_bytes([data[4], data[5], data[6], data[7]]);
            let (bit_depth, color_type, interlace) = (data[8], data[9], data[12]);
            if width == 0 || height == 0 || data[10] != 0 || data[11] != 0 || interlace > 1 {
                return Err(MapPackError::InvalidPng("invalid IHDR parameters".into()));
            }
            if color_channels(color_type, bit_depth).is_none() {
                return Err(MapPackError::InvalidPng(format!(
                    "unsupported PNG color_type={color_type} bit_depth={bit_depth}"
                )));
            }
            ihdr = Some(PngHeaderInfo {
                width,
                height,
                bit_depth,
                color_type,
                interlace,
            });
        }
        pos = crc_end;
    }

    let info = ihdr.ok_or_else(|| MapPackError::InvalidPng("missing IHDR chunk".into()))?;
    if info.color_type == 3 && !seen_plte {
        return Err(MapPackError::InvalidPng("indexed PNG missing PLTE chunk".into()));
    }
    if idat_stream.is_empty() || !seen_iend {
        return Err(MapPackError::InvalidPng("PNG missing non-empty IDAT or IEND chunk".into()));
    }
    verify_zlib_scanlines(info, &idat_stream)?;
    Ok(info)
}

pub fn validate_png_header(png_bytes: &[u8]) -> Result<(u32, u32, u8, u8), MapPackError> {
    let info = validate_png_full(png_bytes)?;
    Ok((info.width, info.height, info.bit_depth, info.color_type))
}
