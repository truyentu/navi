//! `0x03 VectorPolylineFrame` Int8 packer (`200-600 B`, viewport-clipped & simplified).

use uwp_codec_scheduler::packets::{
    SideSegment, VectorPoi, VectorPoint, VectorPolylineFramePacket, MAX_03_BYTES, MAX_03_POIS,
    MAX_03_ROUTE_PTS, MAX_03_SIDE_SEGS, MIN_03_BYTES,
};
use uwp_codec_scheduler::{encode_packet, DeviceProfile, RenderTier, UwpPacket};

pub use crate::geometry::{
    decode_polyline6, douglas_peucker, simplify_to_max_points, GeoSegment, LatLon,
};
use crate::geometry::{
    clip_polyline_to_box, clip_segment_box, seg_dist_2d, simplify_generic, to_local_xy,
    validate_wgs84,
};
use crate::{max_raw_wire_bytes, MapPackError};

const HEADING_UP_HINT_FLAG: u8 = 0x01;

fn quantize_xy(xy: (f64, f64), scale_m: f64) -> (i8, i8) {
    (
        (xy.0 / scale_m).round().clamp(-127.0, 127.0) as i8,
        (xy.1 / scale_m).round().clamp(-127.0, 127.0) as i8,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn pack_vector_frame(
    profile: &DeviceProfile,
    seq: u8,
    scale_cm_per_unit: u16,
    origin: Option<LatLon>,
    heading_up_deg: Option<u16>,
    polyline6: &str,
    side_segs: &[GeoSegment],
    pois: &[(f64, f64, u8)],
) -> Result<Vec<u8>, MapPackError> {
    if profile.render.tier != RenderTier::VectorCanvas {
        return Err(MapPackError::UnsupportedRenderTier {
            expected: RenderTier::VectorCanvas.as_str(),
            actual: profile.render.tier.as_str(),
        });
    }
    if scale_cm_per_unit == 0 {
        return Err(MapPackError::InvalidInput("scale_cm_per_unit must be >= 1".into()));
    }
    if let Some(hdg) = heading_up_deg {
        if hdg >= 360 {
            return Err(MapPackError::InvalidInput(format!(
                "heading_up_deg {hdg} must be in 0..360"
            )));
        }
    }
    if let Some((lat, lon)) = origin {
        validate_wgs84(lat, lon, "origin")?;
    }

    let raw_pts = decode_polyline6(polyline6)?;
    let frame_origin = origin.unwrap_or(raw_pts[0]);
    let scale_m = (scale_cm_per_unit as f64) / 100.0;
    let half_m = 127.0 * scale_m;

    let profile_max_pts = profile
        .render
        .max_vector_pts
        .map(|v| v as usize)
        .unwrap_or(MAX_03_ROUTE_PTS)
        .min(MAX_03_ROUTE_PTS);
    if profile_max_pts == 0 {
        return Err(MapPackError::InvalidInput("profile max_vector_pts is 0".into()));
    }

    let wire_budget = MAX_03_BYTES.min(max_raw_wire_bytes(profile));
    if wire_budget < MIN_03_BYTES {
        return Err(MapPackError::PayloadTooLarge {
            actual: MIN_03_BYTES,
            max: wire_budget,
        });
    }

    // Validate all POIs; keep only in-viewport POIs (no phantom edge cameras).
    let mut q_pois = Vec::with_capacity(pois.len().min(MAX_03_POIS));
    for &(lat, lon, cam_type) in pois {
        if cam_type > 4 {
            return Err(MapPackError::InvalidInput(format!(
                "poi cam_type {cam_type} must be in 0..=4"
            )));
        }
        let xy = to_local_xy(frame_origin, (lat, lon), heading_up_deg)?;
        if xy.0.abs() <= half_m && xy.1.abs() <= half_m && q_pois.len() < MAX_03_POIS {
            let (x, y) = quantize_xy(xy, scale_m);
            q_pois.push(VectorPoi { x, y, cam_type });
        }
    }
    if MIN_03_BYTES + q_pois.len() * 3 > wire_budget {
        q_pois.truncate((wire_budget - MIN_03_BYTES) / 3);
    }
    let remaining_after_pois = wire_budget - MIN_03_BYTES - q_pois.len() * 3;
    let route_cap = profile_max_pts.min(remaining_after_pois / 2);
    if route_cap == 0 {
        return Err(MapPackError::PayloadTooLarge {
            actual: MIN_03_BYTES + q_pois.len() * 3 + 2,
            max: wire_budget,
        });
    }

    // Project -> clip to visible viewport -> simplify inside viewport -> quantize.
    let mut local_route = Vec::with_capacity(raw_pts.len());
    for pt in raw_pts {
        local_route.push(to_local_xy(frame_origin, pt, heading_up_deg)?);
    }
    let clipped = clip_polyline_to_box(&local_route, half_m);
    let simplified = simplify_generic(&clipped, route_cap, |i, lo, hi| {
        seg_dist_2d(clipped[i], clipped[lo], clipped[hi])
    });
    let mut route_pts: Vec<VectorPoint> = Vec::with_capacity(simplified.len());
    for xy in simplified {
        let (x, y) = quantize_xy(xy, scale_m);
        let vp = VectorPoint { x, y };
        if route_pts.last().copied() != Some(vp) {
            route_pts.push(vp);
        }
    }

    let remaining_for_segs = remaining_after_pois.saturating_sub(route_pts.len() * 2);
    let max_segs = MAX_03_SIDE_SEGS.min(remaining_for_segs / 4);
    let mut q_segs = Vec::with_capacity(side_segs.len().min(max_segs));
    for &(p1, p2) in side_segs {
        let l1 = to_local_xy(frame_origin, p1, heading_up_deg)?;
        let l2 = to_local_xy(frame_origin, p2, heading_up_deg)?;
        if q_segs.len() >= max_segs {
            continue;
        }
        if let Some((c1, c2)) = clip_segment_box(l1, l2, half_m) {
            let (x1, y1) = quantize_xy(c1, scale_m);
            let (x2, y2) = quantize_xy(c2, scale_m);
            if x1 != x2 || y1 != y2 {
                q_segs.push(SideSegment { x1, y1, x2, y2 });
            }
        }
    }

    let flags = if heading_up_deg.is_some() { HEADING_UP_HINT_FLAG } else { 0 };
    let pkt = UwpPacket::VectorPolylineFrame(VectorPolylineFramePacket {
        seq,
        flags,
        scale_cm_per_unit,
        origin_dx_m: 0,
        origin_dy_m: 0,
        route_pts,
        side_segs: q_segs,
        pois: q_pois,
    });
    profile.check_packet_limits(&pkt)?;
    let wire = encode_packet(&pkt)?;
    profile.check_transport_fit(wire.len())?;
    Ok(wire)
}

pub fn pack_vector_frame_simple(
    profile: &DeviceProfile,
    seq: u8,
    scale_cm_per_unit: u16,
    polyline6: &str,
) -> Result<Vec<u8>, MapPackError> {
    pack_vector_frame(profile, seq, scale_cm_per_unit, None, None, polyline6, &[], &[])
}
