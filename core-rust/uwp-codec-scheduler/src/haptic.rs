//! Haptic Settings Matrix with enforced >= 15s cooldown & bounded call mute guard.

use std::collections::VecDeque;

pub const MIN_COOLDOWN_S: u8 = 15;
const DRIVER_FOCUS_TURN_MAX_DIST_M: u32 = 50;
const MAX_MUTED_CALLS: usize = 64;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HapticPreset {
    Off,
    Full,
    DriverFocus,
    SpeedCamOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum HapticCode {
    None = 0,
    PreTurn200m = 1,
    TurnLeft = 2,
    TurnRight = 3,
    UTurn = 4,
    SpeedCamAlert = 5,
    OverSpeed = 6,
    OffRoute = 7,
    Arrived = 8,
    LinkLost = 9,
    IncomingCallLoop = 10,
}

impl HapticCode {
    pub fn as_u8(self) -> u8 {
        self as u8
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HapticSettings {
    pub preset: HapticPreset,
    pub master_enabled: bool,
    pub turns_enabled: bool,
    pub speedcam_enabled: bool,
    pub overspeed_enabled: bool,
    pub calls_enabled: bool,
    pub strength_level: u8,
    pub cooldown_s: u8,
}

impl Default for HapticSettings {
    fn default() -> Self {
        Self {
            preset: HapticPreset::Full,
            master_enabled: true,
            turns_enabled: true,
            speedcam_enabled: true,
            overspeed_enabled: true,
            calls_enabled: true,
            strength_level: 2,
            cooldown_s: MIN_COOLDOWN_S,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HapticRequest {
    pub code: HapticCode,
    pub maneuver_dist_m: Option<u32>,
    pub call_id: Option<u16>,
}

#[derive(Debug, Clone)]
pub struct HapticController {
    settings: HapticSettings,
    profile_cooldown_s: u8,
    last_nav_haptic_ms: Option<u64>,
    muted_calls: VecDeque<u16>,
    suppressed_by_cooldown: u64,
}

impl HapticController {
    pub fn new(settings: HapticSettings, profile_cooldown_s: u8) -> Self {
        Self {
            settings,
            profile_cooldown_s: profile_cooldown_s.max(MIN_COOLDOWN_S),
            last_nav_haptic_ms: None,
            muted_calls: VecDeque::new(),
            suppressed_by_cooldown: 0,
        }
    }

    pub fn settings(&self) -> HapticSettings {
        self.settings
    }

    pub fn update_settings(&mut self, settings: HapticSettings) {
        self.settings = settings;
    }

    pub fn set_profile_cooldown_s(&mut self, profile_cooldown_s: u8) {
        self.profile_cooldown_s = profile_cooldown_s.max(MIN_COOLDOWN_S);
    }

    pub fn effective_cooldown_s(&self) -> u8 {
        self.settings
            .cooldown_s
            .max(self.profile_cooldown_s)
            .max(MIN_COOLDOWN_S)
    }

    pub fn mute_call(&mut self, call_id: u16) {
        if !self.muted_calls.contains(&call_id) {
            if self.muted_calls.len() >= MAX_MUTED_CALLS {
                self.muted_calls.pop_front();
            }
            self.muted_calls.push_back(call_id);
        }
    }

    pub fn clear_muted_call(&mut self, call_id: u16) {
        self.muted_calls.retain(|&id| id != call_id);
    }

    pub fn clear_all_muted_calls(&mut self) {
        self.muted_calls.clear();
    }

    /// Pure read-only check whether `req` is enabled by the current haptic settings/preset matrix
    /// (without consuming cooldown state).
    pub fn is_request_enabled(&self, req: HapticRequest) -> bool {
        req.code != HapticCode::None
            && self.settings.master_enabled
            && self.settings.preset != HapticPreset::Off
            && self.is_allowed_by_matrix(req)
    }

    pub fn evaluate(&mut self, req: HapticRequest, now_ms: u64) -> HapticCode {
        if !self.is_request_enabled(req) {
            return HapticCode::None;
        }

        // Terminal/safety/call alerts bypass the navigation cooldown window.
        if matches!(
            req.code,
            HapticCode::Arrived | HapticCode::LinkLost | HapticCode::IncomingCallLoop
        ) {
            return req.code;
        }

        let cooldown_ms = (self.effective_cooldown_s() as u64) * 1_000;
        if let Some(last_ms) = self.last_nav_haptic_ms {
            if now_ms < last_ms || now_ms.saturating_sub(last_ms) < cooldown_ms {
                self.suppressed_by_cooldown = self.suppressed_by_cooldown.saturating_add(1);
                return HapticCode::None;
            }
        }
        self.last_nav_haptic_ms = Some(now_ms);
        req.code
    }

    fn is_allowed_by_matrix(&self, req: HapticRequest) -> bool {
        match req.code {
            HapticCode::None => false,
            HapticCode::PreTurn200m
            | HapticCode::TurnLeft
            | HapticCode::TurnRight
            | HapticCode::UTurn
            | HapticCode::OffRoute => {
                if !self.settings.turns_enabled {
                    return false;
                }
                match self.settings.preset {
                    HapticPreset::Full => true,
                    HapticPreset::DriverFocus => {
                        !matches!(req.code, HapticCode::PreTurn200m | HapticCode::OffRoute)
                            && req
                                .maneuver_dist_m
                                .is_some_and(|d| d < DRIVER_FOCUS_TURN_MAX_DIST_M)
                    }
                    HapticPreset::SpeedCamOnly | HapticPreset::Off => false,
                }
            }
            HapticCode::SpeedCamAlert => self.settings.speedcam_enabled,
            HapticCode::OverSpeed => self.settings.overspeed_enabled,
            HapticCode::IncomingCallLoop => {
                self.settings.calls_enabled
                    && !req.call_id.is_some_and(|id| self.muted_calls.contains(&id))
            }
            HapticCode::Arrived | HapticCode::LinkLost => true,
        }
    }

    pub fn suppressed_by_cooldown(&self) -> u64 {
        self.suppressed_by_cooldown
    }
}
