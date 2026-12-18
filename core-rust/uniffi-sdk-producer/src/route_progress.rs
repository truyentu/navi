//! Along-route multi-step progress tracker and UWP-NAV v1 turn haptic mapper.

use nav_engine::{
    GeoPoint as NavGeoPoint, RouteStep as NavRouteStep, MANEUVER_ARRIVE, MANEUVER_WALK_LAST_MILE,
    OFF_ROUTE_DIST_M,
};
use uwp_codec_scheduler::HapticCode;

const METERS_PER_DEG_LAT: f64 = 111_320.0;
const LOCAL_BACK_WINDOW_M: f64 = 50.0;
const LOCAL_FWD_WINDOW_M: f64 = 350.0;

#[derive(Debug, Clone)]
pub(crate) struct StepDisplay {
    pub maneuver_id: u8,
    pub roundabout_exit: u8,
    pub next_maneuver_id: u8,
    pub maneuver_dist_m: u32,
    pub street_name: String,
}

#[derive(Debug, Clone)]
pub(crate) struct RouteProgress {
    pub snapped: NavGeoPoint,
    pub dist_from_origin_m: f64,
    pub dist_to_dest_m: f64,
    pub cross_track_m: f64,
    pub total_rem_m: u32,
    pub step: StepDisplay,
}

#[derive(Debug, Clone)]
pub(crate) struct RouteTracker {
    points: Vec<NavGeoPoint>,
    cum_m: Vec<f64>,
    total_route_m: f64,
    steps: Vec<NavRouteStep>,
    step_ends_m: Vec<f64>,
    step_total_m: f64,
    last_progressed_m: f64,
}

fn project_onto_segment(
    pos: NavGeoPoint,
    a: NavGeoPoint,
    b: NavGeoPoint,
) -> (f64, f64, NavGeoPoint) {
    let cos_lat = pos.lat.to_radians().cos().abs().max(0.05);
    let ax = (((a.lon - pos.lon) + 540.0).rem_euclid(360.0) - 180.0) * METERS_PER_DEG_LAT * cos_lat;
    let ay = (a.lat - pos.lat) * METERS_PER_DEG_LAT;
    let bx = (((b.lon - pos.lon) + 540.0).rem_euclid(360.0) - 180.0) * METERS_PER_DEG_LAT * cos_lat;
    let by = (b.lat - pos.lat) * METERS_PER_DEG_LAT;
    let (dx, dy) = (bx - ax, by - ay);
    let len_sq = dx * dx + dy * dy;
    let t = if len_sq <= 1e-9 {
        0.0
    } else {
        (-(ax * dx + ay * dy) / len_sq).clamp(0.0, 1.0)
    };
    let dlon = ((b.lon - a.lon) + 540.0).rem_euclid(360.0) - 180.0;
    let raw_lon = a.lon + t * dlon;
    let snapped_lon = ((raw_lon + 180.0).rem_euclid(360.0)) - 180.0;
    let snapped = NavGeoPoint {
        lat: (a.lat + t * (b.lat - a.lat)).clamp(-90.0, 90.0),
        lon: if snapped_lon == -180.0 && raw_lon > 0.0 { 180.0 } else { snapped_lon },
    };
    ((ax + t * dx).hypot(ay + t * dy), t, snapped)
}

/// Maps upcoming UWP-NAV v1 `maneuver_id` (per `contracts/uwp-nav-v1/schema.json`) to haptic code:
/// - Left family: `2` SlightL, `3` Left, `4` SharpL, `11` KeepL
/// - Right family: `5` SlightR, `6` Right, `7` SharpR, `10` RoundaboutExit, `12` KeepR
/// - U-turn family: `8` UTurnL, `9` UTurnR
pub(crate) fn maneuver_haptic_code(maneuver_id: u8, dist_m: u32) -> HapticCode {
    let turn_code = match maneuver_id {
        2 | 3 | 4 | 11 => HapticCode::TurnLeft,
        5 | 6 | 7 | 10 | 12 => HapticCode::TurnRight,
        8 | 9 => HapticCode::UTurn,
        _ => return HapticCode::None,
    };
    if dist_m == 0 || dist_m > 200 {
        HapticCode::None
    } else if dist_m > 60 {
        HapticCode::PreTurn200m
    } else {
        turn_code
    }
}

impl RouteTracker {
    pub(crate) fn from_route(points: Vec<NavGeoPoint>, steps: Vec<NavRouteStep>) -> Option<Self> {
        if points.is_empty() {
            return None;
        }
        let mut cum_m = Vec::with_capacity(points.len());
        cum_m.push(0.0);
        let mut acc = 0.0f64;
        for w in points.windows(2) {
            acc += w[0].haversine_m(&w[1]);
            cum_m.push(acc);
        }

        let mut step_ends_m = Vec::with_capacity(steps.len());
        let mut step_acc = 0.0f64;
        for step in &steps {
            step_acc += step.distance_m as f64;
            step_ends_m.push(step_acc);
        }

        Some(Self {
            points,
            cum_m,
            total_route_m: acc,
            steps,
            step_ends_m,
            step_total_m: step_acc,
            last_progressed_m: 0.0,
        })
    }

    pub(crate) fn initial_step(&self, fallback_dist_m: u32) -> StepDisplay {
        self.step_display_at(0.0, fallback_dist_m)
    }

    fn step_display_at(&self, progressed_m: f64, total_rem_m: u32) -> StepDisplay {
        if self.steps.is_empty() {
            return StepDisplay {
                maneuver_id: 1,
                roundabout_exit: 0,
                next_maneuver_id: 0,
                maneuver_dist_m: total_rem_m,
                street_name: String::new(),
            };
        }
        let step_prog = if self.step_total_m > 0.0 && self.total_route_m > 1.0 {
            (progressed_m / self.total_route_m).clamp(0.0, 1.0) * self.step_total_m
        } else {
            progressed_m
        };
        let active_idx = self
            .step_ends_m
            .partition_point(|&end_m| step_prog >= end_m)
            .min(self.steps.len() - 1);
        let cur = &self.steps[active_idx];
        let maneuver_dist_m = if cur.distance_m == 0 {
            total_rem_m
        } else {
            (self.step_ends_m[active_idx] - step_prog)
                .max(0.0)
                .round()
                .clamp(0.0, u32::MAX as f64) as u32
        };

        if let Some(upcoming) = self.steps.get(active_idx + 1) {
            let next_maneuver_id = self
                .steps
                .get(active_idx + 2)
                .map(|s| s.maneuver_id)
                .unwrap_or(0);
            let street_name = if upcoming.street_name.is_empty() {
                cur.street_name.clone()
            } else {
                upcoming.street_name.clone()
            };
            StepDisplay {
                maneuver_id: upcoming.maneuver_id,
                roundabout_exit: upcoming.roundabout_exit,
                next_maneuver_id,
                maneuver_dist_m,
                street_name,
            }
        } else {
            let is_multi_turn_tail = self.steps.len() > 1
                && cur.distance_m > 0
                && !matches!(
                    cur.maneuver_id,
                    0 | 1 | MANEUVER_ARRIVE | MANEUVER_WALK_LAST_MILE
                );
            StepDisplay {
                maneuver_id: if is_multi_turn_tail {
                    MANEUVER_ARRIVE
                } else {
                    cur.maneuver_id
                },
                roundabout_exit: if is_multi_turn_tail {
                    0
                } else {
                    cur.roundabout_exit
                },
                next_maneuver_id: 0,
                maneuver_dist_m,
                street_name: cur.street_name.clone(),
            }
        }
    }

    pub(crate) fn update(&mut self, pos: NavGeoPoint) -> RouteProgress {
        let origin = self.points[0];
        let dest = *self.points.last().unwrap_or(&origin);
        let dist_from_origin_m = pos.haversine_m(&origin);
        let dist_to_dest_m = pos.haversine_m(&dest);

        let (cross_track_m, progressed_m, snapped) = if self.points.len() == 1 {
            let snap = if dist_to_dest_m <= OFF_ROUTE_DIST_M { dest } else { pos };
            (dist_to_dest_m, 0.0, snap)
        } else {
            let min_prog = (self.last_progressed_m - LOCAL_BACK_WINDOW_M).max(0.0);
            let max_prog = self.last_progressed_m + LOCAL_FWD_WINDOW_M;
            let mut best_local: Option<(f64, f64, NavGeoPoint)> = None;
            let mut best_global = (f64::INFINITY, 0.0f64, pos);
            for (idx, w) in self.points.windows(2).enumerate() {
                let (d, t, snap) = project_onto_segment(pos, w[0], w[1]);
                let prog = self.cum_m[idx] + t * (self.cum_m[idx + 1] - self.cum_m[idx]);
                if d < best_global.0 {
                    best_global = (d, prog, snap);
                }
                if d <= OFF_ROUTE_DIST_M
                    && prog >= min_prog
                    && prog <= max_prog
                    && best_local.is_none_or(|b| d < b.0)
                {
                    best_local = Some((d, prog, snap));
                }
            }
            let (d, prog, snap) = best_local.unwrap_or(best_global);
            if d <= OFF_ROUTE_DIST_M {
                self.last_progressed_m = prog;
                (d, prog, snap)
            } else {
                (d, self.last_progressed_m, pos)
            }
        };

        let rem_along_m = if self.total_route_m > 0.0 {
            (self.total_route_m - progressed_m).max(0.0)
        } else {
            dist_to_dest_m
        };
        let total_rem_m = rem_along_m.round().clamp(0.0, u32::MAX as f64) as u32;
        let step = self.step_display_at(progressed_m, total_rem_m);

        RouteProgress {
            snapped,
            dist_from_origin_m,
            dist_to_dest_m,
            cross_track_m,
            total_rem_m,
            step,
        }
    }
}
