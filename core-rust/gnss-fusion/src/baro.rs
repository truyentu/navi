//! Barometer vertical road-level classifier (overpass `+1`, ground `0`, tunnel `-1`).

pub const HPA_PER_METER: f32 = 0.1186; // ~8.43 m / hPa near sea level
const MIN_VALID_HPA: f32 = 300.0;
const MAX_VALID_HPA: f32 = 1100.0;
const OVERPASS_ENTER_M: f32 = 3.8;
const OVERPASS_EXIT_M: f32 = 2.2;
const TUNNEL_ENTER_M: f32 = -4.5;
const TUNNEL_EXIT_M: f32 = -2.5;
const BASELINE_DRIFT_ALPHA: f32 = 0.05;
const BASELINE_MAX_STEP_HPA: f32 = 0.05;
const BASELINE_MAX_DRIFT_HPA: f32 = 0.35;
const TUNNEL_GPS_WEAK_ACCURACY_M: f32 = 30.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BaroState {
    pub baseline_hpa: Option<f32>,
    pub road_level_z: i8,
    pub rel_altitude_m: f32,
    pub in_tunnel: bool,
}

#[derive(Debug, Default, Clone)]
pub struct BaroLevelClassifier {
    baseline_hpa: Option<f32>,
    last_pressure_hpa: Option<f32>,
    road_level_z: i8,
    last_rel_alt_m: f32,
}

impl BaroLevelClassifier {
    pub fn new() -> Self {
        Self {
            baseline_hpa: None,
            last_pressure_hpa: None,
            road_level_z: 0,
            last_rel_alt_m: 0.0,
        }
    }

    pub fn update(&mut self, pressure_hpa: Option<f32>, accuracy_m: f32) -> BaroState {
        let valid_acc = accuracy_m.is_finite() && accuracy_m >= 0.0;
        let valid_p = pressure_hpa
            .filter(|v| v.is_finite() && (MIN_VALID_HPA..=MAX_VALID_HPA).contains(v));

        // Preserve current vertical level when barometer sample is temporarily absent/noisy.
        let Some(p) = valid_p else {
            let z = if self.baseline_hpa.is_some() { self.road_level_z } else { 0 };
            let in_tunnel = z == -1 && valid_acc && accuracy_m > TUNNEL_GPS_WEAK_ACCURACY_M;
            return BaroState {
                baseline_hpa: self.baseline_hpa,
                road_level_z: z,
                rel_altitude_m: if self.baseline_hpa.is_some() { self.last_rel_alt_m } else { 0.0 },
                in_tunnel,
            };
        };

        let baseline = match self.baseline_hpa {
            Some(b) => b,
            None => {
                self.baseline_hpa = Some(p);
                self.last_pressure_hpa = Some(p);
                self.road_level_z = 0;
                self.last_rel_alt_m = 0.0;
                return BaroState {
                    baseline_hpa: Some(p),
                    road_level_z: 0,
                    rel_altitude_m: 0.0,
                    in_tunnel: false,
                };
            }
        };

        let step_hpa = self
            .last_pressure_hpa
            .map(|prev| (p - prev).abs())
            .unwrap_or(0.0);
        self.last_pressure_hpa = Some(p);

        let delta_hpa = p - baseline;
        let rel_alt_m = -delta_hpa / HPA_PER_METER;

        self.road_level_z = match self.road_level_z {
            1 => {
                if rel_alt_m < OVERPASS_EXIT_M {
                    if rel_alt_m <= TUNNEL_ENTER_M { -1 } else { 0 }
                } else {
                    1
                }
            }
            -1 => {
                if rel_alt_m > TUNNEL_EXIT_M {
                    if rel_alt_m >= OVERPASS_ENTER_M { 1 } else { 0 }
                } else {
                    -1
                }
            }
            _ => {
                if rel_alt_m >= OVERPASS_ENTER_M {
                    1
                } else if rel_alt_m <= TUNNEL_ENTER_M {
                    -1
                } else {
                    0
                }
            }
        };

        // Track slow weather/grade drift on open ground with gentle step rate (not sharp ramps).
        if self.road_level_z == 0
            && valid_acc
            && accuracy_m <= 15.0
            && step_hpa < BASELINE_MAX_STEP_HPA
            && delta_hpa.abs() < BASELINE_MAX_DRIFT_HPA
        {
            self.baseline_hpa =
                Some(baseline * (1.0 - BASELINE_DRIFT_ALPHA) + p * BASELINE_DRIFT_ALPHA);
        }

        self.last_rel_alt_m = rel_alt_m;
        let in_tunnel =
            self.road_level_z == -1 && valid_acc && accuracy_m > TUNNEL_GPS_WEAK_ACCURACY_M;
        BaroState {
            baseline_hpa: self.baseline_hpa,
            road_level_z: self.road_level_z,
            rel_altitude_m: rel_alt_m,
            in_tunnel,
        }
    }
}
