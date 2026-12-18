//! Anti-ZigZag Route Ranker ensuring Card #1 is never slower & more zig-zag than an alternate.

use crate::{decode_polyline6, RouteCandidate};

const DEFAULT_MANEUVER_PENALTY_S: f64 = 12.0;
const MAIN_ROADS_MANEUVER_PENALTY_S: f64 = 25.0;
const SHARP_REVERSAL_DEG: f64 = 75.0;

fn heading_delta_deg(a: f64, b: f64) -> f64 {
    let diff = (a - b).abs() % 360.0;
    diff.min(360.0 - diff)
}

fn geometric_zigzag_turns(polyline6: &str) -> u32 {
    let Ok(pts) = decode_polyline6(polyline6) else {
        return 0;
    };
    if pts.len() < 3 {
        return 0;
    }
    let mut sharp_turns = 0u32;
    let mut anchor = pts[0];
    let mut prev_bearing: Option<f64> = None;
    for &pt in &pts[1..] {
        if anchor.haversine_m(&pt) < 3.0 {
            continue;
        }
        let b = anchor.bearing_deg(&pt);
        if let Some(prev) = prev_bearing {
            if heading_delta_deg(prev, b) >= SHARP_REVERSAL_DEG {
                sharp_turns = sharp_turns.saturating_add(1);
            }
        }
        prev_bearing = Some(b);
        anchor = pt;
    }
    sharp_turns
}

fn maneuver_weight(maneuver_id: u8) -> f64 {
    match maneuver_id {
        4 | 7 => 1.5, // SharpL / SharpR
        8 | 9 => 2.2, // UTurnL / UTurnR
        2 | 3 | 5 | 6 | 10 => 1.0,
        _ => 0.0,
    }
}

pub fn route_zigzag_score(candidate: &RouteCandidate, prefer_main_roads: bool) -> f64 {
    let base_penalty = if prefer_main_roads {
        MAIN_ROADS_MANEUVER_PENALTY_S
    } else {
        DEFAULT_MANEUVER_PENALTY_S
    };
    let turn_units: f64 = candidate
        .steps
        .iter()
        .map(|s| maneuver_weight(s.maneuver_id))
        .sum();
    let geom_turns = geometric_zigzag_turns(&candidate.polyline6) as f64;
    let dist_km = ((candidate.distance_m as f64) / 1_000.0).max(0.25);
    let zigzag_density_bonus = ((turn_units + geom_turns) / dist_km) * (base_penalty * 0.5);
    let last_mile_penalty = if candidate.has_last_mile_walk {
        (candidate.last_mile_walk_m as f64) * 0.8
    } else {
        0.0
    };
    (candidate.duration_s as f64)
        + turn_units * base_penalty
        + geom_turns * (base_penalty * 0.6)
        + zigzag_density_bonus
        + last_mile_penalty
}

pub fn rank_candidates(
    candidates: Vec<RouteCandidate>,
    prefer_main_roads: bool,
) -> Vec<RouteCandidate> {
    let mut scored: Vec<(f64, RouteCandidate)> = candidates
        .into_iter()
        .map(|c| (route_zigzag_score(&c, prefer_main_roads), c))
        .collect();
    scored.sort_by(|(sa, a), (sb, b)| {
        sa.total_cmp(sb)
            .then_with(|| a.duration_s.cmp(&b.duration_s))
            .then_with(|| a.distance_m.cmp(&b.distance_m))
    });
    scored
        .into_iter()
        .enumerate()
        .map(|(idx, (_, mut cand))| {
            cand.index = idx as u32;
            cand
        })
        .collect()
}
