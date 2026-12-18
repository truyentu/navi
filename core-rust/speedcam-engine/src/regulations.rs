//! Offline local VN route regulation checker (`0 ms`): Odd/Even `P.131b/c` & peak hours (UTC+7).

use std::collections::BTreeMap;

pub const ZONE_FLAG_RESIDENTIAL: u8 = 1 << 0;
pub const ZONE_FLAG_NO_LEFT_TURN: u8 = 1 << 1;
pub const ZONE_FLAG_NO_RIGHT_TURN: u8 = 1 << 2;
pub const ZONE_FLAG_NO_OVERTAKING: u8 = 1 << 3;
pub const ZONE_FLAG_ODD_EVEN_BAN: u8 = 1 << 4;
pub const ZONE_FLAG_PEAK_HOUR_BAN: u8 = 1 << 5;
const VN_UTC_OFFSET_SEC: i64 = 7 * 3_600;
const METERS_PER_DEG_LAT: f64 = 111_320.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VnDateTime {
    pub year: i32,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TimeWindowMinutes {
    pub start_min: u16,
    pub end_min: u16,
}

impl TimeWindowMinutes {
    pub fn contains(self, minute_of_day: u16) -> bool {
        let s = self.start_min % 1_440;
        let e = self.end_min % 1_440;
        let m = minute_of_day % 1_440;
        if s == e {
            true
        } else if s < e {
            m >= s && m < e
        } else {
            m >= s || m < e
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RegulationZoneKind {
    OddDayParkingBanP131b,
    EvenDayParkingBanP131c,
    PeakHourCarBan(TimeWindowMinutes),
    ResidentialSpeedZone,
    NoLeftTurn,
    NoRightTurn,
    NoOvertaking,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RegulationRule {
    pub code: String,
    pub severity: u8,
    pub summary_vi: String,
    pub lat: f64,
    pub lon: f64,
    pub radius_m: f64,
    pub kind: RegulationZoneKind,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RegulationNotice {
    pub code: String,
    pub severity: u8,
    pub summary_vi: String,
    pub active_now: bool,
}

/// Converts Unix `epoch_sec` to local Vietnam wall clock (UTC+7) using Howard Hinnant's algorithm.
pub fn vn_local_datetime(epoch_sec: i64) -> VnDateTime {
    let local_sec = epoch_sec.saturating_add(VN_UTC_OFFSET_SEC);
    let days = local_sec.div_euclid(86_400);
    let sec_of_day = local_sec.rem_euclid(86_400) as u32;
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let mut y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    if m <= 2 {
        y += 1;
    }
    VnDateTime {
        year: y.clamp(i32::MIN as i64, i32::MAX as i64) as i32,
        month: m as u8,
        day: d as u8,
        hour: (sec_of_day / 3_600) as u8,
        minute: ((sec_of_day % 3_600) / 60) as u8,
    }
}

fn decode_polyline6_local(encoded: &str) -> Vec<(f64, f64)> {
    let bytes = encoded.as_bytes();
    let mut idx = 0usize;
    let (mut lat, mut lon) = (0i64, 0i64);
    let mut pts = Vec::new();
    while idx < bytes.len() {
        let mut pair = [0i64; 2];
        for slot in &mut pair {
            let mut result = 0u64;
            let mut shift = 0u32;
            loop {
                if idx >= bytes.len() || shift >= 60 || !(63..=126).contains(&bytes[idx]) {
                    return Vec::new();
                }
                let chunk = (bytes[idx] - 63) as u64;
                idx += 1;
                result |= (chunk & 0x1F) << shift;
                shift += 5;
                if chunk < 0x20 {
                    break;
                }
            }
            *slot = if (result & 1) != 0 {
                !((result >> 1) as i64)
            } else {
                (result >> 1) as i64
            };
        }
        let (Some(nlat), Some(nlon)) = (lat.checked_add(pair[0]), lon.checked_add(pair[1])) else {
            return Vec::new();
        };
        lat = nlat;
        lon = nlon;
        let (flat, flon) = ((lat as f64) * 1e-6, (lon as f64) * 1e-6);
        if !(-90.0..=90.0).contains(&flat) || !(-180.0..=180.0).contains(&flon) {
            return Vec::new();
        }
        pts.push((flat, flon));
    }
    pts
}

fn point_to_segment_dist_m(p: (f64, f64), a: (f64, f64), b: (f64, f64)) -> f64 {
    let cos_lat = p.0.to_radians().cos().abs().max(0.05);
    let ax = (((a.1 - p.1) + 540.0).rem_euclid(360.0) - 180.0) * METERS_PER_DEG_LAT * cos_lat;
    let ay = (a.0 - p.0) * METERS_PER_DEG_LAT;
    let bx = (((b.1 - p.1) + 540.0).rem_euclid(360.0) - 180.0) * METERS_PER_DEG_LAT * cos_lat;
    let by = (b.0 - p.0) * METERS_PER_DEG_LAT;
    let dx = bx - ax;
    let dy = by - ay;
    let len_sq = dx * dx + dy * dy;
    let t = if len_sq <= 1e-9 {
        0.0
    } else {
        (-(ax * dx + ay * dy) / len_sq).clamp(0.0, 1.0)
    };
    (ax + t * dx).hypot(ay + t * dy)
}

fn route_intersects_circle(route: &[(f64, f64)], lat: f64, lon: f64, radius_m: f64) -> bool {
    if route.is_empty()
        || !lat.is_finite()
        || !lon.is_finite()
        || !radius_m.is_finite()
        || radius_m <= 0.0
    {
        return false;
    }
    if route.len() == 1 {
        return point_to_segment_dist_m((lat, lon), route[0], route[0]) <= radius_m;
    }
    route
        .windows(2)
        .any(|w| point_to_segment_dist_m((lat, lon), w[0], w[1]) <= radius_m)
}

/// Checks local VN regulations along a `polyline6` in `0 ms` completely offline.
pub fn check_route_regulations(
    polyline6: &str,
    epoch_sec: i64,
    rules: &[RegulationRule],
) -> (Vec<RegulationNotice>, u8) {
    let route = decode_polyline6_local(polyline6);
    if route.is_empty() {
        return (Vec::new(), 0);
    }
    let dt = vn_local_datetime(epoch_sec);
    let minute_of_day = (dt.hour as u16) * 60 + (dt.minute as u16);
    let mut index_by_code: BTreeMap<String, usize> = BTreeMap::new();
    let mut notices: Vec<RegulationNotice> = Vec::new();
    let mut zone_flags = 0u8;

    for rule in rules {
        if !route_intersects_circle(&route, rule.lat, rule.lon, rule.radius_m) {
            continue;
        }
        let (active_now, flag_bit) = match rule.kind {
            RegulationZoneKind::OddDayParkingBanP131b => ((dt.day % 2) == 1, ZONE_FLAG_ODD_EVEN_BAN),
            RegulationZoneKind::EvenDayParkingBanP131c => (dt.day.is_multiple_of(2), ZONE_FLAG_ODD_EVEN_BAN),
            RegulationZoneKind::PeakHourCarBan(win) => {
                (win.contains(minute_of_day), ZONE_FLAG_PEAK_HOUR_BAN)
            }
            RegulationZoneKind::ResidentialSpeedZone => (true, ZONE_FLAG_RESIDENTIAL),
            RegulationZoneKind::NoLeftTurn => (true, ZONE_FLAG_NO_LEFT_TURN),
            RegulationZoneKind::NoRightTurn => (true, ZONE_FLAG_NO_RIGHT_TURN),
            RegulationZoneKind::NoOvertaking => (true, ZONE_FLAG_NO_OVERTAKING),
        };
        if active_now {
            zone_flags |= flag_bit;
        }
        if let Some(&idx) = index_by_code.get(&rule.code) {
            notices[idx].active_now |= active_now;
            notices[idx].severity = notices[idx].severity.max(rule.severity);
        } else {
            index_by_code.insert(rule.code.clone(), notices.len());
            notices.push(RegulationNotice {
                code: rule.code.clone(),
                severity: rule.severity,
                summary_vi: rule.summary_vi.clone(),
                active_now,
            });
        }
    }
    (notices, zone_flags)
}
