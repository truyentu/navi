//! Telemetry streaming (`push_sensor_sample`), `get_trip_snapshot`, resync `0x02`, and `0x06 CallAlert`.

use nav_engine::{
    GeoPoint as NavGeoPoint, TravelMode as NavTravelMode, TripState as NavTripState,
    MANEUVER_ARRIVE, MIN_EVENT_BURST_DEBOUNCE_MS,
};
use speedcam_engine::RiderQuery;
use uwp_codec_scheduler::{
    call_flags, encode_packet, nav_flags, truncate_utf8, zone_flags, CallAlertPacket, HapticCode,
    HapticRequest, NavTelemetryPacket, TxPacket as UwpTxPacket, TxPriority as UwpTxPriority,
    UwpPacket, MAX_02_STREET_BYTES, MAX_06_CALLER_BYTES,
};

use crate::route_progress::maneuver_haptic_code;
use crate::session::{NaviCoreSession, SessionState};
use crate::types::{CallAlertInput, SensorSample, TripSnapshot, TripState};

const OVERSPEED_MARGIN_KPH: f32 = 3.0;

fn compute_zone_flags(st: &SessionState) -> u8 {
    st.active_zone_flags
        | if st.freeze_policy.is_frozen() || st.map_render_degraded {
            zone_flags::ECO_HUD_MODE
        } else {
            0
        }
}

fn compute_total_rem_hm(total_rem_m: u32) -> u16 {
    total_rem_m
        .saturating_add(50)
        .saturating_div(100)
        .min(u16::MAX as u32) as u16
}

struct TelemetryEmit {
    arrived: bool,
    off_route: bool,
    in_tunnel: bool,
    overspeed: bool,
    wake_screen: bool,
    gps_weak: bool,
    ts_delta_ms: u16,
    speed_kph_x10: u16,
    heading_deg: u16,
    haptic_code: u8,
}

fn enqueue_nav_telemetry(st: &mut SessionState, emit: TelemetryEmit) {
    let mut flags = 0u8;
    flags |= if emit.arrived { nav_flags::ARRIVED } else { nav_flags::NAV_ACTIVE };
    if emit.off_route { flags |= nav_flags::OFF_ROUTE; }
    if emit.in_tunnel { flags |= nav_flags::IN_TUNNEL; }
    if emit.overspeed { flags |= nav_flags::SPEED_EXCEEDED; }
    if emit.wake_screen { flags |= nav_flags::WAKE_SCREEN_NOW; }
    if emit.gps_weak { flags |= nav_flags::GPS_WEAK; }
    if st.speed_limit_verified { flags |= nav_flags::SPEED_LIMIT_VERIFIED; }

    let (cam_type, cam_dist_m) = st.last_cam_alert.map_or((0, 0), |c| (c.cam_type, c.dist_m));
    let seq = st.next_seq();
    let street_utf8 = truncate_utf8(&st.active_street_name, MAX_02_STREET_BYTES).to_owned();
    let pkt = UwpPacket::NavTelemetry(NavTelemetryPacket {
        seq,
        flags,
        trip_id: st.trip_fsm.trip_id(),
        ts_delta_ms: emit.ts_delta_ms,
        speed_kph_x10: emit.speed_kph_x10,
        speed_limit_kph: st.speed_limit_kph,
        cam_type,
        cam_dist_m,
        maneuver_id: st.maneuver_id.min(15),
        roundabout_exit: st.roundabout_exit.min(8),
        maneuver_dist_m: st.maneuver_dist_m,
        eta_min: st.eta_min,
        total_rem_hm: compute_total_rem_hm(st.total_rem_m),
        heading_deg: emit.heading_deg % 360,
        haptic_code: emit.haptic_code,
        next_maneuver_id: st.next_maneuver_id.min(15),
        zone_flags: compute_zone_flags(st),
        street_utf8,
    });
    if let Ok(wire_bytes) = encode_packet(&pkt) {
        if emit.arrived {
            st.scheduler.clear_non_critical();
        }
        let priority = if emit.arrived {
            UwpTxPriority::P0Critical
        } else {
            UwpTxPriority::P1LatestTelemetry
        };
        let _ = st.scheduler.enqueue(UwpTxPacket { priority, seq, wire_bytes });
    }
}

/// Immediately enqueues a fresh `0x02 NavTelemetry` snapshot after watch `RESYNC_TRIP`.
pub(crate) fn enqueue_resync_telemetry(st: &mut SessionState) {
    let fsm_state = st.trip_fsm.state();
    if !matches!(fsm_state, NavTripState::Navigating | NavTripState::Arrived) {
        return;
    }
    let arrived = fsm_state == NavTripState::Arrived;
    let (speed_kph_x10, heading_deg, in_tunnel, gps_weak, overspeed) = match st.last_ui_fix {
        Some(ui) => {
            let spd = if !arrived && !ui.zupt_locked {
                (ui.speed_kph * 10.0).round().clamp(0.0, u16::MAX as f32) as u16
            } else {
                0
            };
            let over = !arrived
                && st.speed_limit_kph > 0
                && ui.speed_kph > (st.speed_limit_kph as f32) + OVERSPEED_MARGIN_KPH;
            (spd, ui.heading_deg % 360, ui.in_tunnel, ui.gps_weak, over)
        }
        None => (0, 0, false, false, false),
    };
    enqueue_nav_telemetry(
        st,
        TelemetryEmit {
            arrived,
            off_route: false,
            in_tunnel,
            overspeed,
            wake_screen: true,
            gps_weak,
            ts_delta_ms: 1_000,
            speed_kph_x10,
            heading_deg,
            haptic_code: 0,
        },
    );
}

impl NaviCoreSession {
    pub fn get_trip_snapshot(&self) -> TripSnapshot {
        let st = self.lock_state();
        let state: TripState = st.trip_fsm.state().into();
        let (snapped_lat, snapped_lon, heading_deg, speed_kph_x10) = match st.last_ui_fix {
            Some(fix) => {
                let spd = if state == TripState::Navigating && !fix.zupt_locked {
                    (fix.speed_kph * 10.0).round().clamp(0.0, u16::MAX as f32) as u16
                } else {
                    0
                };
                let (lat, lon) = if state == TripState::Navigating {
                    st.last_snapped_pos.map_or((fix.lat, fix.lon), |p| (p.lat, p.lon))
                } else {
                    (fix.lat, fix.lon)
                };
                (lat, lon, fix.heading_deg, spd)
            }
            None => (0.0, 0.0, 0, 0),
        };
        let (cam_type, cam_dist_m) = match st.last_cam_alert {
            Some(cam) => (cam.cam_type, cam.dist_m),
            None => (0, 0),
        };
        TripSnapshot {
            state,
            trip_id: st.trip_fsm.trip_id(),
            snapped_lat,
            snapped_lon,
            heading_deg,
            speed_kph_x10,
            speed_limit_kph: st.speed_limit_kph,
            speed_limit_verified: st.speed_limit_verified,
            cam_type,
            cam_dist_m,
            zone_flags: compute_zone_flags(&st),
            maneuver_id: st.maneuver_id,
            maneuver_dist_m: st.maneuver_dist_m,
            eta_min: st.eta_min,
            total_rem_hm: compute_total_rem_hm(st.total_rem_m),
            street_name: st.active_street_name.clone(),
            watch_detached: st.trip_fsm.is_watch_detached(),
        }
    }

    pub fn push_sensor_sample(&self, sample: SensorSample) {
        let gnss_sample: gnss_fusion::SensorSample = sample.into();
        let mut st = self.lock_state();
        let Some(fused) = st.fusion.push_sample(&gnss_sample) else {
            return;
        };
        st.note_timestamp(sample.timestamp_ms);
        st.last_ui_fix = Some(fused.ui_fix);

        let ui = fused.ui_fix;
        let rider = RiderQuery {
            lat: ui.lat,
            lon: ui.lon,
            heading_deg: ui.heading_deg,
            speed_mps: ui.speed_kph / 3.6,
            road_level_z: ui.road_level_z,
        };
        let cam_alert = st.speedcam.query_nearest_alert(&rider);
        st.last_cam_alert = cam_alert;
        match cam_alert {
            Some(cam) if cam.speed_limit_kph > 0 => {
                st.speed_limit_kph = cam.speed_limit_kph;
                st.speed_limit_verified = cam.verified;
            }
            _ => {
                st.speed_limit_kph = 0;
                st.speed_limit_verified = false;
            }
        }

        if st.trip_fsm.state() != NavTripState::Navigating {
            return;
        }

        let pos = NavGeoPoint {
            lat: ui.lat,
            lon: ui.lon,
        };
        let mut just_arrived = false;
        let mut is_off_route = false;

        if let Some(prog) = st.route_tracker.as_mut().map(|tr| tr.update(pos)) {
            st.last_snapped_pos = Some(prog.snapped);
            st.total_rem_m = prog.total_rem_m;
            st.maneuver_id = prog.step.maneuver_id;
            st.roundabout_exit = prog.step.roundabout_exit;
            st.next_maneuver_id = prog.step.next_maneuver_id;
            st.maneuver_dist_m = prog.step.maneuver_dist_m;
            st.active_street_name = prog.step.street_name;
            let min_spd_mps = match st.active_mode {
                NavTravelMode::Walk => 1.35_f32,
                NavTravelMode::Motorcycle | NavTravelMode::Car => 5.0_f32,
            };
            let spd_mps = (ui.speed_kph / 3.6).max(min_spd_mps) as f64;
            st.eta_min = ((prog.total_rem_m as f64) / spd_mps / 60.0)
                .ceil()
                .clamp(0.0, u16::MAX as f64) as u16;
            let maneuver_dist = st.maneuver_dist_m;
            st.freeze_policy.update(maneuver_dist);

            let fsm_upd = st.trip_fsm.update_progress(
                prog.dist_to_dest_m,
                ui.speed_kph as f64,
                prog.dist_from_origin_m,
                sample.timestamp_ms,
            );
            just_arrived = fsm_upd.just_arrived;
            if just_arrived {
                st.scheduler.clear_non_critical();
                st.ble_v2.mark_trip_idle(sample.timestamp_ms);
                st.idle_yield_pending = false;
                st.maneuver_id = MANEUVER_ARRIVE;
                st.roundabout_exit = 0;
                st.next_maneuver_id = 0;
                st.maneuver_dist_m = 0;
                st.total_rem_m = 0;
                st.eta_min = 0;
                st.freeze_policy.reset();
            } else {
                is_off_route = st
                    .trip_fsm
                    .check_off_route(
                        prog.cross_track_m,
                        ui.speed_kph as f64,
                        ui.heading_deg,
                        sample.timestamp_ms,
                    )
                    .is_some();
            }
        }

        let overspeed = !just_arrived
            && st.speed_limit_kph > 0
            && ui.speed_kph > (st.speed_limit_kph as f32) + OVERSPEED_MARGIN_KPH;
        let cur_maneuver_dist = st.maneuver_dist_m;
        let selected_haptic = if just_arrived {
            let r = HapticRequest { code: HapticCode::Arrived, maneuver_dist_m: Some(0), call_id: None };
            st.haptic.is_request_enabled(r).then_some(r)
        } else {
            let turn = maneuver_haptic_code(st.maneuver_id, cur_maneuver_dist);
            [
                is_off_route.then_some(HapticCode::OffRoute),
                cam_alert.map(|_| HapticCode::SpeedCamAlert),
                overspeed.then_some(HapticCode::OverSpeed),
                (turn != HapticCode::None).then_some(turn),
            ]
            .into_iter()
            .flatten()
            .find_map(|code| {
                let r = HapticRequest { code, maneuver_dist_m: Some(cur_maneuver_dist), call_id: None };
                st.haptic.is_request_enabled(r).then_some(r)
            })
        };

        let wants_burst = just_arrived || is_off_route || selected_haptic.is_some();
        if fused.watch_fix.is_none() {
            if !wants_burst {
                return;
            }
            if !just_arrived
                && st.last_burst_ms.is_some_and(|last| {
                    sample.timestamp_ms < last
                        || sample.timestamp_ms.saturating_sub(last) < MIN_EVENT_BURST_DEBOUNCE_MS
                })
            {
                return;
            }
        }
        let haptic_code = selected_haptic
            .map_or(HapticCode::None, |req| st.haptic.evaluate(req, sample.timestamp_ms));
        if just_arrived {
            st.burst_debouncer.allow_burst(sample.timestamp_ms, true);
            st.last_burst_ms = Some(sample.timestamp_ms);
        } else if fused.watch_fix.is_none() {
            if !is_off_route && haptic_code == HapticCode::None {
                return;
            }
            if !st.burst_debouncer.allow_burst(sample.timestamp_ms, false) {
                return;
            }
            st.last_burst_ms = Some(sample.timestamp_ms);
        }

        let ts_delta_ms = st
            .last_watch_tx_ms
            .map(|prev| sample.timestamp_ms.saturating_sub(prev).min(u16::MAX as u64) as u16)
            .unwrap_or(1_000);
        st.last_watch_tx_ms = Some(sample.timestamp_ms);

        let speed_kph_x10 = if just_arrived {
            0
        } else {
            fused.watch_fix.map(|w| w.speed_kph_x10).unwrap_or_else(|| {
                if ui.zupt_locked {
                    0
                } else {
                    (ui.speed_kph * 10.0).round().clamp(0.0, u16::MAX as f32) as u16
                }
            })
        };
        enqueue_nav_telemetry(
            &mut st,
            TelemetryEmit {
                arrived: just_arrived,
                off_route: is_off_route,
                in_tunnel: ui.in_tunnel,
                overspeed,
                wake_screen: haptic_code != HapticCode::None || just_arrived,
                gps_weak: ui.gps_weak,
                ts_delta_ms,
                speed_kph_x10,
                heading_deg: ui.heading_deg,
                haptic_code: haptic_code.as_u8(),
            },
        );
    }

    pub fn push_incoming_call(&self, call: CallAlertInput) {
        if !(1..=6).contains(&call.app_id) {
            return;
        }
        let mut st = self.lock_state();
        if call.is_ended {
            st.haptic.clear_muted_call(call.call_id);
        }
        let now_ms = st.last_known_ms.unwrap_or(0);
        let ring_req = HapticRequest {
            code: HapticCode::IncomingCallLoop,
            maneuver_dist_m: None,
            call_id: Some(call.call_id),
        };
        let ring_allowed = call.is_ringing
            && !call.is_ended
            && st.haptic.evaluate(ring_req, now_ms) == HapticCode::IncomingCallLoop;
        let mut flags = 0u8;
        if ring_allowed { flags |= call_flags::RINGING_LOOP; }
        if call.is_ended { flags |= call_flags::CALL_ENDED_OR_ANSWERED; }
        if call.is_video_call { flags |= call_flags::IS_VIDEO_CALL; }
        let seq = st.next_seq();
        let caller_utf8 = truncate_utf8(&call.caller_name, MAX_06_CALLER_BYTES).to_owned();
        let pkt = UwpPacket::CallAlert(CallAlertPacket {
            seq, flags, call_id: call.call_id, app_id: call.app_id, caller_utf8,
        });
        if let Ok(wire_bytes) = encode_packet(&pkt) {
            let _ = st.scheduler.enqueue(UwpTxPacket {
                priority: UwpTxPriority::P0Critical, seq, wire_bytes,
            });
        }
    }
}
