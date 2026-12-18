//! 3-Tier Anti-442 Fallback (`35m -> 150m -> 400m + WalkLastMile`) & Online->Offline `< 200ms`.

use std::time::Instant;

use crate::{
    decode_polyline6, rank_candidates, GeoPoint, NavError, RouteCandidate, RoutePlanResult,
    RouteRequest, RouteStep, TravelMode, MANEUVER_WALK_LAST_MILE, REROUTE_HEADING_TOLERANCE_DEG,
};

const TIER1_RADIUS_M: u16 = 35;
const TIER2_RADIUS_M: u16 = 150;
const TIER3_RADIUS_M: u16 = 400;
const LAST_MILE_TRIGGER_M: f64 = 20.0;

#[derive(Debug, Clone, PartialEq)]
pub struct ProviderQuery {
    pub request: RouteRequest,
    pub snap_radius_m: u16,
    pub destination_only_penalty: u16,
    pub private_access_penalty: u16,
    pub use_tracks: f32,
    pub maneuver_penalty_s: u16,
    pub heading_tolerance_deg: Option<u16>,
}

pub trait RouteProvider {
    fn query(&self, query: &ProviderQuery) -> Result<Vec<RouteCandidate>, NavError>;
}

#[derive(Debug, Clone, PartialEq)]
pub struct HybridPlanOutcome {
    pub plan: RoutePlanResult,
    pub fallback_elapsed_ms: Option<u64>,
    pub anti_442_tier_used: u8,
}

pub struct HybridRouter<On, Off> {
    online: On,
    offline: Option<Off>,
}

fn validate_request(req: &RouteRequest) -> Result<(), NavError> {
    if !req.origin.is_valid()
        || !req.destination.is_valid()
        || !req.via_points.iter().all(GeoPoint::is_valid)
    {
        return Err(NavError::RouteNoPath);
    }
    Ok(())
}

fn build_tier_query(req: &RouteRequest, tier: u8) -> ProviderQuery {
    let maneuver_penalty_s = if req.prefer_main_roads { 25 } else { 12 };
    let heading_tolerance_deg = req.heading_deg.map(|_| REROUTE_HEADING_TOLERANCE_DEG);
    match tier {
        1 => ProviderQuery {
            request: req.clone(),
            snap_radius_m: TIER1_RADIUS_M,
            destination_only_penalty: 500,
            private_access_penalty: 450,
            use_tracks: 0.0,
            maneuver_penalty_s,
            heading_tolerance_deg,
        },
        2 => ProviderQuery {
            request: req.clone(),
            snap_radius_m: TIER2_RADIUS_M,
            destination_only_penalty: 0,
            private_access_penalty: 0,
            use_tracks: 0.2,
            maneuver_penalty_s,
            heading_tolerance_deg,
        },
        _ => ProviderQuery {
            request: req.clone(),
            snap_radius_m: TIER3_RADIUS_M,
            destination_only_penalty: 0,
            private_access_penalty: 0,
            use_tracks: 0.8,
            maneuver_penalty_s,
            heading_tolerance_deg,
        },
    }
}

fn attach_last_mile_walk_if_needed(cand: &mut RouteCandidate, destination: GeoPoint) {
    let last_pt = decode_polyline6(&cand.polyline6)
        .ok()
        .and_then(|pts| pts.last().copied())
        .or_else(|| cand.steps.last().map(|s| s.location));

    let Some(end_pt) = last_pt else {
        return;
    };
    let walk_m = end_pt.haversine_m(&destination);
    if walk_m > LAST_MILE_TRIGGER_M {
        let clamped_m = walk_m.round().clamp(1.0, u16::MAX as f64) as u16;
        cand.has_last_mile_walk = true;
        cand.last_mile_walk_m = clamped_m;
        if cand.steps.last().map(|s| s.maneuver_id) != Some(MANEUVER_WALK_LAST_MILE) {
            cand.steps.push(RouteStep {
                maneuver_id: MANEUVER_WALK_LAST_MILE,
                roundabout_exit: 0,
                distance_m: clamped_m as u32,
                street_name: format!("Đậu xe và đi bộ {clamped_m}m đoạn cuối"),
                location: destination,
            });
        }
    }
}

fn query_with_anti_442<P: RouteProvider>(
    provider: &P,
    req: &RouteRequest,
) -> Result<(Vec<RouteCandidate>, u8), NavError> {
    let mut last_err = NavError::RouteNoPath;
    for tier in 1..=3u8 {
        let query = build_tier_query(req, tier);
        match provider.query(&query) {
            Ok(mut cands) if !cands.is_empty() => {
                if tier == 3 && req.mode != TravelMode::Walk {
                    for cand in &mut cands {
                        attach_last_mile_walk_if_needed(cand, req.destination);
                    }
                }
                return Ok((cands, tier));
            }
            Ok(_) => {
                last_err = NavError::RouteNoPath;
            }
            Err(NavError::RouteNoPath) => {
                last_err = NavError::RouteNoPath;
            }
            Err(other) => return Err(other),
        }
    }
    Err(last_err)
}

impl<On: RouteProvider, Off: RouteProvider> HybridRouter<On, Off> {
    pub fn new(online: On, offline: Option<Off>) -> Self {
        Self { online, offline }
    }

    pub fn plan_route(&self, req: RouteRequest) -> Result<HybridPlanOutcome, NavError> {
        validate_request(&req)?;
        match query_with_anti_442(&self.online, &req) {
            Ok((cands, tier)) => {
                let ranked = rank_candidates(cands, req.prefer_main_roads);
                Ok(HybridPlanOutcome {
                    plan: RoutePlanResult {
                        candidates: ranked,
                        served_offline: false,
                    },
                    fallback_elapsed_ms: None,
                    anti_442_tier_used: tier,
                })
            }
            Err(err) if err.is_network_fallback_eligible() && req.allow_offline_fallback => {
                let Some(offline) = self.offline.as_ref() else {
                    return Err(err);
                };
                let start = Instant::now();
                let (mut cands, tier) = query_with_anti_442(offline, &req)?;
                for cand in &mut cands {
                    cand.used_offline_engine = true;
                }
                let ranked = rank_candidates(cands, req.prefer_main_roads);
                let elapsed_ms = start.elapsed().as_millis().min(u64::MAX as u128) as u64;
                Ok(HybridPlanOutcome {
                    plan: RoutePlanResult {
                        candidates: ranked,
                        served_offline: true,
                    },
                    fallback_elapsed_ms: Some(elapsed_ms),
                    anti_442_tier_used: tier,
                })
            }
            Err(err) => Err(err),
        }
    }
}
