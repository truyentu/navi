//! Watch I/O, TX poll/ack, Map Packer (`M06`), and Clean-Room BLE V2 (`M07`) methods on `NaviCoreSession`.

use nav_engine::{TripState as NavTripState, WatchEventEffect};
use uwp_codec_scheduler::{decode_packet, watch_events, UwpPacket};

use crate::error::NaviError;
use crate::session::NaviCoreSession;
use crate::session_io::enqueue_resync_telemetry;
use crate::types::{BleV2Step2Verification, TxPacket, WatchAction};

impl NaviCoreSession {
    pub fn handle_watch_bytes(&self, raw_frame: Vec<u8>) -> Result<Option<WatchAction>, NaviError> {
        let pkt = decode_packet(&raw_frame)?;
        let mut st = self.lock_state();
        match pkt {
            UwpPacket::DeviceCapabilities(cap) => {
                st.profile.check_watch_app_version(cap.watch_app_ver)?;
                Ok(None)
            }
            UwpPacket::WatchEvent(ev) => {
                match ev.event_type {
                    watch_events::STOP_NAV
                    | watch_events::WATCH_DETACHED
                    | watch_events::RESYNC_TRIP => {
                        match st.trip_fsm.handle_watch_event(ev.trip_id, ev.event_type) {
                            WatchEventEffect::StaleDropped => return Ok(None),
                            WatchEventEffect::WatchDetached => {
                                st.scheduler.set_watch_detached(true);
                            }
                            WatchEventEffect::ResyncRequested => {
                                st.scheduler.set_watch_detached(false);
                                st.map_render_degraded = false;
                                enqueue_resync_telemetry(&mut st);
                            }
                            WatchEventEffect::StopNavApplied => {
                                st.enter_idle_state();
                            }
                            WatchEventEffect::Unhandled => {}
                        }
                    }
                    watch_events::MUTE_CALL_ALERT => {
                        st.haptic.mute_call(ev.param1);
                    }
                    watch_events::MAP_RENDER_ERROR => {
                        let active_tid = st.trip_fsm.trip_id();
                        if active_tid != 0 {
                            if ev.trip_id != active_tid {
                                return Ok(None);
                            }
                            st.map_render_degraded = true;
                        }
                    }
                    _ => {}
                }
                Ok(Some(WatchAction {
                    trip_id: ev.trip_id,
                    event_type: ev.event_type,
                    param1: ev.param1,
                    param2: ev.param2,
                    watch_bat_pct: ev.watch_bat_pct,
                    rssi_neg: ev.rssi_neg,
                }))
            }
            _ => Ok(None),
        }
    }

    pub fn poll_next_tx_frame(&self, now_ms: u64) -> Option<TxPacket> {
        let mut st = self.lock_state();
        st.note_timestamp(now_ms);
        st.maybe_arm_ble_idle_yield(now_ms);
        st.scheduler.poll_next(now_ms).map(Into::into)
    }

    pub fn ack_tx_frame(&self, seq: u8, now_ms: u64) {
        let mut st = self.lock_state();
        st.note_timestamp(now_ms);
        let _ = st.scheduler.ack(seq, now_ms);
        st.maybe_arm_ble_idle_yield(now_ms);
    }

    pub fn pack_vector_frame(&self, scale_cm: u16, polyline6: String) -> Result<Vec<u8>, NaviError> {
        let mut st = self.lock_state();
        let next_seq = st.seq.wrapping_add(1);
        let wire =
            map_packer::pack_vector_frame_simple(&st.profile, next_seq, scale_cm, &polyline6)?;
        st.seq = next_seq;
        Ok(wire)
    }

    pub fn pack_micro_bitmap(
        &self,
        trip_id: u16,
        bitmap_id: u8,
        width: u8,
        height: u8,
        png_bytes: Vec<u8>,
    ) -> Result<Vec<Vec<u8>>, NaviError> {
        let mut st = self.lock_state();
        let start_seq = st.seq.wrapping_add(1);
        let frames = map_packer::pack_micro_bitmap(
            &st.profile,
            start_seq,
            trip_id,
            bitmap_id,
            width,
            height,
            &png_bytes,
            None,
        )?;
        st.seq = st.seq.wrapping_add(frames.len() as u8);
        Ok(frames)
    }

    pub fn ble_v2_start_auth(&self, phone_nonce_16: Vec<u8>) -> Result<Vec<u8>, NaviError> {
        let mut st = self.lock_state();
        let frame = st.ble_v2.start_auth(&phone_nonce_16)?;
        st.idle_yield_pending = false;
        Ok(frame)
    }

    pub fn ble_v2_verify_step2_candidates(
        &self,
        phone_nonce_16: Vec<u8>,
        watch_nonce_16: Vec<u8>,
        watch_hmac_32: Vec<u8>,
        candidate_keys: Vec<Vec<u8>>,
    ) -> Result<BleV2Step2Verification, NaviError> {
        Ok(self
            .lock_state()
            .ble_v2
            .verify_step2_candidates(
                &phone_nonce_16,
                &watch_nonce_16,
                &watch_hmac_32,
                &candidate_keys,
            )?
            .into())
    }

    pub fn ble_v2_build_step3(
        &self,
        least_privilege_capability: u32,
        phone_name: String,
    ) -> Result<Vec<u8>, NaviError> {
        let mut st = self.lock_state();
        let frame = st
            .ble_v2
            .build_step3(least_privilege_capability, &phone_name)?;
        if st.trip_fsm.state() != NavTripState::Navigating {
            st.idle_yield_pending = true;
        }
        Ok(frame)
    }

    pub fn ble_v2_encrypt_frame(&self, plaintext: Vec<u8>) -> Result<Vec<u8>, NaviError> {
        Ok(self.lock_state().ble_v2.encrypt_frame(&plaintext)?)
    }

    pub fn ble_v2_decrypt_frame(&self, ciphertext: Vec<u8>) -> Result<Vec<u8>, NaviError> {
        Ok(self.lock_state().ble_v2.decrypt_frame(&ciphertext)?)
    }

    pub fn ble_v2_should_yield_idle(&self, now_ms: u64) -> bool {
        let mut st = self.lock_state();
        st.maybe_arm_ble_idle_yield(now_ms);
        st.ble_v2.should_yield_idle(now_ms)
    }
}
