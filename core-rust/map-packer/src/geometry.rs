//! Polyline6 decoding, local tangent projection, Douglas-Peucker simplifier & Liang-Barsky 2D clipper.

use crate::MapPackError;

const EARTH_RADIUS_M: f64 = 6_371_000.0;
const MAX_POLYLINE_POINTS: usize = 100_000;

pub type LatLon = (f64, f64);
pub type GeoSegment = (LatLon, LatLon);

pub(crate) fn validate_wgs84(lat: f64, lon: f64, label: &str) -> Result<(), MapPackError> {
    if !lat.is_finite()
        || !lon.is_finite()
        || !(-90.0..=90.0).contains(&lat)
        || !(-180.0..=180.0).contains(&lon)
    {
        return Err(MapPackError::InvalidInput(format!(
            "{label} ({lat}, {lon}) out of valid WGS-84 range"
        )));
    }
    Ok(())
}

pub fn decode_polyline6(encoded: &str) -> Result<Vec<LatLon>, MapPackError> {
    if encoded.is_empty() {
        return Err(MapPackError::InvalidInput("polyline6 is empty".into()));
    }
    let bytes = encoded.as_bytes();
    let mut idx = 0usize;
    let (mut lat_e6, mut lon_e6) = (0i64, 0i64);
    let mut pts = Vec::new();

    while idx < bytes.len() {
        if pts.len() >= MAX_POLYLINE_POINTS {
            return Err(MapPackError::InvalidInput(
                "polyline6 exceeds maximum supported point count".into(),
            ));
        }
        let dlat = decode_varint(bytes, &mut idx)?;
        if idx >= bytes.len() {
            return Err(MapPackError::InvalidInput(
                "polyline6 truncated before longitude delta".into(),
            ));
        }
        let dlon = decode_varint(bytes, &mut idx)?;
        lat_e6 = lat_e6
            .checked_add(dlat)
            .ok_or_else(|| MapPackError::InvalidInput("polyline6 latitude overflow".into()))?;
        lon_e6 = lon_e6
            .checked_add(dlon)
            .ok_or_else(|| MapPackError::InvalidInput("polyline6 longitude overflow".into()))?;
        if !(-90_000_000..=90_000_000).contains(&lat_e6)
            || !(-180_000_000..=180_000_000).contains(&lon_e6)
        {
            return Err(MapPackError::InvalidInput(
                "polyline6 point out of WGS-84 bounds".into(),
            ));
        }
        pts.push(((lat_e6 as f64) / 1_000_000.0, (lon_e6 as f64) / 1_000_000.0));
    }
    Ok(pts)
}

fn decode_varint(bytes: &[u8], idx: &mut usize) -> Result<i64, MapPackError> {
    let mut result: u64 = 0;
    let mut shift: u32 = 0;
    loop {
        if *idx >= bytes.len() {
            return Err(MapPackError::InvalidInput("polyline6 truncated varint".into()));
        }
        let b = bytes[*idx];
        *idx += 1;
        if !(63..=126).contains(&b) {
            return Err(MapPackError::InvalidInput(format!("polyline6 invalid byte 0x{b:02X}")));
        }
        let chunk = (b - 63) as u64;
        if shift >= 60 {
            return Err(MapPackError::InvalidInput("polyline6 varint overflow".into()));
        }
        result |= (chunk & 0x1F) << shift;
        shift += 5;
        if (chunk & 0x20) == 0 {
            break;
        }
    }
    Ok(if (result & 1) != 0 {
        !(result >> 1) as i64
    } else {
        (result >> 1) as i64
    })
}

pub(crate) fn project_meters(origin: LatLon, pt: LatLon) -> (f64, f64) {
    let dlat = (pt.0 - origin.0).to_radians();
    let mut dlon_deg = (pt.1 - origin.1).rem_euclid(360.0);
    if dlon_deg > 180.0 {
        dlon_deg -= 360.0;
    }
    let cos_lat = origin.0.to_radians().cos().max(1e-6);
    (dlon_deg.to_radians() * EARTH_RADIUS_M * cos_lat, dlat * EARTH_RADIUS_M)
}

pub(crate) fn to_local_xy(
    origin: LatLon,
    pt: LatLon,
    heading_up_deg: Option<u16>,
) -> Result<(f64, f64), MapPackError> {
    validate_wgs84(pt.0, pt.1, "vector coordinate")?;
    let (east_m, north_m) = project_meters(origin, pt);
    if let Some(hdg) = heading_up_deg {
        let (sin_h, cos_h) = (hdg as f64).to_radians().sin_cos();
        Ok((east_m * cos_h - north_m * sin_h, east_m * sin_h + north_m * cos_h))
    } else {
        Ok((east_m, north_m))
    }
}

pub(crate) fn seg_dist_2d(pt: (f64, f64), start: (f64, f64), end: (f64, f64)) -> f64 {
    let (px, py) = (pt.0 - start.0, pt.1 - start.1);
    let (ex, ey) = (end.0 - start.0, end.1 - start.1);
    let len_sq = ex * ex + ey * ey;
    let d = if len_sq <= 1e-12 {
        px.hypot(py)
    } else {
        let t = ((px * ex + py * ey) / len_sq).clamp(0.0, 1.0);
        (px - t * ex).hypot(py - t * ey)
    };
    if d.is_finite() { d } else { 0.0 }
}

fn dp_indices<F: Fn(usize, usize, usize) -> f64>(n: usize, epsilon: f64, dist_fn: F) -> Vec<usize> {
    if n <= 2 || !epsilon.is_finite() || epsilon <= 0.0 {
        return (0..n).collect();
    }
    let mut keep = vec![false; n];
    keep[0] = true;
    keep[n - 1] = true;
    let mut stack = vec![(0usize, n - 1)];
    while let Some((lo, hi)) = stack.pop() {
        if hi <= lo + 1 {
            continue;
        }
        let (mut best_idx, mut best_dist) = (lo, -1.0f64);
        for i in (lo + 1)..hi {
            let d = dist_fn(i, lo, hi);
            if d > best_dist {
                best_dist = d;
                best_idx = i;
            }
        }
        if best_dist > epsilon && best_idx > lo && best_idx < hi {
            keep[best_idx] = true;
            stack.push((lo, best_idx));
            stack.push((best_idx, hi));
        }
    }
    keep.into_iter().enumerate().filter_map(|(i, k)| k.then_some(i)).collect()
}

pub(crate) fn simplify_generic<T: Copy, F: Fn(usize, usize, usize) -> f64>(
    pts: &[T],
    max_pts: usize,
    dist_fn: F,
) -> Vec<T> {
    if max_pts == 0 || pts.is_empty() {
        return Vec::new();
    }
    if pts.len() <= max_pts {
        return pts.to_vec();
    }
    if max_pts == 1 {
        return vec![pts[0]];
    }
    if max_pts == 2 {
        return vec![pts[0], pts[pts.len() - 1]];
    }

    let (mut lo, mut hi) = (0.0f64, 1.0f64);
    let mut best = dp_indices(pts.len(), hi, &dist_fn);
    while best.len() > max_pts && hi < 1e7 {
        lo = hi;
        hi *= 2.0;
        best = dp_indices(pts.len(), hi, &dist_fn);
    }
    if best.len() <= max_pts {
        for _ in 0..24 {
            let mid = 0.5 * (lo + hi);
            let cand = dp_indices(pts.len(), mid, &dist_fn);
            if cand.len() <= max_pts {
                best = cand;
                hi = mid;
            } else {
                lo = mid;
            }
        }
        return best.into_iter().map(|i| pts[i]).collect();
    }
    let last_idx = (pts.len() - 1) as u128;
    let denom = (max_pts - 1) as u128;
    (0..max_pts)
        .map(|k| {
            let idx = if k == max_pts - 1 {
                pts.len() - 1
            } else {
                (((k as u128) * last_idx) / denom) as usize
            };
            pts[idx]
        })
        .collect()
}

pub fn douglas_peucker(pts: &[LatLon], epsilon_m: f64) -> Vec<LatLon> {
    let keep = dp_indices(pts.len(), epsilon_m, |i, lo, hi| {
        let p = project_meters(pts[lo], pts[i]);
        let e = project_meters(pts[lo], pts[hi]);
        seg_dist_2d(p, (0.0, 0.0), e)
    });
    keep.into_iter().map(|i| pts[i]).collect()
}

pub fn simplify_to_max_points(pts: &[LatLon], max_pts: usize) -> Vec<LatLon> {
    simplify_generic(pts, max_pts, |i, lo, hi| {
        let p = project_meters(pts[lo], pts[i]);
        let e = project_meters(pts[lo], pts[hi]);
        seg_dist_2d(p, (0.0, 0.0), e)
    })
}

/// Liang-Barsky exact 2D segment clip against `[-half, +half]^2` (preserves bearing, drops outside).
pub(crate) fn clip_segment_box(
    p0: (f64, f64),
    p1: (f64, f64),
    half: f64,
) -> Option<((f64, f64), (f64, f64))> {
    let (dx, dy) = (p1.0 - p0.0, p1.1 - p0.1);
    let edges = [
        (-dx, p0.0 + half),
        (dx, half - p0.0),
        (-dy, p0.1 + half),
        (dy, half - p0.1),
    ];
    let (mut t0, mut t1) = (0.0f64, 1.0f64);
    for (p, q) in edges {
        if p == 0.0 {
            if q < 0.0 {
                return None;
            }
        } else {
            let r = q / p;
            if p < 0.0 {
                if r > t1 {
                    return None;
                }
                if r > t0 {
                    t0 = r;
                }
            } else {
                if r < t0 {
                    return None;
                }
                if r < t1 {
                    t1 = r;
                }
            }
        }
    }
    Some(((p0.0 + t0 * dx, p0.1 + t0 * dy), (p0.0 + t1 * dx, p0.1 + t1 * dy)))
}

pub(crate) fn clip_polyline_to_box(pts: &[(f64, f64)], half: f64) -> Vec<(f64, f64)> {
    if pts.len() == 1 {
        let p = pts[0];
        return if p.0.abs() <= half && p.1.abs() <= half { vec![p] } else { Vec::new() };
    }
    let mut out: Vec<(f64, f64)> = Vec::new();
    for seg in pts.windows(2) {
        if let Some((c0, c1)) = clip_segment_box(seg[0], seg[1], half) {
            if out.last().is_none_or(|&(lx, ly)| (lx - c0.0).hypot(ly - c0.1) > 1e-4) {
                out.push(c0);
            }
            if (c1.0 - c0.0).hypot(c1.1 - c0.1) > 1e-4 {
                out.push(c1);
            }
        }
    }
    out
}
