//! Rotation-invariant ZUPT (Zero-Velocity Update) safe for pocket/under-seat orientation.

pub const ZUPT_MAX_ACCEL_VAR: f32 = 0.05;
pub const ZUPT_MAX_GYRO_NORM: f32 = 0.05;
pub const ZUPT_MAX_DOPPLER_MPS: f32 = 0.8;

fn vec3_norm_f64(v: [f32; 3]) -> Option<f64> {
    if !v[0].is_finite() || !v[1].is_finite() || !v[2].is_finite() {
        return None;
    }
    Some((v[0] as f64).hypot(v[1] as f64).hypot(v[2] as f64))
}

/// Euclidean norm `||v||` computed via `f64::hypot` (strictly SO(3) rotation-invariant).
pub fn vec3_norm(v: [f32; 3]) -> f32 {
    vec3_norm_f64(v).map(|n| n as f32).unwrap_or(f32::NAN)
}

/// Population variance `Var(||a_i||)` of accelerometer vector magnitudes (rotation-invariant).
pub fn compute_rotation_invariant_accel_var(accel_samples: &[[f32; 3]]) -> f32 {
    if accel_samples.len() < 2 {
        return f32::NAN;
    }
    let mut norms = Vec::with_capacity(accel_samples.len());
    for &sample in accel_samples {
        let Some(n) = vec3_norm_f64(sample) else {
            return f32::NAN;
        };
        norms.push(n);
    }
    let mean = norms.iter().sum::<f64>() / (norms.len() as f64);
    let var = norms
        .iter()
        .map(|&n| {
            let d = n - mean;
            d * d
        })
        .sum::<f64>()
        / (norms.len() as f64);
    var as f32
}

#[derive(Debug, Default, Clone)]
pub struct ZuptDetector {
    clamped_count: u64,
}

impl ZuptDetector {
    pub fn new() -> Self {
        Self { clamped_count: 0 }
    }

    pub fn is_stationary(
        &mut self,
        accel_var: Option<f32>,
        gyro_norm: Option<f32>,
        doppler_speed_mps: f32,
    ) -> bool {
        let (Some(av), Some(gn)) = (accel_var, gyro_norm) else {
            return false;
        };
        if !av.is_finite()
            || !gn.is_finite()
            || !doppler_speed_mps.is_finite()
            || av < 0.0
            || gn < 0.0
            || doppler_speed_mps < 0.0
        {
            return false;
        }
        let stationary =
            av <= ZUPT_MAX_ACCEL_VAR && gn <= ZUPT_MAX_GYRO_NORM && doppler_speed_mps < ZUPT_MAX_DOPPLER_MPS;
        if stationary {
            self.clamped_count = self.clamped_count.saturating_add(1);
        }
        stationary
    }

    pub fn clamped_count(&self) -> u64 {
        self.clamped_count
    }
}
