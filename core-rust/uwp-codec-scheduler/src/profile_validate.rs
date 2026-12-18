//! Strict schema validation helpers for `DeviceProfile` (`device_profile.schema.json`).

use std::collections::HashSet;

use crate::haptic::MIN_COOLDOWN_S;
use crate::packets::MAX_03_ROUTE_PTS;
use crate::profile::DeviceProfile;
use crate::UwpError;

pub(crate) fn bad_profile(msg: impl Into<String>) -> UwpError {
    UwpError::InvalidDeviceProfile(msg.into())
}

pub(crate) fn reject_json_nulls(val: &serde_json::Value) -> Result<(), UwpError> {
    match val {
        serde_json::Value::Null => Err(bad_profile("null values are forbidden by schema")),
        serde_json::Value::Array(items) => items.iter().try_for_each(reject_json_nulls),
        serde_json::Value::Object(map) => map.values().try_for_each(reject_json_nulls),
        _ => Ok(()),
    }
}

fn check_bounds<T: PartialOrd + std::fmt::Display>(
    field: &str,
    val: T,
    lo: T,
    hi: T,
) -> Result<(), UwpError> {
    if val < lo || val > hi {
        return Err(bad_profile(format!("{field}={val} not in [{lo}, {hi}]")));
    }
    Ok(())
}

fn valid_model_id(s: &str) -> bool {
    let mut parts = s.split('.');
    match (parts.next(), parts.next(), parts.next()) {
        (Some(a), Some(b), None) if !a.is_empty() && !b.is_empty() => {
            a.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
                && b.bytes()
                    .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'_')
        }
        _ => false,
    }
}

pub(crate) fn parse_semver(s: &str) -> Option<(u32, u32, u32)> {
    let mut parts = s.split('.');
    match (parts.next(), parts.next(), parts.next(), parts.next()) {
        (Some(a), Some(b), Some(c), None)
            if !a.is_empty()
                && !b.is_empty()
                && !c.is_empty()
                && a.bytes().all(|x| x.is_ascii_digit())
                && b.bytes().all(|x| x.is_ascii_digit())
                && c.bytes().all(|x| x.is_ascii_digit()) =>
        {
            Some((a.parse().ok()?, b.parse().ok()?, c.parse().ok()?))
        }
        _ => None,
    }
}

fn valid_sha256_hex(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

fn valid_screen_window(s: &str) -> bool {
    if s == "480*408" {
        return false;
    }
    let mut parts = s.split('*');
    match (parts.next(), parts.next(), parts.next()) {
        (Some(w), Some(h), None) => [w, h].into_iter().all(|part| {
            let bytes = part.as_bytes();
            (3..=4).contains(&bytes.len())
                && matches!(bytes[0], b'1'..=b'9')
                && bytes[1..].iter().all(|b| b.is_ascii_digit())
        }),
        _ => false,
    }
}

pub(crate) fn validate_profile(p: &DeviceProfile) -> Result<(), UwpError> {
    if !valid_model_id(&p.model_id) {
        return Err(bad_profile(format!("invalid model_id '{}'", p.model_id)));
    }
    check_bounds("resolution[0]", p.resolution[0], 120, 1024)?;
    check_bounds("resolution[1]", p.resolution[1], 120, 1024)?;
    check_bounds("corner_radius_px", p.corner_radius_px, 0, 256)?;
    if let Some(dpr) = p.dpr {
        if !dpr.is_finite() || !(1.0..=4.0).contains(&dpr) {
            return Err(bad_profile(format!("invalid dpr {dpr}")));
        }
    }
    if let Some(ram) = p.ram_budget_kb {
        check_bounds("ram_budget_kb", ram, 64, 1_048_576)?;
    }
    if let Some(ref platforms) = p.supported_platforms {
        if platforms.is_empty() {
            return Err(bad_profile("supported_platforms must not be empty"));
        }
        let unique: HashSet<_> = platforms.iter().copied().collect();
        if unique.len() != platforms.len() {
            return Err(bad_profile("supported_platforms must contain unique items"));
        }
    }
    if parse_semver(&p.min_map_app_ver).is_none() {
        return Err(bad_profile(format!(
            "invalid min_map_app_ver '{}'",
            p.min_map_app_ver
        )));
    }
    if let Some(ref target) = p.artifact_target {
        check_bounds("artifact_target.len", target.chars().count(), 1, 64)?;
    }
    for (name, hash) in [
        ("pinned_rpk_sha256", &p.pinned_rpk_sha256),
        ("pinned_artifact_sha256", &p.pinned_artifact_sha256),
    ] {
        if let Some(h) = hash {
            if !valid_sha256_hex(h) {
                return Err(bad_profile(format!("invalid {name}")));
            }
        }
    }
    validate_subconfigs(p)
}

fn validate_subconfigs(p: &DeviceProfile) -> Result<(), UwpError> {
    check_bounds("transport.max_msg_bytes", p.transport.max_msg_bytes, 64, 8192)?;
    check_bounds("transport.force_unlock_ms", p.transport.force_unlock_ms, 100, 5000)?;
    if let Some(v) = p.transport.ble_chunk_bytes {
        check_bounds("transport.ble_chunk_bytes", v, 20, 1024)?;
    }
    if let Some(v) = p.transport.ack_window {
        check_bounds("transport.ack_window", v, 1, 32)?;
    }
    if let Some(v) = p.transport.base64_max_chars {
        check_bounds("transport.base64_max_chars", v, 128, 4096)?;
    }
    for (name, vp) in [
        ("render.partial_viewport_portrait", p.render.partial_viewport_portrait),
        ("render.partial_viewport_landscape", p.render.partial_viewport_landscape),
    ] {
        if let Some([w, h]) = vp {
            check_bounds(name, w, 64, 240)?;
            check_bounds(name, h, 64, 240)?;
        }
    }
    if let Some(v) = p.render.max_png_bytes {
        check_bounds("render.max_png_bytes", v, 512, 4096)?;
    }
    if let Some(v) = p.render.long_straight_freeze_m {
        check_bounds("render.long_straight_freeze_m", v, 200, 5000)?;
    }
    if let Some(v) = p.render.active_map_refresh_s {
        check_bounds("render.active_map_refresh_s", v, 1, 15)?;
    }
    if let Some(v) = p.render.max_vector_pts {
        check_bounds("render.max_vector_pts", v as usize, 0, MAX_03_ROUTE_PTS)?;
    }
    if let Some(v) = p.render.vector_refresh_hz {
        check_bounds("render.vector_refresh_hz", v, 1, 5)?;
    }
    if let Some(v) = p.power.accel_wake_interval_ms {
        check_bounds("power.accel_wake_interval_ms", v, 100, 1000)?;
    }
    if let Some(v) = p.power.zepp_drop_wrist_duration_ms {
        check_bounds("power.zepp_drop_wrist_duration_ms", v, 0, 60_000)?;
    }
    if let Some(v) = p.power.backlight_timeout_s {
        check_bounds("power.backlight_timeout_s", v, 5, 300)?;
    }
    if let Some(v) = p.haptic.cooldown_s {
        check_bounds("haptic.cooldown_s", v, MIN_COOLDOWN_S, 120)?;
    }
    if let Some(ref sw) = p.quirks.screen_window {
        if !valid_screen_window(sw) {
            return Err(bad_profile(format!("forbidden or invalid screen_window '{sw}'")));
        }
    }
    if let Some(src) = p.quirks.zepp_device_source {
        if src < 1 {
            return Err(bad_profile("quirks.zepp_device_source must be >= 1"));
        }
    }
    Ok(())
}
