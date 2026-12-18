//! Thread-safe (`Send + Sync`) `NaviCoreSession` state & lifecycle (`M02..M07` orchestration).

use std::sync::atomic::Ordering;
use std::sync::{Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use ble_v2_cleanroom::BleV2Session;
use gnss_fusion::{FusedUiFix, GnssFusionEngine};
use map_packer::LongStraightFreezePolicy;
use nav_engine::{
    decode_polyline6, EventBurstDebouncer, GeoPoint as NavGeoPoint, HybridRouter, PureRamTripFsm,
    RouteCandidate as NavRouteCandidate, TravelMode as NavTravelMode, TripState as NavTripState,
};
use speedcam_engine::{
    check_route_regulations as eval_route_regs, CamAlertMatch, PersonalPinInput as ScPinInput,
    RegulationRule, SpeedCamEngine,
};
use uwp_codec_scheduler::{
    DeviceProfile, HapticController, HapticSettings as UwpHapticSettings, SchedulerActivity,
    TxScheduler,
};

use crate::error::NaviError;
use crate::offline_pack::{
    default_vn_regulation_rules, mount_offline_pack_from_path, replay_personal_pins,
    OfflinePackState,
};
use crate::route_progress::RouteTracker;
use crate::routing::{OfflineRouteProvider, OnlineHttpProvider};
use crate::types::{
    HapticSettings, PersonalPinInput, RegulationNotice, RouteCandidate, RoutePlanResult,
    RouteRequest, SessionConfig,
};

pub(crate) struct SessionState {
    pub(crate) api_base_url: String,
    pub(crate) device_token: String,
    pub(crate) profile: DeviceProfile,
    pub(crate) trip_fsm: PureRamTripFsm,
    pub(crate) burst_debouncer: EventBurstDebouncer,
    pub(crate) fusion: GnssFusionEngine,
    pub(crate) speedcam: SpeedCamEngine,
    pub(crate) personal_pins_backup: Vec<ScPinInput>,
    pub(crate) regulation_rules: Vec<RegulationRule>,
    pub(crate) scheduler: TxScheduler,
    pub(crate) haptic: HapticController,
    pub(crate) freeze_policy: LongStraightFreezePolicy,
    pub(crate) ble_v2: BleV2Session,
    pub(crate) offline_pack: OfflinePackState,
    pub(crate) planned_candidates: Vec<NavRouteCandidate>,
    pub(crate) planned_mode: NavTravelMode,
    pub(crate) active_mode: NavTravelMode,
    pub(crate) route_tracker: Option<RouteTracker>,
    pub(crate) seq: u8,
    pub(crate) plan_generation: u64,
    pub(crate) last_known_ms: Option<u64>,
    pub(crate) last_watch_tx_ms: Option<u64>,
    pub(crate) last_burst_ms: Option<u64>,
    pub(crate) idle_yield_pending: bool,
    pub(crate) map_render_degraded: bool,
    pub(crate) last_ui_fix: Option<FusedUiFix>,
    pub(crate) last_snapped_pos: Option<NavGeoPoint>,
    pub(crate) last_cam_alert: Option<CamAlertMatch>,
    pub(crate) active_zone_flags: u8,
    pub(crate) active_street_name: String,
    pub(crate) maneuver_id: u8,
    pub(crate) roundabout_exit: u8,
    pub(crate) next_maneuver_id: u8,
    pub(crate) maneuver_dist_m: u32,
    pub(crate) total_rem_m: u32,
    pub(crate) eta_min: u16,
    pub(crate) speed_limit_kph: u8,
    pub(crate) speed_limit_verified: bool,
}

impl SessionState {
    pub(crate) fn next_seq(&mut self) -> u8 {
        self.seq = self.seq.wrapping_add(1);
        self.seq
    }

    pub(crate) fn note_timestamp(&mut self, now_ms: u64) {
        self.last_known_ms = Some(self.last_known_ms.map_or(now_ms, |prev| prev.max(now_ms)));
    }

    pub(crate) fn clear_trip_telemetry(&mut self) {
        self.scheduler.set_activity(SchedulerActivity::Idle);
        self.route_tracker = None;
        self.last_snapped_pos = None;
        self.last_watch_tx_ms = None;
        self.last_burst_ms = None;
        self.burst_debouncer = EventBurstDebouncer::default();
        self.last_cam_alert = None;
        self.active_zone_flags = 0;
        self.speed_limit_kph = 0;
        self.speed_limit_verified = false;
        self.maneuver_id = 0;
        self.roundabout_exit = 0;
        self.next_maneuver_id = 0;
        self.maneuver_dist_m = 0;
        self.total_rem_m = 0;
        self.eta_min = 0;
        self.active_street_name.clear();
        self.freeze_policy.reset();
        self.map_render_degraded = false;
    }

    pub(crate) fn enter_idle_state(&mut self) {
        self.plan_generation = self.plan_generation.wrapping_add(1);
        self.clear_trip_telemetry();
        self.idle_yield_pending = true;
    }

    pub(crate) fn maybe_arm_ble_idle_yield(&mut self, now_ms: u64) {
        if self.idle_yield_pending && self.trip_fsm.state() != NavTripState::Navigating {
            self.ble_v2.mark_trip_idle(now_ms);
            self.idle_yield_pending = false;
        }
    }
}

pub struct NaviCoreSession {
    pub(crate) inner: Mutex<SessionState>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<NaviCoreSession>();
};

fn current_epoch_sec() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs().min(i64::MAX as u64) as i64)
        .unwrap_or(0)
}

impl NaviCoreSession {
    pub(crate) fn lock_state(&self) -> MutexGuard<'_, SessionState> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn new(config: SessionConfig) -> Result<Self, NaviError> {
        let profile = DeviceProfile::from_json(&config.device_profile_json)?;
        let scheduler = TxScheduler::try_new(profile.clone())?;
        let haptic = HapticController::new(
            UwpHapticSettings::default(),
            profile.effective_haptic_cooldown_s(),
        );
        let freeze_policy = LongStraightFreezePolicy::from_profile(&profile);
        Ok(Self {
            inner: Mutex::new(SessionState {
                api_base_url: config.api_base_url,
                device_token: config.device_token,
                profile,
                trip_fsm: PureRamTripFsm::new(),
                burst_debouncer: EventBurstDebouncer::default(),
                fusion: GnssFusionEngine::default(),
                speedcam: SpeedCamEngine::default(),
                personal_pins_backup: Vec::new(),
                regulation_rules: default_vn_regulation_rules(),
                scheduler,
                haptic,
                freeze_policy,
                ble_v2: BleV2Session::default(),
                offline_pack: OfflinePackState::default(),
                planned_candidates: Vec::new(),
                planned_mode: NavTravelMode::Motorcycle,
                active_mode: NavTravelMode::Motorcycle,
                route_tracker: None,
                seq: 0,
                plan_generation: 0,
                last_known_ms: None,
                last_watch_tx_ms: None,
                last_burst_ms: None,
                idle_yield_pending: false,
                map_render_degraded: false,
                last_ui_fix: None,
                last_snapped_pos: None,
                last_cam_alert: None,
                active_zone_flags: 0,
                active_street_name: String::new(),
                maneuver_id: 0,
                roundabout_exit: 0,
                next_maneuver_id: 0,
                maneuver_dist_m: 0,
                total_rem_m: 0,
                eta_min: 0,
                speed_limit_kph: 0,
                speed_limit_verified: false,
            }),
        })
    }

    pub fn set_device_token(&self, device_token: String) {
        self.lock_state().device_token = device_token;
    }

    pub fn load_device_profile(&self, device_profile_json: String) -> Result<(), NaviError> {
        let profile = DeviceProfile::from_json(&device_profile_json)?;
        let mut st = self.lock_state();
        st.scheduler.set_profile(profile.clone())?;
        st.haptic
            .set_profile_cooldown_s(profile.effective_haptic_cooldown_s());
        st.freeze_policy = LongStraightFreezePolicy::from_profile(&profile);
        if st.trip_fsm.state() == NavTripState::Navigating && st.route_tracker.is_some() {
            let dist = st.maneuver_dist_m;
            st.freeze_policy.update(dist);
        }
        st.profile = profile;
        Ok(())
    }

    pub fn mount_offline_pack(&self, pack_path: String) -> Result<(), NaviError> {
        let mounted = mount_offline_pack_from_path(&pack_path)?;
        let mut st = self.lock_state();
        if let Some(mut engine) = mounted.speedcam {
            replay_personal_pins(&mut engine, &st.personal_pins_backup);
            st.speedcam = engine;
        }
        if let Some(rules) = mounted.regulations {
            st.regulation_rules = rules;
        }
        st.offline_pack = mounted.state;
        Ok(())
    }

    pub fn plan_route(&self, req: RouteRequest) -> Result<RoutePlanResult, NaviError> {
        let req_mode: NavTravelMode = req.mode.into();
        // Snapshot routing config, fence concurrency with `plan_generation`, and enter Routing before releasing lock.
        let (api_base_url, device_token, offline_mounted, rules, my_gen) = {
            let mut st = self.lock_state();
            st.plan_generation = st.plan_generation.wrapping_add(1);
            let my_gen = st.plan_generation;
            let prev = st.trip_fsm.state();
            if matches!(prev, NavTripState::Idle | NavTripState::Arrived) {
                if prev == NavTripState::Arrived {
                    st.clear_trip_telemetry();
                }
                st.trip_fsm.begin_routing();
            }
            (
                st.api_base_url.clone(),
                st.device_token.clone(),
                st.offline_pack.mounted,
                st.regulation_rules.clone(),
                my_gen,
            )
        };

        let (online, auth_expired) = OnlineHttpProvider::new(api_base_url, device_token);
        let offline = offline_mounted.then_some(OfflineRouteProvider);
        let router = HybridRouter::new(online, offline);
        let outcome = match router.plan_route(req.into()) {
            Ok(out) => out,
            Err(err) => {
                {
                    let mut st = self.lock_state();
                    if st.plan_generation == my_gen && st.trip_fsm.state() == NavTripState::Routing {
                        st.trip_fsm.stop_trip();
                        st.enter_idle_state();
                    }
                }
                if auth_expired.load(Ordering::Acquire) {
                    return Err(NaviError::AuthSessionExpired);
                }
                return Err(err.into());
            }
        };

        let now_sec = current_epoch_sec();
        let ffi_candidates: Vec<RouteCandidate> = outcome
            .plan
            .candidates
            .iter()
            .map(|c| {
                let (notices, _) = eval_route_regs(&c.polyline6, now_sec, &rules);
                RouteCandidate {
                    index: c.index,
                    distance_m: c.distance_m,
                    duration_s: c.duration_s,
                    polyline6: c.polyline6.clone(),
                    steps: c.steps.iter().cloned().map(Into::into).collect(),
                    has_last_mile_walk: c.has_last_mile_walk,
                    last_mile_walk_m: c.last_mile_walk_m,
                    used_offline_engine: c.used_offline_engine,
                    regulations: notices.into_iter().map(Into::into).collect(),
                }
            })
            .collect();

        {
            let mut st = self.lock_state();
            if st.plan_generation == my_gen {
                st.planned_candidates = outcome.plan.candidates;
                st.planned_mode = req_mode;
            }
        }
        Ok(RoutePlanResult {
            candidates: ffi_candidates,
            served_offline: outcome.plan.served_offline,
        })
    }

    pub fn start_trip(&self, route_index: u32) -> Result<u16, NaviError> {
        let mut st = self.lock_state();
        let cand = st
            .planned_candidates
            .iter()
            .find(|c| c.index == route_index)
            .or_else(|| st.planned_candidates.get(route_index as usize))
            .cloned()
            .ok_or(NaviError::RouteNoPath)?;
        let mut route_pts = decode_polyline6(&cand.polyline6)?;
        if route_pts.is_empty() {
            route_pts = cand.steps.iter().map(|s| s.location).collect();
        }
        let tracker = RouteTracker::from_route(route_pts, cand.steps.clone())
            .ok_or(NaviError::RouteNoPath)?;
        let (_, reg_zone_flags) =
            eval_route_regs(&cand.polyline6, current_epoch_sec(), &st.regulation_rules);

        let tid = st.trip_fsm.start_trip(cand.clone())?;
        st.plan_generation = st.plan_generation.wrapping_add(1);
        st.clear_trip_telemetry();
        st.active_mode = st.planned_mode;
        st.scheduler.set_activity(SchedulerActivity::Navigating);
        st.scheduler.set_watch_detached(false);
        st.ble_v2.mark_trip_active();
        st.idle_yield_pending = false;
        let init_step = tracker.initial_step(cand.distance_m);
        st.route_tracker = Some(tracker);
        st.active_zone_flags = reg_zone_flags;
        st.total_rem_m = cand.distance_m;
        st.eta_min = cand.duration_s.div_ceil(60).min(u16::MAX as u32) as u16;
        st.maneuver_id = init_step.maneuver_id;
        st.roundabout_exit = init_step.roundabout_exit;
        st.next_maneuver_id = init_step.next_maneuver_id;
        st.maneuver_dist_m = init_step.maneuver_dist_m;
        st.active_street_name = init_step.street_name;
        let init_maneuver_dist = st.maneuver_dist_m;
        st.freeze_policy.update(init_maneuver_dist);
        Ok(tid)
    }

    pub fn stop_trip(&self) {
        let mut st = self.lock_state();
        st.trip_fsm.stop_trip();
        st.enter_idle_state();
    }

    pub fn start_free_ride(&self) -> u16 {
        let mut st = self.lock_state();
        let tid = st.trip_fsm.start_free_ride();
        st.plan_generation = st.plan_generation.wrapping_add(1);
        st.clear_trip_telemetry();
        st.active_mode = NavTravelMode::Motorcycle;
        st.scheduler.set_activity(SchedulerActivity::FreeRide);
        st.scheduler.set_watch_detached(false);
        st.ble_v2.mark_trip_active();
        st.idle_yield_pending = false;
        tid
    }

    pub fn set_haptic_settings(&self, settings: HapticSettings) {
        self.lock_state().haptic.update_settings(settings.into());
    }

    pub fn add_personal_pin(&self, pin: PersonalPinInput) {
        let sc_pin: ScPinInput = pin.into();
        let mut st = self.lock_state();
        if st.speedcam.add_personal_pin(sc_pin).is_ok() {
            st.personal_pins_backup.push(sc_pin);
        }
    }

    pub fn check_route_regulations(
        &self,
        polyline6: String,
        epoch_sec: i64,
    ) -> Vec<RegulationNotice> {
        let rules = self.lock_state().regulation_rules.clone();
        let (notices, _) = eval_route_regs(&polyline6, epoch_sec, &rules);
        notices.into_iter().map(Into::into).collect()
    }
}
