//! Partial Viewport `0x04 MicroBitmapChunk` packer (`<= 2.5 KB`, non-interlaced 4/16-color PNG / RLE).

use uwp_codec_scheduler::packets::{MicroBitmapChunkPacket, MAX_04_BYTES, MAX_04_CHUNK_BYTES};
use uwp_codec_scheduler::{encode_packet, DeviceProfile, RenderTier, UwpPacket};

pub use crate::png::{encode_indexed_png, validate_png_header, IndexedColorDepth};
use crate::png::validate_png_full;
use crate::{max_raw_wire_bytes, MapPackError};

pub const DEFAULT_MAX_PNG_BYTES: usize = 2_500;
const FMT_PNG_INDEXED_4C: u8 = 1;
const FMT_PNG_INDEXED_16C: u8 = 2;
const FMT_RLE_4C: u8 = 3;
const CHUNK_OVERHEAD_BYTES: usize = 13;

fn check_partial_viewport(profile: &DeviceProfile, width: u8, height: u8) -> Result<(), MapPackError> {
    let (w, h) = (width as u16, height as u16);
    if w == 0 || h == 0 {
        return Err(MapPackError::InvalidInput("bitmap width/height must be >= 1".into()));
    }
    let portrait = profile.render.partial_viewport_portrait;
    let landscape = profile.render.partial_viewport_landscape;
    if portrait.is_none() && landscape.is_none() {
        return Err(MapPackError::InvalidInput(
            "profile lacks partial_viewport bounds; full-screen raster forbidden".into(),
        ));
    }
    let fits_portrait = portrait.is_some_and(|vp| w <= vp[0] && h <= vp[1]);
    let fits_landscape = landscape.is_some_and(|vp| w <= vp[0] && h <= vp[1]);
    if !fits_portrait && !fits_landscape {
        return Err(MapPackError::InvalidInput(format!(
            "viewport {w}x{h} exceeds profile partial viewport bounds"
        )));
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub fn pack_micro_bitmap(
    profile: &DeviceProfile,
    start_seq: u8,
    trip_id: u16,
    bitmap_id: u8,
    width: u8,
    height: u8,
    png_bytes: &[u8],
    fmt_override: Option<u8>,
) -> Result<Vec<Vec<u8>>, MapPackError> {
    if profile.render.tier != RenderTier::MicroBitmapPartial {
        return Err(MapPackError::UnsupportedRenderTier {
            expected: RenderTier::MicroBitmapPartial.as_str(),
            actual: profile.render.tier.as_str(),
        });
    }
    check_partial_viewport(profile, width, height)?;

    let max_png = profile
        .render
        .max_png_bytes
        .map(|v| v as usize)
        .unwrap_or(DEFAULT_MAX_PNG_BYTES);
    if png_bytes.is_empty() {
        return Err(MapPackError::InvalidPng("bitmap payload is empty".into()));
    }
    if png_bytes.len() > max_png {
        return Err(MapPackError::PayloadTooLarge {
            actual: png_bytes.len(),
            max: max_png,
        });
    }

    let fmt = match fmt_override {
        Some(FMT_RLE_4C) => FMT_RLE_4C,
        Some(other) if other != FMT_PNG_INDEXED_4C && other != FMT_PNG_INDEXED_16C => {
            return Err(MapPackError::InvalidInput(format!(
                "bitmap fmt {other} must be in 1..=3"
            )));
        }
        override_png_fmt => {
            let info = validate_png_full(png_bytes)?;
            if info.interlace != 0 {
                return Err(MapPackError::InvalidPng(
                    "interlaced (Adam7) PNG unsupported for watch micro-bitmap".into(),
                ));
            }
            if info.width != width as u32 || info.height != height as u32 {
                return Err(MapPackError::InvalidPng(format!(
                    "PNG dimensions {}x{} mismatch requested {width}x{height}",
                    info.width, info.height
                )));
            }
            if info.color_type != 3 {
                return Err(MapPackError::InvalidPng(
                    "micro-bitmap PNG must use indexed color (color_type=3)".into(),
                ));
            }
            let inferred = match info.bit_depth {
                1 | 2 => FMT_PNG_INDEXED_4C,
                4 => FMT_PNG_INDEXED_16C,
                _ => {
                    return Err(MapPackError::InvalidPng(format!(
                        "PNG bit_depth {} exceeds 16-color micro-bitmap cap",
                        info.bit_depth
                    )));
                }
            };
            if let Some(req) = override_png_fmt {
                if req == FMT_PNG_INDEXED_4C && info.bit_depth > 2 {
                    return Err(MapPackError::InvalidPng(
                        "PNG_INDEXED_4C requires bit_depth <= 2".into(),
                    ));
                }
                req
            } else {
                inferred
            }
        }
    };

    let max_wire = MAX_04_BYTES.min(max_raw_wire_bytes(profile));
    if max_wire <= CHUNK_OVERHEAD_BYTES {
        return Err(MapPackError::InvalidInput(
            "transport MTU too small for 0x04 MicroBitmapChunk".into(),
        ));
    }
    let max_chunk_data = (max_wire - CHUNK_OVERHEAD_BYTES).min(MAX_04_CHUNK_BYTES);
    let slices: Vec<&[u8]> = png_bytes.chunks(max_chunk_data).collect();
    let total = u8::try_from(slices.len()).map_err(|_| MapPackError::PayloadTooLarge {
        actual: png_bytes.len(),
        max: max_chunk_data.saturating_mul(u8::MAX as usize),
    })?;

    let mut frames = Vec::with_capacity(slices.len());
    for (idx, chunk_slice) in slices.into_iter().enumerate() {
        let pkt = UwpPacket::MicroBitmapChunk(MicroBitmapChunkPacket {
            seq: start_seq.wrapping_add(idx as u8),
            flags: 0,
            trip_id,
            bitmap_id,
            chunk_idx: idx as u8,
            chunk_total: total,
            width,
            height,
            fmt,
            chunk_data: chunk_slice.to_vec(),
        });
        profile.check_packet_limits(&pkt)?;
        let wire = encode_packet(&pkt)?;
        profile.check_transport_fit(wire.len())?;
        frames.push(wire);
    }
    Ok(frames)
}
