//! 3-Tier Latest-Only Single-In-Flight TX Scheduler with Zero-Spam Idle Silence.

use std::collections::VecDeque;

use crate::codec::decode_packet;
use crate::packets::{
    MSG_CALL_ALERT, MSG_DEVICE_CAPABILITIES, MSG_MICRO_BITMAP, MSG_NAV_TELEMETRY,
    MSG_VECTOR_POLYLINE, MSG_WATCH_EVENT,
};
use crate::{DeviceProfile, UwpError};

pub const DEFAULT_P0_CAPACITY: usize = 32;
const MIN_FORCE_UNLOCK_MS: u64 = 100;
const MAX_P2_BATCH_LEN: usize = u8::MAX as usize;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TxPriority {
    P0Critical,
    P1LatestTelemetry,
    P2PreemptibleMap,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TxPacket {
    pub priority: TxPriority,
    pub seq: u8,
    pub wire_bytes: Vec<u8>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SchedulerActivity {
    Idle,
    Navigating,
    FreeRide,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SchedulerStats {
    pub tx_dispatched: u64,
    pub p1_overwritten: u64,
    pub p2_replaced: u64,
    pub dropped_idle_silence: u64,
    pub dropped_detached_map: u64,
    pub force_unlocks: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct InFlight {
    seq: u8,
    sent_at_ms: u64,
}

#[derive(Debug, Clone)]
pub struct TxScheduler {
    profile: DeviceProfile,
    activity: SchedulerActivity,
    watch_detached: bool,
    p0_capacity: usize,
    p0_queue: VecDeque<TxPacket>,
    p1_slot: Option<TxPacket>,
    p2_queue: VecDeque<TxPacket>,
    in_flight: Option<InFlight>,
    stats: SchedulerStats,
}

fn check_priority_contract(msg_type: u8, priority: TxPriority) -> Result<(), UwpError> {
    let valid = match msg_type {
        MSG_DEVICE_CAPABILITIES | MSG_WATCH_EVENT | MSG_CALL_ALERT => {
            priority == TxPriority::P0Critical
        }
        MSG_NAV_TELEMETRY => {
            matches!(priority, TxPriority::P1LatestTelemetry | TxPriority::P0Critical)
        }
        MSG_VECTOR_POLYLINE | MSG_MICRO_BITMAP => priority == TxPriority::P2PreemptibleMap,
        _ => false,
    };
    if !valid {
        return Err(UwpError::OutOfRange {
            field: "priority",
            detail: format!("msg_type 0x{msg_type:02X} incompatible with {priority:?}"),
        });
    }
    Ok(())
}

fn validate_packet_for_profile(profile: &DeviceProfile, packet: &TxPacket) -> Result<u8, UwpError> {
    let decoded = decode_packet(&packet.wire_bytes)?;
    if decoded.seq() != packet.seq {
        return Err(UwpError::OutOfRange {
            field: "tx_seq",
            detail: format!("envelope seq {} != wire seq {}", packet.seq, decoded.seq()),
        });
    }
    let msg_type = decoded.msg_type();
    check_priority_contract(msg_type, packet.priority)?;
    profile.check_packet_limits(&decoded)?;
    profile.check_transport_fit(packet.wire_bytes.len())?;
    Ok(msg_type)
}

impl TxScheduler {
    pub fn new(profile: DeviceProfile) -> Self {
        Self::with_p0_capacity(profile, DEFAULT_P0_CAPACITY)
    }

    pub fn try_new(profile: DeviceProfile) -> Result<Self, UwpError> {
        profile.validate()?;
        Ok(Self::new(profile))
    }

    pub fn with_p0_capacity(profile: DeviceProfile, p0_capacity: usize) -> Self {
        Self {
            profile,
            activity: SchedulerActivity::Idle,
            watch_detached: false,
            p0_capacity: p0_capacity.max(1),
            p0_queue: VecDeque::new(),
            p1_slot: None,
            p2_queue: VecDeque::new(),
            in_flight: None,
            stats: SchedulerStats::default(),
        }
    }

    /// Switches active `DeviceProfile`, validating the new profile, clearing incompatible
    /// queued frames (e.g. `0x04` bitmap when switching to `VECTOR_CANVAS`), and resetting
    /// `in_flight` when switching to a different watch model.
    pub fn set_profile(&mut self, profile: DeviceProfile) -> Result<(), UwpError> {
        profile.validate()?;
        let model_changed = self.profile.model_id != profile.model_id;
        let tier_changed = self.profile.render.tier != profile.render.tier;
        self.profile = profile;

        if model_changed || tier_changed {
            self.p2_queue.clear();
        }
        if model_changed {
            self.in_flight = None;
        }
        let profile = &self.profile;
        self.p0_queue
            .retain(|p| validate_packet_for_profile(profile, p).is_ok());
        if self
            .p1_slot
            .as_ref()
            .is_some_and(|p| validate_packet_for_profile(profile, p).is_err())
        {
            self.p1_slot = None;
        }
        if self
            .p2_queue
            .iter()
            .any(|p| validate_packet_for_profile(profile, p).is_err())
        {
            self.p2_queue.clear();
        }
        Ok(())
    }

    pub fn set_activity(&mut self, activity: SchedulerActivity) {
        self.activity = activity;
        if activity == SchedulerActivity::Idle {
            self.p1_slot = None;
            self.p2_queue.clear();
            // Retain only active 0x06 CallAlert packets during Idle; purge stale nav P0 bursts.
            // Preserve `in_flight` to keep transport-layer single-in-flight intact.
            self.p0_queue
                .retain(|p| p.wire_bytes.get(1) == Some(&MSG_CALL_ALERT));
        }
    }

    /// Purges stale non-critical slots (`P1` telemetry & `P2` map frames) on terminal
    /// transitions such as `Navigating -> Arrived`, preserving `P0` (`ARRIVED`, `0x06 CallAlert`)
    /// and transport `in_flight`.
    pub fn clear_non_critical(&mut self) {
        self.p1_slot = None;
        self.p2_queue.clear();
    }

    pub fn activity(&self) -> SchedulerActivity {
        self.activity
    }

    pub fn set_watch_detached(&mut self, detached: bool) {
        self.watch_detached = detached;
        if detached {
            self.p2_queue.clear();
        }
    }

    pub fn is_watch_detached(&self) -> bool {
        self.watch_detached
    }

    pub fn is_eco_long_straight(&self, maneuver_dist_m: u32) -> bool {
        maneuver_dist_m > self.profile.effective_long_straight_freeze_m()
    }

    fn validate_tx_packet(&self, packet: &TxPacket) -> Result<u8, UwpError> {
        validate_packet_for_profile(&self.profile, packet)
    }

    pub fn enqueue(&mut self, packet: TxPacket) -> Result<bool, UwpError> {
        let msg_type = self.validate_tx_packet(&packet)?;

        if self.activity == SchedulerActivity::Idle
            && (packet.priority != TxPriority::P0Critical || msg_type != MSG_CALL_ALERT)
        {
            self.stats.dropped_idle_silence = self.stats.dropped_idle_silence.saturating_add(1);
            return Ok(false);
        }

        if self.watch_detached && packet.priority == TxPriority::P2PreemptibleMap {
            self.stats.dropped_detached_map = self.stats.dropped_detached_map.saturating_add(1);
            return Ok(false);
        }

        match packet.priority {
            TxPriority::P0Critical => self.push_p0(packet)?,
            TxPriority::P1LatestTelemetry => {
                if self.p1_slot.replace(packet).is_some() {
                    self.stats.p1_overwritten = self.stats.p1_overwritten.saturating_add(1);
                }
            }
            TxPriority::P2PreemptibleMap => {
                if !self.p2_queue.is_empty() {
                    self.stats.p2_replaced = self.stats.p2_replaced.saturating_add(1);
                }
                self.p2_queue.clear();
                self.p2_queue.push_back(packet);
            }
        }
        Ok(true)
    }

    /// Explicit foreground Device Dashboard P0 enqueue (handshake 0x01 / explicit ACK 0x05).
    pub fn enqueue_foreground_p0(&mut self, packet: TxPacket) -> Result<bool, UwpError> {
        if packet.priority != TxPriority::P0Critical {
            return Err(UwpError::OutOfRange {
                field: "priority",
                detail: "enqueue_foreground_p0 requires P0Critical".into(),
            });
        }
        let msg_type = self.validate_tx_packet(&packet)?;
        if !matches!(msg_type, MSG_DEVICE_CAPABILITIES | MSG_WATCH_EVENT | MSG_CALL_ALERT) {
            return Err(UwpError::OutOfRange {
                field: "msg_type",
                detail: format!("0x{msg_type:02X} not allowed for foreground Idle P0"),
            });
        }
        self.push_p0(packet)?;
        Ok(true)
    }

    pub fn enqueue_p2_batch(&mut self, packets: Vec<TxPacket>) -> Result<bool, UwpError> {
        if packets.is_empty() {
            return Ok(false);
        }
        if packets.len() > MAX_P2_BATCH_LEN {
            return Err(UwpError::OutOfRange {
                field: "p2_batch_len",
                detail: format!("{} > {MAX_P2_BATCH_LEN}", packets.len()),
            });
        }
        for pkt in &packets {
            if pkt.priority != TxPriority::P2PreemptibleMap {
                return Err(UwpError::OutOfRange {
                    field: "priority",
                    detail: "enqueue_p2_batch accepts only P2PreemptibleMap packets".into(),
                });
            }
            self.validate_tx_packet(pkt)?;
        }
        if self.activity == SchedulerActivity::Idle {
            self.stats.dropped_idle_silence = self
                .stats
                .dropped_idle_silence
                .saturating_add(packets.len() as u64);
            return Ok(false);
        }
        if self.watch_detached {
            self.stats.dropped_detached_map = self
                .stats
                .dropped_detached_map
                .saturating_add(packets.len() as u64);
            return Ok(false);
        }
        if !self.p2_queue.is_empty() {
            self.stats.p2_replaced = self.stats.p2_replaced.saturating_add(1);
        }
        self.p2_queue.clear();
        self.p2_queue.extend(packets);
        Ok(true)
    }

    fn push_p0(&mut self, packet: TxPacket) -> Result<(), UwpError> {
        if self.p0_queue.len() >= self.p0_capacity {
            return Err(UwpError::QueueFull {
                capacity: self.p0_capacity,
            });
        }
        self.p0_queue.push_back(packet);
        Ok(())
    }

    pub fn poll_next(&mut self, now_ms: u64) -> Option<TxPacket> {
        if let Some(flight) = self.in_flight {
            let unlock_ms = (self.profile.transport.force_unlock_ms as u64).max(MIN_FORCE_UNLOCK_MS);
            if now_ms < flight.sent_at_ms || now_ms.saturating_sub(flight.sent_at_ms) < unlock_ms {
                return None;
            }
            self.in_flight = None;
            self.stats.force_unlocks = self.stats.force_unlocks.saturating_add(1);
        }

        let next = self.p0_queue.pop_front().or_else(|| {
            if self.activity == SchedulerActivity::Idle {
                None
            } else if let Some(p1) = self.p1_slot.take() {
                Some(p1)
            } else if !self.watch_detached {
                self.p2_queue.pop_front()
            } else {
                None
            }
        })?;

        self.in_flight = Some(InFlight {
            seq: next.seq,
            sent_at_ms: now_ms,
        });
        self.stats.tx_dispatched = self.stats.tx_dispatched.saturating_add(1);
        Some(next)
    }

    pub fn ack(&mut self, seq: u8, _now_ms: u64) -> bool {
        if self.in_flight.is_some_and(|f| f.seq == seq) {
            self.in_flight = None;
            true
        } else {
            false
        }
    }

    pub fn stats(&self) -> SchedulerStats {
        self.stats
    }
}
