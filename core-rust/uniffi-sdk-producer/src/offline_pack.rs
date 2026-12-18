//! Offline pack validation & mounting (`M04` StaticRTree `< 500 KB` + VN regulations).

use std::fs;
use std::io::Read;
use std::path::Path;

use serde::Deserialize;
use speedcam_engine::{
    PersonalPinInput as ScPinInput, RegulationRule, RegulationZoneKind, SpeedCamEngine,
    TimeWindowMinutes, MAX_PACK_BYTES, PACK_MAGIC,
};

use crate::error::NaviError;

const MAX_PACK_JSON_BYTES: usize = 2 * 1024 * 1024;

#[derive(Debug, Clone, Default)]
pub struct OfflinePackState {
    pub mounted: bool,
}

pub struct MountedOfflinePack {
    pub speedcam: Option<SpeedCamEngine>,
    pub regulations: Option<Vec<RegulationRule>>,
    pub state: OfflinePackState,
}

#[derive(Debug, Deserialize)]
struct RegulationRuleJson {
    code: String,
    severity: u8,
    summary_vi: String,
    lat: f64,
    lon: f64,
    radius_m: f64,
    kind: String,
    start_min: Option<u16>,
    end_min: Option<u16>,
}

#[derive(Debug, Deserialize)]
struct OfflinePackJson {
    pack_id: String,
    version: String,
    #[serde(default)]
    regulations: Option<Vec<RegulationRuleJson>>,
}

fn parse_regulation_rule(raw: RegulationRuleJson) -> Result<RegulationRule, NaviError> {
    if raw.code.trim().is_empty()
        || raw.summary_vi.trim().is_empty()
        || !raw.lat.is_finite()
        || !raw.lon.is_finite()
        || !(-90.0..=90.0).contains(&raw.lat)
        || !(-180.0..=180.0).contains(&raw.lon)
        || !raw.radius_m.is_finite()
        || raw.radius_m <= 0.0
    {
        return Err(NaviError::OfflinePackCorrupt);
    }
    let kind = match raw.kind.as_str() {
        "odd_day_p131b" => RegulationZoneKind::OddDayParkingBanP131b,
        "even_day_p131c" => RegulationZoneKind::EvenDayParkingBanP131c,
        "peak_hour_car_ban" => {
            let start_min = raw.start_min.ok_or(NaviError::OfflinePackCorrupt)?;
            let end_min = raw.end_min.ok_or(NaviError::OfflinePackCorrupt)?;
            if start_min >= 1_440 || end_min >= 1_440 {
                return Err(NaviError::OfflinePackCorrupt);
            }
            RegulationZoneKind::PeakHourCarBan(TimeWindowMinutes { start_min, end_min })
        }
        "residential_speed_zone" => RegulationZoneKind::ResidentialSpeedZone,
        "no_left_turn" => RegulationZoneKind::NoLeftTurn,
        "no_right_turn" => RegulationZoneKind::NoRightTurn,
        "no_overtaking" => RegulationZoneKind::NoOvertaking,
        _ => return Err(NaviError::OfflinePackCorrupt),
    };
    Ok(RegulationRule {
        code: raw.code,
        severity: raw.severity,
        summary_vi: raw.summary_vi,
        lat: raw.lat,
        lon: raw.lon,
        radius_m: raw.radius_m,
        kind,
    })
}

fn read_bounded(path: &Path, max_bytes: usize) -> Result<Vec<u8>, NaviError> {
    let file = fs::File::open(path).map_err(|_| NaviError::OfflinePackCorrupt)?;
    let meta = file.metadata().map_err(|_| NaviError::OfflinePackCorrupt)?;
    if !meta.is_file() || meta.len() > max_bytes as u64 {
        return Err(NaviError::OfflinePackCorrupt);
    }
    let cap = meta.len() as usize;
    let mut buf = Vec::with_capacity(cap);
    file.take((max_bytes as u64).saturating_add(1))
        .read_to_end(&mut buf)
        .map_err(|_| NaviError::OfflinePackCorrupt)?;
    if buf.is_empty() || buf.len() > max_bytes {
        return Err(NaviError::OfflinePackCorrupt);
    }
    Ok(buf)
}

pub(crate) fn replay_personal_pins(engine: &mut SpeedCamEngine, pins: &[ScPinInput]) {
    for &pin in pins {
        let _ = engine.add_personal_pin(pin);
    }
}

pub fn default_vn_regulation_rules() -> Vec<RegulationRule> {
    vec![
        RegulationRule {
            code: "P131B_HCM_Q1".into(),
            severity: 2,
            summary_vi: "Cấm đỗ xe ngày lẻ theo biển P.131b (Quận 1)".into(),
            lat: 10.7769,
            lon: 106.7009,
            radius_m: 350.0,
            kind: RegulationZoneKind::OddDayParkingBanP131b,
        },
        RegulationRule {
            code: "P131C_HCM_Q1".into(),
            severity: 2,
            summary_vi: "Cấm đỗ xe ngày chẵn theo biển P.131c (Quận 1)".into(),
            lat: 10.7769,
            lon: 106.7009,
            radius_m: 350.0,
            kind: RegulationZoneKind::EvenDayParkingBanP131c,
        },
        RegulationRule {
            code: "PEAK_CAR_BAN_HCM".into(),
            severity: 2,
            summary_vi: "Hạn chế ô tô giờ cao điểm sáng (06:00–09:00)".into(),
            lat: 10.7769,
            lon: 106.7009,
            radius_m: 350.0,
            kind: RegulationZoneKind::PeakHourCarBan(TimeWindowMinutes {
                start_min: 360,
                end_min: 540,
            }),
        },
    ]
}

pub fn mount_offline_pack_from_path(pack_path: &str) -> Result<MountedOfflinePack, NaviError> {
    let trimmed = pack_path.trim();
    if trimmed.is_empty() {
        return Err(NaviError::OfflinePackCorrupt);
    }
    let path = Path::new(trimmed);
    let meta = fs::metadata(path).map_err(|_| NaviError::OfflinePackCorrupt)?;

    if meta.is_file() {
        let bytes = read_bounded(path, MAX_PACK_JSON_BYTES)?;
        if bytes.starts_with(&PACK_MAGIC) {
            let engine =
                SpeedCamEngine::from_pack_bytes(&bytes).map_err(|_| NaviError::OfflinePackCorrupt)?;
            return Ok(MountedOfflinePack {
                speedcam: Some(engine),
                regulations: None,
                state: OfflinePackState { mounted: true },
            });
        }
        let manifest: OfflinePackJson =
            serde_json::from_slice(&bytes).map_err(|_| NaviError::OfflinePackCorrupt)?;
        if manifest.pack_id.trim().is_empty() || manifest.version.trim().is_empty() {
            return Err(NaviError::OfflinePackCorrupt);
        }
        let rules = match manifest.regulations {
            Some(list) => Some(
                list.into_iter()
                    .map(parse_regulation_rule)
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            None => None,
        };
        return Ok(MountedOfflinePack {
            speedcam: None,
            regulations: rules,
            state: OfflinePackState { mounted: true },
        });
    }

    if !meta.is_dir() {
        return Err(NaviError::OfflinePackCorrupt);
    }

    let mut found_any = false;
    let mut new_engine = None;
    let mut new_rules = None;

    let speedcam_file = path.join("speedcams.bin");
    if speedcam_file.exists() {
        let raw = read_bounded(&speedcam_file, MAX_PACK_BYTES)?;
        let engine =
            SpeedCamEngine::from_pack_bytes(&raw).map_err(|_| NaviError::OfflinePackCorrupt)?;
        new_engine = Some(engine);
        found_any = true;
    }

    let reg_file = path.join("regulations.json");
    if reg_file.exists() {
        let raw = read_bounded(&reg_file, MAX_PACK_JSON_BYTES)?;
        let list: Vec<RegulationRuleJson> =
            serde_json::from_slice(&raw).map_err(|_| NaviError::OfflinePackCorrupt)?;
        new_rules = Some(
            list.into_iter()
                .map(parse_regulation_rule)
                .collect::<Result<Vec<_>, _>>()?,
        );
        found_any = true;
    }

    let manifest_file = path.join("manifest.json");
    if manifest_file.exists() {
        let raw = read_bounded(&manifest_file, MAX_PACK_JSON_BYTES)?;
        let manifest: OfflinePackJson =
            serde_json::from_slice(&raw).map_err(|_| NaviError::OfflinePackCorrupt)?;
        if manifest.pack_id.trim().is_empty() || manifest.version.trim().is_empty() {
            return Err(NaviError::OfflinePackCorrupt);
        }
        if let Some(list) = manifest.regulations {
            let parsed_manifest_rules = list
                .into_iter()
                .map(parse_regulation_rule)
                .collect::<Result<Vec<_>, _>>()?;
            if new_rules.is_none() {
                new_rules = Some(parsed_manifest_rules);
            }
        }
        found_any = true;
    }

    if !found_any {
        return Err(NaviError::OfflinePackCorrupt);
    }

    Ok(MountedOfflinePack {
        speedcam: new_engine,
        regulations: new_rules,
        state: OfflinePackState { mounted: true },
    })
}
