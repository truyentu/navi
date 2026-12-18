//! R3 security, KAT, state-machine, and anti-DoS regression tests for `M07 ble-v2-cleanroom`.

use ble_v2_cleanroom::{
    compute_step2_hmac, derive_session_keys, detect_masked_auth_key, encode_spp_v2_segments,
    validate_least_privilege_mask, verify_step2_candidates_stateless, BleCipherSession, BleError,
    BleV2Session, BleV2State, CipherMode, MassInstallSession, SppChannel, SppV2Reassembler,
    AUTO_YIELD_IDLE_MS, LEAST_PRIVILEGE_DEFAULT_MASK, MAX_RPK_BYTES,
};
use sha2::{Digest, Sha256};

#[test]
fn b1_aes128_ctr_is_authenticated_and_resists_forged_counter_dos() {
    let p_nonce = [0x21u8; 16];
    let w_nonce = [0x43u8; 16];
    let key = [0x65u8; 16];
    let derived = derive_session_keys(&key, &p_nonce, &w_nonce).unwrap();

    let mut phone = BleCipherSession::new(derived.clone(), CipherMode::Aes128Ctr);
    let mut watch = BleCipherSession::new(derived.swapped(), CipherMode::Aes128Ctr);

    let ct0 = watch.encrypt_frame(b"CTR-FRAME-0").unwrap();
    // Forged frame with max u32 counter MUST fail MAC check and MUST NOT exhaust/advance RX window.
    let mut forged_max = vec![0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08];
    assert!(matches!(phone.decrypt_frame(&forged_max), Err(BleError::CryptoError(_))));

    // Tampered payload byte on valid CTR frame MUST fail MAC check.
    let mut tampered = ct0.clone();
    tampered[5] ^= 0x80;
    assert!(matches!(phone.decrypt_frame(&tampered), Err(BleError::CryptoError(_))));

    // Tampered counter header byte on valid CTR frame MUST fail MAC check.
    let mut bad_hdr = ct0.clone();
    bad_hdr[0] ^= 0x01;
    assert!(matches!(phone.decrypt_frame(&bad_hdr), Err(BleError::CryptoError(_))));

    // Real counter-0 frame still decrypts cleanly (window was NOT poisoned by forged_max!).
    assert_eq!(phone.decrypt_frame(&ct0).unwrap(), b"CTR-FRAME-0");

    // Oversized CTR ciphertext (> 64KB plaintext + overhead) rejected cleanly.
    forged_max.resize(65_536 + 64, 0xAA);
    assert!(matches!(
        phone.decrypt_frame(&forged_max),
        Err(BleError::InvalidBleInput(_))
    ));
}

#[test]
fn m1_m2_state_machine_blocks_disconnected_step2_and_resets_idle_on_reconnect() {
    let p_nonce = [0x19u8; 16];
    let w_nonce = [0x2Au8; 16];
    let key = [0x7Bu8; 16];
    let derived = derive_session_keys(&key, &p_nonce, &w_nonce).unwrap();
    let hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);

    // M-1: Calling verify_step2_candidates in Disconnected state MUST fail (prevents nonce reuse).
    let mut s = BleV2Session::new(CipherMode::Aes128Ccm);
    assert_eq!(s.state(), BleV2State::Disconnected);
    assert!(s
        .verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[key.to_vec()])
        .is_err());

    // Normal full handshake -> trip active -> trip idle -> 30s yield -> disconnect.
    s.start_auth(&p_nonce).unwrap();
    s.verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[key.to_vec()])
        .unwrap();
    s.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone").unwrap();
    // Re-calling build_step3 when already Authenticated returns InvalidBleInput (not SessionNotAuthenticated).
    assert!(matches!(
        s.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone"),
        Err(BleError::InvalidBleInput(_))
    ));

    s.mark_trip_active();
    s.mark_trip_idle(10_000);
    assert!(s.should_yield_idle(10_000 + AUTO_YIELD_IDLE_MS));
    s.disconnect();

    // M-2: After disconnect & reconnect at t=600_000ms (e.g. Dashboard/MASS install), MUST NOT yield immediately!
    assert!(!s.should_yield_idle(600_000));
    let p_nonce2 = [0x88u8; 16];
    let w_nonce2 = [0x99u8; 16];
    let derived2 = derive_session_keys(&key, &p_nonce2, &w_nonce2).unwrap();
    let hmac2 = compute_step2_hmac(&derived2.dec_key, &p_nonce2, &w_nonce2);
    s.start_auth(&p_nonce2).unwrap();
    s.verify_step2_candidates(&p_nonce2, &w_nonce2, &hmac2, &[key.to_vec()])
        .unwrap();
    s.build_step3(LEAST_PRIVILEGE_DEFAULT_MASK, "NaviPhone").unwrap();
    assert!(!s.should_yield_idle(600_001));

    // New idle cycle still yields after 30s.
    s.mark_trip_idle(610_000);
    assert!(!s.should_yield_idle(639_999));
    assert!(s.should_yield_idle(640_000));
}

#[test]
fn m3_hmac_before_mask_check_has_zero_false_positives_and_catches_partial_masks() {
    let p_nonce = [0x31u8; 16];
    let w_nonce = [0x62u8; 16];
    // Genuine binary key that happens to contain ASCII "***" (0x2A, 0x2A, 0x2A).
    let key_with_stars: [u8; 16] = [
        0x10, 0x20, 0x2A, 0x2A, 0x2A, 0x55, 0x66, 0x77,
        0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x01,
    ];
    let derived = derive_session_keys(&key_with_stars, &p_nonce, &w_nonce).unwrap();
    let hmac = compute_step2_hmac(&derived.dec_key, &p_nonce, &w_nonce);

    let mut s = BleV2Session::new(CipherMode::Aes128Ccm);
    s.start_auth(&p_nonce).unwrap();
    let res = s
        .verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[key_with_stars.to_vec()])
        .unwrap();
    assert!(res.matched);
    assert_eq!(res.matched_candidate_idx, Some(0));

    // Partial-masked 16-byte keys & ASCII all-zeros detected as AuthKeyMasked when unmatched.
    assert!(detect_masked_auth_key(b"a1b2**c3d4**e5f6"));
    assert!(detect_masked_auth_key(b"1234*5678*90abcd"));
    assert!(detect_masked_auth_key(b"0000000000000000"));
    assert!(detect_masked_auth_key(b"a1b2c3d4xxxxxxxxa1b2c3d4xxxxxxxx"));

    for masked in [
        b"a1b2**c3d4**e5f6".as_slice(),
        b"0000000000000000".as_slice(),
    ] {
        let mut sm = BleV2Session::new(CipherMode::Aes128Ccm);
        sm.start_auth(&p_nonce).unwrap();
        assert_eq!(
            sm.verify_step2_candidates(&p_nonce, &w_nonce, &hmac, &[masked.to_vec()])
                .unwrap_err(),
            BleError::AuthKeyMasked
        );
    }
}

#[test]
fn m6_spp_v2_reassembler_isolates_channels_and_survives_duplicates_and_strays() {
    let mass_payload: Vec<u8> = (0..1_200u32).map(|i| ((i * 17) & 0xFF) as u8).collect();
    let app_payload = b"UWP-NAV-URGENT-0x06-CALL-ALERT";
    let mass_segs = encode_spp_v2_segments(SppChannel::Mass, 10, &mass_payload, 244).unwrap();
    let app_segs = encode_spp_v2_segments(SppChannel::AppMsg, 99, app_payload, 244).unwrap();
    assert!(mass_segs.len() >= 6);
    assert_eq!(app_segs.len(), 1);

    let mut reasm = SppV2Reassembler::new();
    // Feed first 2 MASS segments.
    assert!(reasm.push_segment(&mass_segs[0]).unwrap().is_none());
    assert!(reasm.push_segment(&mass_segs[1]).unwrap().is_none());

    // Interleave an urgent AppMsg frame on another channel -> completes without hurting MASS!
    let (ch, seq, out_app) = reasm.push_segment(&app_segs[0]).unwrap().unwrap();
    assert_eq!((ch, seq, out_app.as_slice()), (SppChannel::AppMsg, 99, app_payload.as_slice()));

    // Duplicate retry of MASS segment 1 -> ignored cleanly without resetting MASS!
    assert!(reasm.push_segment(&mass_segs[1]).unwrap().is_none());

    // Stray segment from another MASS seq (seq=77, frag=1) -> error without resetting seq=10!
    let stray = encode_spp_v2_segments(SppChannel::Mass, 77, &[0xCC; 500], 244).unwrap();
    assert!(reasm.push_segment(&stray[1]).is_err());

    // Finish remaining MASS segments -> full exact payload recovered!
    let mut done = None;
    for seg in &mass_segs[2..] {
        done = reasm.push_segment(seg).unwrap();
    }
    let (m_ch, m_seq, m_out) = done.expect("MASS reassembly must complete intact");
    assert_eq!((m_ch, m_seq, m_out), (SppChannel::Mass, 10, mass_payload));
    // Max 255-segment SPP v2 boundary round-trip (255 * 236 = 60,180 bytes).
    let max_payload: Vec<u8> = (0..60_180usize).map(|i| (i & 0xFF) as u8).collect();
    let max_segs = encode_spp_v2_segments(SppChannel::Mass, 500, &max_payload, 244).unwrap();
    assert_eq!(max_segs.len(), 255);
    let mut big_done = None;
    for seg in &max_segs {
        big_done = reasm.push_segment(seg).unwrap();
    }
    assert_eq!(big_done.unwrap().2, max_payload);
    // 256 segments (> u8::MAX) rejected.
    assert!(encode_spp_v2_segments(SppChannel::Mass, 501, &vec![0u8; 60_181], 244).is_err());
}

#[test]
fn kat_hkdf_hmac_redacted_debug_and_mass_bounds() {
    // Independent RFC 5869 HKDF-SHA256 & RFC 2104 HMAC-SHA256 Known-Answer Test (fixed hex).
    let auth_key = [
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
    ];
    let p_nonce = [0xA0u8; 16];
    let w_nonce = [0xB1u8; 16];
    let k1 = derive_session_keys(&auth_key, &p_nonce, &w_nonce).unwrap();
    assert_eq!(
        k1.dec_key,
        [0xd2, 0x9e, 0xe4, 0x01, 0xa0, 0xfc, 0x1f, 0xeb, 0x55, 0xfa, 0x78, 0xbb, 0xec, 0x7e, 0xd2, 0x12]
    );
    assert_eq!(
        k1.enc_key,
        [0x98, 0x29, 0xee, 0xda, 0xee, 0xda, 0x24, 0x92, 0x83, 0x16, 0x7d, 0x05, 0xd5, 0x26, 0x38, 0xf5]
    );
    assert_eq!(k1.dec_iv, [0x5d, 0xa6, 0x56, 0x93]);
    assert_eq!(k1.enc_iv, [0xca, 0x7a, 0xd1, 0xe3]);

    let step2 = compute_step2_hmac(&k1.dec_key, &p_nonce, &w_nonce);
    assert_eq!(
        step2,
        [
            0xb4, 0x9f, 0xcc, 0xdc, 0x89, 0x3e, 0x5f, 0x7d, 0xdc, 0x08, 0x50, 0x4a, 0x76, 0x6e,
            0x62, 0x3c, 0x09, 0xee, 0x0b, 0xd7, 0x60, 0xbf, 0x65, 0x09, 0xa3, 0xf8, 0xa2, 0xba,
            0xd7, 0xb2, 0x48, 0xd4
        ]
    );
    // Stateless Step-2 verifier matches KAT without mutating session state.
    let v = verify_step2_candidates_stateless(&p_nonce, &w_nonce, &step2, &[auth_key.to_vec()]).unwrap();
    assert!(v.matched);
    assert_eq!(v.matched_candidate_idx, Some(0));
    assert!(format!("{v:?}").contains("REDACTED"));

    // Debug output MUST redact secret keys & IVs.
    let dbg_keys = format!("{k1:?}");
    assert!(dbg_keys.contains("REDACTED"));
    let first_byte_marker = format!("{:?}", k1.enc_key);
    assert!(!dbg_keys.contains(&first_byte_marker));

    let cipher = BleCipherSession::new(k1.clone(), CipherMode::Aes128Ccm);
    assert!(format!("{cipher:?}").contains("REDACTED"));

    // Bit 4..7 outside defined 4 navigation capability bits rejected.
    assert!(validate_least_privilege_mask(1 << 4).is_err());

    // MASS edge bounds: package_id 65B, "-.-", MAX_RPK_BYTES+1, zero commit digest.
    let rpk = vec![0x50u8; 16];
    let digest: [u8; 32] = Sha256::digest(&rpk).into();
    let pkg65 = format!("vn.navi.{}", "a".repeat(57));
    assert_eq!(pkg65.len(), 65);
    assert!(MassInstallSession::build_prepare_install(&pkg65, &rpk, &digest).is_err());
    assert!(MassInstallSession::build_prepare_install("-.-", &rpk, &digest).is_err());
    let oversized = vec![0u8; MAX_RPK_BYTES + 1];
    assert!(MassInstallSession::build_transfer_chunks(&oversized, 1024).is_err());
    assert!(MassInstallSession::build_commit_install(&[0u8; 32]).is_err());
}
