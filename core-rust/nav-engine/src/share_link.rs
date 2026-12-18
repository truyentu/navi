//! Share Link parser (`/maps/dir/...`, single point, Apple Maps, `geo:`) & VN query normalizer.

use crate::{GeoPoint, NavError};

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((hi << 4) | lo);
                i += 3;
                continue;
            }
        }
        out.push(if bytes[i] == b'+' { b' ' } else { bytes[i] });
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn parse_lat_lon_pair(raw: &str) -> Option<GeoPoint> {
    let clean = raw
        .trim()
        .trim_start_matches('@')
        .split(['?', '(', ';', '/', '#'])
        .next()?
        .trim();
    let mut parts = clean.split(',');
    let lat: f64 = parts.next()?.trim().parse().ok()?;
    let lon: f64 = parts.next()?.trim().parse().ok()?;
    let pt = GeoPoint { lat, lon };
    pt.is_valid().then_some(pt)
}

fn is_null_island(pt: GeoPoint) -> bool {
    pt.lat.abs() < 1e-7 && pt.lon.abs() < 1e-7
}

fn push_unique_consecutive(points: &mut Vec<GeoPoint>, pt: GeoPoint) {
    let dup = points
        .last()
        .is_some_and(|p| (p.lat - pt.lat).abs() < 1e-7 && (p.lon - pt.lon).abs() < 1e-7);
    if !dup {
        points.push(pt);
    }
}

fn parse_query_params(query: &str) -> Vec<(String, String)> {
    query
        .split('&')
        .filter_map(|pair| {
            let (k, v) = pair.split_once('=')?;
            Some((k.to_ascii_lowercase(), percent_decode(v)))
        })
        .collect()
}

fn parse_bang_3d4d(url: &str) -> Vec<GeoPoint> {
    let mut out = Vec::new();
    let mut rest = url;
    while let Some(pos3d) = rest.find("!3d") {
        let after3d = &rest[pos3d + 3..];
        let Some(pos4d) = after3d.find("!4d") else {
            break;
        };
        let lat_str = &after3d[..pos4d];
        let after4d = &after3d[pos4d + 3..];
        let lon_end = after4d
            .find(|c: char| !c.is_ascii_digit() && c != '.' && c != '-')
            .unwrap_or(after4d.len());
        if let (Ok(lat), Ok(lon)) = (lat_str.parse::<f64>(), after4d[..lon_end].parse::<f64>()) {
            let pt = GeoPoint { lat, lon };
            if pt.is_valid() {
                push_unique_consecutive(&mut out, pt);
                rest = &after4d[lon_end..];
                continue;
            }
        }
        rest = after3d;
    }
    out
}

pub fn parse_share_link(raw_url: &str) -> Result<Vec<GeoPoint>, NavError> {
    let trimmed = raw_url.trim().split('#').next().unwrap_or("").trim();
    if trimmed.is_empty() {
        return Err(NavError::RouteNoPath);
    }
    let mut points = Vec::new();

    // 1. geo:lat,lon?q=... (RFC 3986 case-insensitive scheme; skip Android placeholder geo:0,0 when q= has coords).
    if trimmed
        .as_bytes()
        .get(..4)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(b"geo:"))
    {
        let rest = &trimmed[4..];
        let body_pt = parse_lat_lon_pair(rest);
        let mut q_pts = Vec::new();
        if let Some((_, query)) = rest.split_once('?') {
            for (k, v) in parse_query_params(query) {
                if k == "q" {
                    if let Some(pt) = parse_lat_lon_pair(&v) {
                        push_unique_consecutive(&mut q_pts, pt);
                    }
                }
            }
        }
        if let Some(pt) = body_pt {
            if q_pts.is_empty() || !is_null_island(pt) {
                push_unique_consecutive(&mut points, pt);
            }
        }
        for pt in q_pts {
            push_unique_consecutive(&mut points, pt);
        }
        return if points.is_empty() {
            Err(NavError::RouteNoPath)
        } else {
            Ok(points)
        };
    }

    let (path_part, query_part) = trimmed.split_once('?').unwrap_or((trimmed, ""));
    let params = parse_query_params(query_part);

    // 2. Google Maps /maps/dir/<p1>/<p2>/...
    if let Some(dir_idx) = path_part.find("/maps/dir/") {
        let segs = &path_part[dir_idx + "/maps/dir/".len()..];
        for seg in segs.split('/') {
            let decoded = percent_decode(seg);
            if decoded.starts_with('@') {
                continue;
            }
            if let Some(pt) = parse_lat_lon_pair(&decoded) {
                push_unique_consecutive(&mut points, pt);
            }
        }
    }

    // 3. Query parameters: origin / saddr, waypoints, destination / daddr
    for key in ["origin", "saddr"] {
        for (k, v) in &params {
            if k == key {
                if let Some(pt) = parse_lat_lon_pair(v) {
                    push_unique_consecutive(&mut points, pt);
                }
            }
        }
    }
    for (k, v) in &params {
        if k == "waypoints" {
            for wp in v.split('|') {
                if let Some(pt) = parse_lat_lon_pair(wp) {
                    push_unique_consecutive(&mut points, pt);
                }
            }
        }
    }
    for key in ["destination", "daddr"] {
        for (k, v) in &params {
            if k == key {
                if let Some(pt) = parse_lat_lon_pair(v) {
                    push_unique_consecutive(&mut points, pt);
                }
            }
        }
    }

    // 4. Single-point fallbacks: !3d!4d, ?query=, ?ll=, ?q=, @lat,lon
    if points.is_empty() {
        for pt in parse_bang_3d4d(trimmed) {
            push_unique_consecutive(&mut points, pt);
        }
    }
    if points.is_empty() {
        for key in ["query", "ll", "q"] {
            for (k, v) in &params {
                if k == key {
                    if let Some(pt) = parse_lat_lon_pair(v) {
                        push_unique_consecutive(&mut points, pt);
                    }
                }
            }
        }
    }
    if points.is_empty() {
        if let Some(at_idx) = path_part.find('@') {
            if let Some(pt) = parse_lat_lon_pair(&path_part[at_idx + 1..]) {
                push_unique_consecutive(&mut points, pt);
            }
        }
    }

    if points.is_empty() {
        Err(NavError::RouteNoPath)
    } else {
        Ok(points)
    }
}

fn fold_vn_char(c: char) -> Option<char> {
    match c {
        'đ' | 'Đ' => Some('d'),
        'à' | 'á' | 'ạ' | 'ả' | 'ã' | 'â' | 'ầ' | 'ấ' | 'ậ' | 'ẩ' | 'ẫ' | 'ă' | 'ằ' | 'ắ' | 'ặ'
        | 'ẳ' | 'ẵ' | 'À' | 'Á' | 'Ạ' | 'Ả' | 'Ã' | 'Â' | 'Ầ' | 'Ấ' | 'Ậ' | 'Ẩ' | 'Ẫ' | 'Ă'
        | 'Ằ' | 'Ắ' | 'Ặ' | 'Ẳ' | 'Ẵ' => Some('a'),
        'è' | 'é' | 'ẹ' | 'ẻ' | 'ẽ' | 'ê' | 'ề' | 'ế' | 'ệ' | 'ể' | 'ễ' | 'È' | 'É' | 'Ẹ' | 'Ẻ'
        | 'Ẽ' | 'Ê' | 'Ề' | 'Ế' | 'Ệ' | 'Ể' | 'Ễ' => Some('e'),
        'ì' | 'í' | 'ị' | 'ỉ' | 'ĩ' | 'Ì' | 'Í' | 'Ị' | 'Ỉ' | 'Ĩ' => Some('i'),
        'ò' | 'ó' | 'ọ' | 'ỏ' | 'õ' | 'ô' | 'ồ' | 'ố' | 'ộ' | 'ổ' | 'ỗ' | 'ơ' | 'ờ' | 'ớ' | 'ợ'
        | 'ở' | 'ỡ' | 'Ò' | 'Ó' | 'Ọ' | 'Ỏ' | 'Õ' | 'Ô' | 'Ồ' | 'Ố' | 'Ộ' | 'Ổ' | 'Ỗ' | 'Ơ'
        | 'Ờ' | 'Ớ' | 'Ợ' | 'Ở' | 'Ỡ' => Some('o'),
        'ù' | 'ú' | 'ụ' | 'ủ' | 'ũ' | 'ư' | 'ừ' | 'ứ' | 'ự' | 'ử' | 'ữ' | 'Ù' | 'Ú' | 'Ụ' | 'Ủ'
        | 'Ũ' | 'Ư' | 'Ừ' | 'Ứ' | 'Ự' | 'Ử' | 'Ữ' => Some('u'),
        'ỳ' | 'ý' | 'ỵ' | 'ỷ' | 'ỹ' | 'Ỳ' | 'Ý' | 'Ỵ' | 'Ỷ' | 'Ỹ' => Some('y'),
        '\u{0300}'..='\u{036F}' => None,
        '—' | '–' => Some('-'),
        other => Some(other.to_ascii_lowercase()),
    }
}

/// Normalizes Vietnamese search queries (`đ -> d`, full diacritic folding, multi-slash alley cleanup).
pub fn normalize_vn_query(raw_query: &str) -> String {
    let folded: String = raw_query.chars().filter_map(fold_vn_char).collect();
    let mut collapsed = String::with_capacity(folded.len());
    let mut last_space = true;
    for ch in folded.chars() {
        if ch.is_whitespace() {
            if !last_space {
                collapsed.push(' ');
                last_space = true;
            }
        } else {
            collapsed.push(ch);
            last_space = false;
        }
    }
    let trimmed = collapsed.trim();
    // Collapse spaces around `/` inside multi-slash alley tokens (e.g. "189 / 11A / 2" -> "189/11a/2").
    let chars: Vec<char> = trimmed.chars().collect();
    let mut out = String::with_capacity(trimmed.len());
    let mut i = 0;
    while i < chars.len() {
        let next_after_slash_is_digit = i + 2 < chars.len()
            && chars[i + 1] == '/'
            && (chars[i + 2].is_ascii_digit()
                || (chars[i + 2] == ' ' && i + 3 < chars.len() && chars[i + 3].is_ascii_digit()));
        if chars[i] == ' '
            && i > 0
            && chars[i - 1].is_ascii_alphanumeric()
            && next_after_slash_is_digit
        {
            i += 1;
            continue;
        }
        if chars[i] == '/'
            && i + 2 < chars.len()
            && chars[i + 1] == ' '
            && chars[i + 2].is_ascii_digit()
        {
            out.push('/');
            i += 2;
            continue;
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}
