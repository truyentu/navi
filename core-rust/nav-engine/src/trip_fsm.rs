//! Pure RAM Trip FSM (`Detach != End Trip`, `trip_id` fencing, Arrival Hysteresis,
//! Heading-Aware Off-Route & `0x02` Event Burst `>= 350ms` Debouncer).

use crate::{NavError, RouteCandidate, TripState};

pub const ARRIVAL_RADIUS_M: f64 = 25.0;
pub const ARRIVAL_DWELL_MS: u64 = 3_000;
pub const ARRIVAL_MAX_SPEED_KPH: f64 = 5.0;
pub const DEPARTURE_SPEED_KPH: f64 = 10.0;
pub const DEPARTURE_DIST_M: f64 = 30.0;
pub const OFF_ROUTE_DIST_M: f64 = 35.0;
pub const OFF_ROUTE_DWELL_MS: u64 = 2_500;
pub const OFF_ROUTE_MIN_SPEED_KPH: f64 = 8.0;
pub const REROUTE_HEADING_TOLERANCE_DEG: u16 = 60;
pub const MIN_EVENT_BURST_DEBOUNCE_MS: u64 = 350;

const WATCH_EVENT_STOP_NAV: u8 = 8;
const WATCH_EVENT_DETACHED: u8 = 9;
const WATCH_EVENT_RESYNC: u8 = 10;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WatchEventEffect {
    StaleDropped,
    WatchDetached,
    ResyncRequested,
    StopNavApplied,
    Unhandled,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TripProgressUpdate {
    pub state: TripState,
    pub just_arrived: bool,
    pub premature_arrival_blocked: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RerouteHint {
    pub heading_deg: u16,
    pub heading_tolerance_deg: u16,
}

/// Pure RAM Trip state machine; intentionally implements no disk persistence
/// so `TripState::Arrived` can never survive across application restarts.
#[derive(Debug, Clone)]
pub struct PureRamTripFsm {
    state: TripState,
    active_trip_id: Option<u16>,
    last_issued_trip_id: u16,
    watch_detached: bool,
    departed: bool,
    dwell_start_ms: Option<u64>,
    off_route_start_ms: Option<u64>,
    active_route: Option<RouteCandidate>,
    stale_events_dropped: u64,
}

impl Default for PureRamTripFsm {
    fn default() -> Self {
        Self::new()
    }
}

impl PureRamTripFsm {
    pub fn new() -> Self {
        Self {
            state: TripState::Idle,
            active_trip_id: None,
            last_issued_trip_id: 0,
            watch_detached: false,
            departed: false,
            dwell_start_ms: None,
            off_route_start_ms: None,
            active_route: None,
            stale_events_dropped: 0,
        }
    }

    pub fn state(&self) -> TripState {
        self.state
    }

    pub fn trip_id(&self) -> u16 {
        self.active_trip_id.unwrap_or(0)
    }

    pub fn is_watch_detached(&self) -> bool {
        self.watch_detached
    }

    pub fn stale_events_dropped(&self) -> u64 {
        self.stale_events_dropped
    }

    pub fn active_route(&self) -> Option<&RouteCandidate> {
        self.active_route.as_ref()
    }

    pub fn begin_routing(&mut self) {
        self.state = TripState::Routing;
        self.active_trip_id = None;
        self.dwell_start_ms = None;
        self.off_route_start_ms = None;
    }

    fn next_trip_id(&mut self) -> u16 {
        let next = self.last_issued_trip_id.wrapping_add(1);
        self.last_issued_trip_id = if next == 0 { 1 } else { next };
        self.active_trip_id = Some(self.last_issued_trip_id);
        self.last_issued_trip_id
    }

    pub fn start_trip(&mut self, route: RouteCandidate) -> Result<u16, NavError> {
        if route.steps.is_empty() && route.polyline6.is_empty() {
            return Err(NavError::RouteNoPath);
        }
        let id = self.next_trip_id();
        self.state = TripState::Navigating;
        self.watch_detached = false;
        self.departed = false;
        self.dwell_start_ms = None;
        self.off_route_start_ms = None;
        self.active_route = Some(route);
        Ok(id)
    }

    pub fn start_free_ride(&mut self) -> u16 {
        let id = self.next_trip_id();
        self.state = TripState::Navigating;
        self.watch_detached = false;
        self.departed = false;
        self.dwell_start_ms = None;
        self.off_route_start_ms = None;
        self.active_route = None;
        id
    }

    pub fn stop_trip(&mut self) {
        self.state = TripState::Idle;
        self.active_trip_id = None;
        self.watch_detached = false;
        self.departed = false;
        self.dwell_start_ms = None;
        self.off_route_start_ms = None;
        self.active_route = None;
    }

    pub fn handle_watch_event(&mut self, trip_id: u16, event_type: u8) -> WatchEventEffect {
        let valid_state = matches!(self.state, TripState::Navigating | TripState::Arrived);
        if !valid_state || trip_id == 0 || self.active_trip_id != Some(trip_id) {
            self.stale_events_dropped = self.stale_events_dropped.saturating_add(1);
            return WatchEventEffect::StaleDropped;
        }
        match event_type {
            WATCH_EVENT_DETACHED => {
                // Invariant #3: Detach != End Trip.
                self.watch_detached = true;
                WatchEventEffect::WatchDetached
            }
            WATCH_EVENT_RESYNC => {
                self.watch_detached = false;
                WatchEventEffect::ResyncRequested
            }
            WATCH_EVENT_STOP_NAV => {
                self.stop_trip();
                WatchEventEffect::StopNavApplied
            }
            _ => WatchEventEffect::Unhandled,
        }
    }

    pub fn update_progress(
        &mut self,
        dist_to_dest_m: f64,
        speed_kph: f64,
        dist_from_origin_m: f64,
        now_ms: u64,
    ) -> TripProgressUpdate {
        if self.state != TripState::Navigating
            || !dist_to_dest_m.is_finite()
            || !speed_kph.is_finite()
            || !dist_from_origin_m.is_finite()
            || dist_to_dest_m < 0.0
            || speed_kph < 0.0
            || dist_from_origin_m < 0.0
        {
            return TripProgressUpdate {
                state: self.state,
                just_arrived: false,
                premature_arrival_blocked: false,
            };
        }

        if speed_kph >= DEPARTURE_SPEED_KPH || dist_from_origin_m >= DEPARTURE_DIST_M {
            self.departed = true;
        }

        let mut just_arrived = false;
        let mut premature_arrival_blocked = false;

        if self.active_route.is_some() && self.departed && dist_to_dest_m < ARRIVAL_RADIUS_M {
            if speed_kph < ARRIVAL_MAX_SPEED_KPH {
                match self.dwell_start_ms {
                    None => self.dwell_start_ms = Some(now_ms),
                    Some(start) if now_ms >= start && (now_ms - start) >= ARRIVAL_DWELL_MS => {
                        self.state = TripState::Arrived;
                        just_arrived = true;
                    }
                    Some(_) => {}
                }
            } else {
                self.dwell_start_ms = None;
                premature_arrival_blocked = true;
            }
        } else {
            self.dwell_start_ms = None;
        }

        TripProgressUpdate {
            state: self.state,
            just_arrived,
            premature_arrival_blocked,
        }
    }

    pub fn check_off_route(
        &mut self,
        cross_track_m: f64,
        speed_kph: f64,
        heading_deg: u16,
        now_ms: u64,
    ) -> Option<RerouteHint> {
        if self.state != TripState::Navigating
            || self.active_route.is_none()
            || !cross_track_m.is_finite()
            || !speed_kph.is_finite()
            || cross_track_m < 0.0
            || speed_kph < 0.0
        {
            self.off_route_start_ms = None;
            return None;
        }

        if cross_track_m > OFF_ROUTE_DIST_M && speed_kph > OFF_ROUTE_MIN_SPEED_KPH {
            match self.off_route_start_ms {
                None => {
                    self.off_route_start_ms = Some(now_ms);
                    None
                }
                Some(start) if now_ms >= start && (now_ms - start) >= OFF_ROUTE_DWELL_MS => {
                    self.off_route_start_ms = None;
                    Some(RerouteHint {
                        heading_deg: heading_deg % 360,
                        heading_tolerance_deg: REROUTE_HEADING_TOLERANCE_DEG,
                    })
                }
                Some(_) => None,
            }
        } else {
            self.off_route_start_ms = None;
            None
        }
    }
}

/// Enforces `>= 350ms` debounce between consecutive `0x02` P0 event bursts (`Arrived` bypasses).
#[derive(Debug, Clone)]
pub struct EventBurstDebouncer {
    min_interval_ms: u64,
    last_burst_ms: Option<u64>,
}

impl Default for EventBurstDebouncer {
    fn default() -> Self {
        Self::new(MIN_EVENT_BURST_DEBOUNCE_MS)
    }
}

impl EventBurstDebouncer {
    pub fn new(min_interval_ms: u64) -> Self {
        Self {
            min_interval_ms: min_interval_ms.max(MIN_EVENT_BURST_DEBOUNCE_MS),
            last_burst_ms: None,
        }
    }

    pub fn allow_burst(&mut self, now_ms: u64, is_arrived: bool) -> bool {
        if is_arrived {
            self.last_burst_ms = Some(now_ms);
            return true;
        }
        if let Some(last) = self.last_burst_ms {
            if now_ms < last || now_ms.saturating_sub(last) < self.min_interval_ms {
                return false;
            }
        }
        self.last_burst_ms = Some(now_ms);
        true
    }
}
