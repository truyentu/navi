//! TDD tests for `M07 ble-v2-cleanroom`: HKDF-SHA256, Step-2 local HMAC `< 1ms`,
//! Least-Privilege capability guard, AES-128-CCM & AES-128-CTR, Auto-Yield `30s`, SPP v2 & MASS.

use std::time::Instant;

use ble_v2_cleanroom::{
    compute_step2_hmac, derive_session_keys, detect_masked_auth_key, encode_spp_v2_segments,
    validate_least_privilege_mask, verify_step2_hmac_ct, BleCipherSession, BleError, BleV2Session,
    BleV2State, CipherMode, MassInstallSession, MassOpcode, SppChannel, SppV2Reassembler,
    AUTO_YIELD_IDLE_MS, DEFAULT_BLE_CHUNK_BYTES, LEAST_PRIVILEGE_DEFAULT_MASK, MAX_RPK_BYTES,
    PREPARE_RETRY_BACKOFF_MS,
};
use sha2::{Digest, Sha256};

#[test]
fn step2_local_hmac_candidate_verification_runs_under_1ms_and_detects_masked_keys() {
    let phone_nonce = [0x11u8; 16];
    let watch_nonce = [0x22u8; 16];
    let real_key = [0xA5u8; 16];
    let derived = derive_session_keys(&real_key, &phone_nonce, &watch_nonce).unwrap();
    let watch_hmac = compute_step2_hmac(&derived.dec_key, &phone_nonce, &watch_nonce);
    assert!(verify_step2_hmac_ct(&watch_hmac, &watch_hmac));

    // Build 10 candidates with real_key at index 7.
    let mut candidates: Vec<Vec<u8>> = (0..10u8).map(|i| vec![0x30 + i; 16]).collect();
    candidates[7] = real_key.to_vec();

    let mut session = BleV2Session::new(CipherMode::Aes128Ccm);
    let step1 = session.start_auth(&phone_nonce).unwrap();
    assert_eq!(step1.len(), 18);
    assert_eq!(session.state(), BleV2State::Step1Sent);

    let t0 = Instant::now();
    let res = session
        .verify_step2_candidates(&phone_nonce, &watch_nonce, &watch_hmac, &candidates)
        .unwrap();
    let elapsed_us = t0.elapsed().as_micros();
    assert!(res.matched);
    assert_eq!(res.matched_candidate_idx, Some(7));
    assert_eq!(res.session_enc_key.as_deref(), Some(derived.enc_key.as_slice()));
    assert_eq!(res.session_dec_key.as_deref(), Some(derived.dec_key.as_slice()));
    assert_eq!(session.state(), BleV2State::Step2Verified);
    #[cfg(not(debug_assertions))]
    assert!(elapsed_us < 1_000, "Step-2 local HMAC took {elapsed_us}us (> 1ms)");
    #[cfg(debug_assertions)]
    assert!(elapsed_us < 10_000, "Step-2 local HMAC took {elapsed_us}us");

    // Masked/redacted log keys detected accurately as AuthKeyMasked.
    assert!(detect_masked_auth_key(b"****************"));
    assert!(detect_masked_auth_key(&[0u8; 16]));
    let mut s_masked = BleV2Session::new(CipherMode::Aes128Ccm);
    s_masked.start_auth(&phone_nonce).unwrap();
    let err = s_masked
        .verify_step2_candidates(
            &phone_nonce,
            &watch_nonce,
            &watch_hmac,
            &[b"****************".to_vec()],
        )
        .unwrap_err();
    assert_eq!(err, BleError::AuthKeyMasked);

    // Wrong candidates return matched=false cleanly.
    let mut s_wrong = BleV2Session::new(CipherMode::Aes128Ccm);
    s_wrong.start_auth(&phone_nonce).unwrap();
    let miss = s_wrong
        .verify_step2_candidates(&phone_nonce, &watch_nonce, &watch_hmac, &[vec![0x99; 16]])
        .unwrap();
    assert!(!miss.matched);
    assert_eq!(miss.matched_candidate_idx, None);
}

#[test]
fn step3_least_privilege_mask_forbids_zero_and_all_ones_and_supports_ccm_ctr() {
    let all_ones_mask = u32::from_le_bytes([0xFF, 0xFF, 0xFF, 0xFF]);
    assert!(validate_least_privilege_mask(0).is_err());
    assert!(validate_least_privilege_mask(all_ones_mask).is_err());
    assert!(validate_least_privilege_mask(0x00FF_0001).is_err());
    assert_eq!(
        validate_least_privilege_mask(LEAST_PRIVILEGE_DEFAULT_MASK).unwrap(),
        LEAST_PRIVILEGE_DEFAULT_MASK
    );

    let phone_nonce = [0x44u8; 16];
    let watch_nonce = [0x55u8; 16];
    let key = [0x77u8; 16];
    let derived = derive_session_keys(&key, &phone_nonce, &watch_nonce).unwrap();
    let hmac = compute_step2_hmac(&derived.dec_key, &phone_nonce, &watch_nonce);

    for mode in [CipherMode::Aes128Ccm, CipherMode::Aes128Ctr] {
        let mut phone = BleV2Session::new(mode);
        phone.start_auth(&phone_nonce).unwrap();
        phone
            .verify_step2_candidates(&phone_nonce, &watch_nonce, &hmac, &[key.to_vec()])
            .unwrap();
        assert!(phone.build_step3(all_ones_mask, "iPhone 15").is_err());
        assert!(phone.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "").is_err());

        let step3 = phone
            .build_step3(
                LEAST_PRIVILEGE_DEFAULT_MASK,
                "Điện thoại Quận 1 - Navi2 Điều hướng",
            )
            .unwrap();
        assert!(!step3.is_empty());
        assert_eq!(phone.state(), BleV2State::Authenticated);

        // Genuine watch-side peer with swapped enc/dec keys decrypts Step-3 & app frames.
        let mut watch_cipher = BleCipherSession::new(derived.swapped(), mode);
        let step3_plain = watch_cipher.decrypt_frame(&step3).unwrap();
        assert_eq!(&step3_plain[0..2], &[0x01, 0x03]);
        assert_eq!(
            u32::from_le_bytes([step3_plain[2], step3_plain[3], step3_plain[4], step3_plain[5]]),
            LEAST_PRIVILEGE_DEFAULT_MASK
        );
        let name_len = step3_plain[6] as usize;
        assert!(name_len > 0 && name_len <= 32);
        let decoded_name = std::str::from_utf8(&step3_plain[7..7 + name_len]).unwrap();
        assert!(decoded_name.starts_with("Điện thoại"));

        // Phone -> Watch round-trip.
        let ct = phone.encrypt_frame(b"UWP-NAV-FRAME-0x02").unwrap();
        assert_ne!(ct, b"UWP-NAV-FRAME-0x02");
        assert_eq!(watch_cipher.decrypt_frame(&ct).unwrap(), b"UWP-NAV-FRAME-0x02");

        // Replay of an already-decrypted frame MUST fail.
        assert!(matches!(
            watch_cipher.decrypt_frame(&ct),
            Err(BleError::CryptoError(_))
        ));

        // Watch -> Phone round-trip + CCM tag/AAD tamper & anti-DoS replay window protection.
        let watch_ct = watch_cipher.encrypt_frame(b"WATCH-EVENT-0x05").unwrap();
        if mode == CipherMode::Aes128Ccm {
            let mut bad_tag = watch_ct.clone();
            *bad_tag.last_mut().unwrap() ^= 0x01;
            assert!(matches!(
                phone.decrypt_frame(&bad_tag),
                Err(BleError::CryptoError(_))
            ));

            // Forged frame with high counter 9999 MUST fail AAD/tag and NOT poison replay window.
            let mut forged_ctr = watch_ct.clone();
            forged_ctr[0..4].copy_from_slice(&9_999u32.to_le_bytes());
            assert!(matches!(
                phone.decrypt_frame(&forged_ctr),
                Err(BleError::CryptoError(_))
            ));
        }
        assert_eq!(phone.decrypt_frame(&watch_ct).unwrap(), b"WATCH-EVENT-0x05");
    }
}

#[test]
fn auto_yield_ble_triggers_after_30s_idle_and_cancels_when_trip_active() {
    let mut session = BleV2Session::new(CipherMode::Aes128Ccm);
    assert!(!session.should_yield_idle(0));
    session.mark_trip_active();
    assert!(!session.should_yield_idle(100_000));

    session.mark_trip_idle(10_000);
    assert!(!session.should_yield_idle(39_999));
    assert!(!session.should_yield_idle(9_000)); // non-monotonic clock safe
    assert!(session.should_yield_idle(10_000 + AUTO_YIELD_IDLE_MS));

    // Starting a new trip cancels idle yield immediately.
    session.mark_trip_active();
    assert!(!session.should_yield_idle(100_000));
}

#[test]
fn spp_v2_segmentation_and_mass_offline_install_uninstall_round_trip() {
    let payload: Vec<u8> = (0..1_000u32).map(|i| ((i * 29) & 0xFF) as u8).collect();
    let segs = encode_spp_v2_segments(SppChannel::Mass, 42, &payload, DEFAULT_BLE_CHUNK_BYTES).unwrap();
    assert!(segs.len() >= 5);
    assert!(segs.iter().all(|s| s.len() <= DEFAULT_BLE_CHUNK_BYTES));

    let mut reasm = SppV2Reassembler::new();
    let mut assembled = None;
    for seg in &segs {
        assembled = reasm.push_segment(seg).unwrap();
    }
    let (ch, seq, out) = assembled.expect("complete SPP v2 reassembly");
    assert_eq!((ch, seq), (SppChannel::Mass, 42));
    assert_eq!(out, payload);

    // MASS offline .rpk install + uninstall frames.
    assert_eq!(PREPARE_RETRY_BACKOFF_MS, [1_000, 2_000, 4_000]);
    let list_cmd = MassInstallSession::build_get_installed_list();
    assert_eq!(list_cmd[0], MassOpcode::GetInstalledList as u8);

    let rpk = vec![0x50u8, 0x4B, 0x03, 0x04, 0x14, 0x00]; // minimal zip/rpk bytes
    let digest: [u8; 32] = Sha256::digest(&rpk).into();
    let prep = MassInstallSession::build_prepare_install("vn.navi.watch", &rpk, &digest).unwrap();
    assert_eq!(prep[0], MassOpcode::PrepareInstall as u8);
    // Mismatched SHA-256 rejected!
    let mut bad_digest = digest;
    bad_digest[0] ^= 0xFF;
    assert!(MassInstallSession::build_prepare_install("vn.navi.watch", &rpk, &bad_digest).is_err());

    let chunks = MassInstallSession::build_transfer_chunks(&rpk, 200).unwrap();
    assert_eq!(chunks.len(), 1);
    assert_eq!(chunks[0][0], MassOpcode::TransferChunk as u8);

    let commit = MassInstallSession::build_commit_install(&digest).unwrap();
    assert_eq!(commit[0], MassOpcode::CommitInstall as u8);

    let uninst = MassInstallSession::build_uninstall_app("vn.navi.watch").unwrap();
    assert_eq!(uninst[0], MassOpcode::UninstallApp as u8);
    assert!(MassInstallSession::build_uninstall_app("").is_err());
}

#[test]
fn ble_v2_r3_negative_state_guards_spp_v2_and_mass_validation() {
    // Unauthenticated session rejects Step-3 / encrypt / decrypt.
    let mut session = BleV2Session::default();
    assert_eq!(
        session.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "Phone").unwrap_err(),
        BleError::SessionNotAuthenticated
    );
    assert_eq!(
        session.encrypt_frame(b"hi").unwrap_err(),
        BleError::SessionNotAuthenticated
    );
    assert_eq!(
        session.decrypt_frame(&[0; 12]).unwrap_err(),
        BleError::SessionNotAuthenticated
    );

    // Zero nonce & mismatched Step-2 phone_nonce rejected.
    assert!(session.start_auth(&[0u8; 16]).is_err());
    let p_nonce = [0x12u8; 16];
    let w_nonce = [0x34u8; 16];
    let key = [0x56u8; 16];
    let derived = derive_session_keys(&key, &p_nonce, &w_nonce).unwrap();
    let hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);
    session.start_auth(&p_nonce).unwrap();
    assert!(session
        .verify_step2_candidates(&[0x99u8; 16], &w_nonce, &hmac, &[key.to_vec()])
        .is_err());
    assert!(session
        .verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[])
        .is_err());

    // Complete auth then disconnect -> encryption revoked immediately.
    session
        .verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[key.to_vec()])
        .unwrap();
    session.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "Phone").unwrap();
    assert!(session.encrypt_frame(b"").is_err()); // empty plaintext rejected
    session.disconnect();
    assert_eq!(session.state(), BleV2State::Disconnected);
    assert_eq!(
        session.encrypt_frame(b"after-disconnect").unwrap_err(),
        BleError::SessionNotAuthenticated
    );

    // Repeated mark_trip_idle does not reset original 30s yield timestamp.
    session.mark_trip_idle(1_000);
    session.mark_trip_idle(25_000);
    assert!(session.should_yield_idle(31_000));

    // SPP v2 negative guards: bad MTU, empty payload, bad magic, unknown channel, out-of-order.
    assert!(encode_spp_v2_segments(SppChannel::Auth, 1, b"abc", 8).is_err());
    assert!(encode_spp_v2_segments(SppChannel::Auth, 1, b"", 244).is_err());
    let mut reasm = SppV2Reassembler::new();
    assert!(reasm.push_segment(&[0x00, 0x00, 0x01, 0, 0, 0, 1, 1, 0xAA]).is_err());
    assert!(reasm.push_segment(&[0x5A, 0xA5, 0x09, 0, 0, 0, 1, 1, 0xAA]).is_err());
    let segs = encode_spp_v2_segments(SppChannel::AppMsg, 7, &[0xAB; 500], 244).unwrap();
    assert!(reasm.push_segment(&segs[1]).is_err()); // frag 1 before frag 0

    // MASS negative guards: invalid package_id, empty/oversized RPK, bad chunk_size.
    let rpk = vec![0x50u8; 600];
    let digest: [u8; 32] = Sha256::digest(&rpk).into();
    assert!(MassInstallSession::build_prepare_install("nodot", &rpk, &digest).is_err());
    assert!(MassInstallSession::build_prepare_install("vn..navi", &rpk, &digest).is_err());
    assert!(MassInstallSession::build_prepare_install("vn.navi/bad", &rpk, &digest).is_err());
    assert!(MassInstallSession::build_prepare_install("vn.navi.watch", &[], &digest).is_err());
    assert!(MassInstallSession::build_transfer_chunks(&rpk, 0).is_err());
    assert!(MassInstallSession::build_transfer_chunks(&rpk, 4_097).is_err());
    let chunks = MassInstallSession::build_transfer_chunks(&rpk, 250).unwrap();
    assert_eq!(chunks.len(), 3);
    assert_eq!(u32::from_le_bytes([chunks[0][1], chunks[0][2], chunks[0][3], chunks[0][4]]), 0);
    assert_eq!(u32::from_le_bytes([chunks[1][1], chunks[1][2], chunks[1][3], chunks[1][4]]), 250);
    assert_eq!(u32::from_le_bytes([chunks[2][1], chunks[2][2], chunks[2][3], chunks[2][4]]), 500);
    // Verify TransferChunk CRC-32 IEEE field matches payload slice.
    let expected_crc = {
        let mut c = 0xFFFF_FFFFu32;
        for &b in &rpk[..250] {
            c ^= b as u32;
            for _ in 0..8 {
                c = (c >> 1) ^ (0xEDB8_8320u32 & (c & 1).wrapping_neg());
            }
        }
        !c
    };
    let stored_crc = u32::from_le_bytes([chunks[0][7], chunks[0][8], chunks[0][9], chunks[0][10]]);
    assert_eq!(stored_crc, expected_crc);
    assert_eq!(MAX_RPK_BYTES, 2 * 1024 * 1024);
}
