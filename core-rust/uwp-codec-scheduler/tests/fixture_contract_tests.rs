//! Contract tests for UWP-NAV v1: 7/7 valid & 9/9 invalid `.bin` fixtures + domain bounds.

use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};

use uwp_codec_scheduler::{
    crc8_ccitt, decode_packet, decode_raw_frame, decode_semver_u32, encode_packet,
    encode_raw_frame, encode_semver_u32, truncate_utf8, NavTelemetryPacket, RawUwpFrame, UwpError,
    UwpPacket, MSG_CALL_ALERT, MSG_DEVICE_CAPABILITIES, MSG_MICRO_BITMAP, MSG_NAV_TELEMETRY,
    MSG_VECTOR_POLYLINE, MSG_WATCH_EVENT, UWP_MAGIC_V1,
};

fn fixtures_dir(sub: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../contracts/uwp-nav-v1/fixtures")
        .join(sub)
}

fn sorted_bin_files(dir: &Path) -> Vec<PathBuf> {
    let mut files: Vec<PathBuf> = fs::read_dir(dir)
        .expect("fixtures dir must exist")
        .filter_map(|e| e.ok().map(|entry| entry.path()))
        .filter(|p| p.extension().and_then(|s| s.to_str()) == Some("bin"))
        .collect();
    files.sort();
    files
}

fn with_crc(mut body: Vec<u8>) -> Vec<u8> {
    let crc = crc8_ccitt(&body);
    body.push(crc);
    body
}

#[test]
fn crc8_ccitt_matches_canonical_vector() {
    assert_eq!(crc8_ccitt(b"123456789"), 0xF4);
    assert_eq!(crc8_ccitt(b""), 0x00);
}

#[test]
fn semver_u32_and_utf8_truncation_preserve_boundaries() {
    let packed = encode_semver_u32(1, 2, 3);
    assert_eq!(packed, (1 << 16) | (2 << 8) | 3);
    assert_eq!(decode_semver_u32(packed), (1, 2, 3));
    assert_eq!(truncate_utf8("Hoàng Cầm", 4), "Hoà");
    assert!(truncate_utf8("189/11 Hoàng Cầm, Thủ Đức, TP.HCM", 33).len() <= 33);
}

#[test]
fn all_7_valid_bin_fixtures_decode_and_round_trip_identically() {
    let bins = sorted_bin_files(&fixtures_dir("valid"));
    assert_eq!(bins.len(), 7, "expected exactly 7 valid UWP-NAV v1 fixtures");

    let mut seen_types = BTreeSet::new();
    let mut saw_02_max64 = false;
    let mut saw_06_max56 = false;

    for path in &bins {
        let name = path.file_name().unwrap().to_string_lossy();
        let raw = fs::read(path).expect("read valid fixture");
        let pkt = decode_packet(&raw).unwrap_or_else(|e| panic!("failed {name}: {e}"));
        let reencoded = encode_packet(&pkt).unwrap_or_else(|e| panic!("encode {name}: {e}"));
        assert_eq!(reencoded, raw, "typed round-trip mismatch for {name}");

        let raw_env = decode_raw_frame(&raw).unwrap_or_else(|e| panic!("env decode {name}: {e}"));
        let env_wire =
            encode_raw_frame(&raw_env).unwrap_or_else(|e| panic!("env encode {name}: {e}"));
        assert_eq!(env_wire, raw, "raw envelope round-trip mismatch for {name}");

        seen_types.insert(pkt.msg_type());
        match &pkt {
            UwpPacket::NavTelemetry(nav) => {
                assert_eq!(raw[28], nav.zone_flags, "zone_flags must sit at offset 28");
                assert!(raw.len() <= 64);
                saw_02_max64 |= raw.len() == 64;
            }
            UwpPacket::CallAlert(_) => {
                assert!(raw.len() <= 56);
                saw_06_max56 |= raw.len() == 56;
            }
            _ => {}
        }
    }

    assert_eq!(
        seen_types,
        BTreeSet::from([
            MSG_DEVICE_CAPABILITIES,
            MSG_NAV_TELEMETRY,
            MSG_VECTOR_POLYLINE,
            MSG_MICRO_BITMAP,
            MSG_WATCH_EVENT,
            MSG_CALL_ALERT,
        ])
    );
    assert!(saw_02_max64, "must cover 64B max 0x02 fixture");
    assert!(saw_06_max56, "must cover 56B max 0x06 fixture");
}

#[test]
fn all_9_invalid_bin_fixtures_are_strictly_rejected_with_expected_errors() {
    let bins = sorted_bin_files(&fixtures_dir("invalid"));
    assert_eq!(bins.len(), 9, "expected exactly 9 invalid UWP-NAV v1 fixtures");

    for path in &bins {
        let name = path.file_name().unwrap().to_string_lossy().into_owned();
        let raw = fs::read(path).expect("read invalid fixture");
        let err = decode_packet(&raw)
            .expect_err(&format!("invalid fixture {name} must be rejected"));
        match name.as_str() {
            "bad_magic_0xa2.bin" => assert!(matches!(err, UwpError::BadMagic { .. }), "{err}"),
            "bad_crc8_0x02.bin" => assert!(matches!(err, UwpError::BadCrc8 { .. }), "{err}"),
            "invalid_msg_type_0x07.bin" => {
                assert!(matches!(err, UwpError::InvalidMsgType(0x07)), "{err}")
            }
            "invalid_utf8_0x02.bin" => {
                assert!(matches!(err, UwpError::InvalidUtf8 { .. }), "{err}")
            }
            "overflow_0x02_65b.bin"
            | "overflow_0x03_601b.bin"
            | "overflow_0x04_694b.bin"
            | "overflow_0x06_57b.bin" => {
                assert!(matches!(err, UwpError::Overflow { .. }), "{name}: {err}")
            }
            "truncated_0x01_23b.bin" => {
                assert!(matches!(err, UwpError::Truncated { .. }), "{name}: {err}")
            }
            other => panic!("unexpected invalid fixture {other}"),
        }
        assert!(decode_raw_frame(&raw).is_err());
    }
}

#[test]
fn rejects_domain_range_and_length_mismatch_negative_vectors() {
    // 0x01 bad vendor_id = 9
    let mut b01 = vec![UWP_MAGIC_V1, 0x01, 1, 0, 9, 0];
    b01.extend_from_slice(&466u16.to_le_bytes());
    b01.extend_from_slice(&466u16.to_le_bytes());
    b01.push(0);
    b01.extend_from_slice(&256u16.to_le_bytes());
    b01.extend_from_slice(&940u16.to_le_bytes());
    b01.extend_from_slice(&1u16.to_le_bytes());
    b01.extend_from_slice(&[16, 40]);
    b01.extend_from_slice(&1u32.to_le_bytes());
    assert!(matches!(
        decode_packet(&with_crc(b01)),
        Err(UwpError::OutOfRange {
            field: "vendor_id",
            ..
        })
    ));

    // 0x02 heading_deg = 360
    let bad_nav = UwpPacket::NavTelemetry(NavTelemetryPacket {
        seq: 1,
        flags: 1,
        trip_id: 1,
        ts_delta_ms: 1000,
        speed_kph_x10: 100,
        speed_limit_kph: 50,
        cam_type: 0,
        cam_dist_m: 0,
        maneuver_id: 1,
        roundabout_exit: 0,
        maneuver_dist_m: 100,
        eta_min: 5,
        total_rem_hm: 10,
        heading_deg: 360,
        haptic_code: 0,
        next_maneuver_id: 0,
        zone_flags: 0,
        street_utf8: String::new(),
    });
    assert!(matches!(
        encode_packet(&bad_nav),
        Err(UwpError::OutOfRange {
            field: "heading_deg",
            ..
        })
    ));

    // 0x03 coordinate = -128 forbidden (valid range is -127..=127)
    let mut b03 = vec![UWP_MAGIC_V1, 0x03, 1, 0];
    b03.extend_from_slice(&150u16.to_le_bytes());
    b03.extend_from_slice(&0i16.to_le_bytes());
    b03.extend_from_slice(&0i16.to_le_bytes());
    b03.extend_from_slice(&[1, 0, 0, (-128i8) as u8, 0]);
    assert!(matches!(
        decode_packet(&with_crc(b03)),
        Err(UwpError::OutOfRange {
            field: "route_pt",
            ..
        })
    ));

    // 0x04 chunk_idx == chunk_total rejected
    let mut b04 = vec![UWP_MAGIC_V1, 0x04, 1, 0];
    b04.extend_from_slice(&1u16.to_le_bytes());
    b04.extend_from_slice(&[1, 2, 2, 176, 200, 2, 0x00]);
    assert!(matches!(
        decode_packet(&with_crc(b04)),
        Err(UwpError::OutOfRange {
            field: "chunk_idx",
            ..
        })
    ));

    // 0x05 watch_bat_pct = 101 rejected
    let mut b05 = vec![UWP_MAGIC_V1, 0x05, 1, 0];
    b05.extend_from_slice(&1u16.to_le_bytes());
    b05.push(7);
    b05.extend_from_slice(&0u16.to_le_bytes());
    b05.extend_from_slice(&0u16.to_le_bytes());
    b05.extend_from_slice(&[101, 60]);
    assert!(matches!(
        decode_packet(&with_crc(b05)),
        Err(UwpError::OutOfRange {
            field: "watch_bat_pct",
            ..
        })
    ));

    // 0x06 invalid UTF-8 rejected + raw frame rejects malformed payload
    let mut b06 = vec![UWP_MAGIC_V1, 0x06, 1, 1];
    b06.extend_from_slice(&1u16.to_le_bytes());
    b06.extend_from_slice(&[1, 2, 0xFF, 0xFE]);
    assert!(matches!(
        decode_packet(&with_crc(b06)),
        Err(UwpError::InvalidUtf8 {
            field: "caller_utf8"
        })
    ));

    assert!(encode_raw_frame(&RawUwpFrame {
        msg_type: 0x05,
        seq: 1,
        flags: 0,
        payload: vec![0; 3],
    })
    .is_err());

    // Additional domain bounds parity with contracts/uwp-nav-v1/schema.json
    assert!(matches!(decode_packet(&[0xA1, 0x01, 1]), Err(UwpError::Truncated { .. })));

    // 0x02 cam_type = 5, maneuver_id = 16, length mismatch
    let mut b02_len = vec![UWP_MAGIC_V1, 0x02, 1, 1, 1, 0, 0xE8, 0x03, 100, 0, 50, 0, 0, 0, 1, 0, 100, 0, 0, 0, 5, 0, 10, 0, 90, 0, 0, 0, 0, 5, b'A', b'B'];
    assert!(matches!(decode_packet(&with_crc(b02_len.clone())), Err(UwpError::LengthMismatch { msg_type: 0x02, .. })));
    b02_len[29] = 2;
    b02_len[11] = 5;
    assert!(matches!(decode_packet(&with_crc(b02_len.clone())), Err(UwpError::OutOfRange { field: "cam_type", .. })));
    b02_len[11] = 0;
    b02_len[14] = 16;
    assert!(matches!(decode_packet(&with_crc(b02_len)), Err(UwpError::OutOfRange { field: "maneuver_id", .. })));

    // 0x03 route_pt_count = 91 rejected
    let mut b03_pts = vec![UWP_MAGIC_V1, 0x03, 1, 0, 150, 0, 0, 0, 0, 0, 91, 0, 0];
    b03_pts.extend(std::iter::repeat_n(1u8, 182));
    assert!(matches!(decode_packet(&with_crc(b03_pts)), Err(UwpError::OutOfRange { field: "route_pt_count", .. })));

    // 0x04 fmt = 4 rejected, 0x05 event_type = 20 rejected, 0x06 app_id = 9 rejected
    let b04_fmt = vec![UWP_MAGIC_V1, 0x04, 1, 0, 1, 0, 1, 0, 1, 176, 200, 4, 0x00];
    assert!(matches!(decode_packet(&with_crc(b04_fmt)), Err(UwpError::OutOfRange { field: "fmt", .. })));
    let b05_ev = vec![UWP_MAGIC_V1, 0x05, 1, 0, 1, 0, 20, 0, 0, 0, 0, 80, 60];
    assert!(matches!(decode_packet(&with_crc(b05_ev)), Err(UwpError::OutOfRange { field: "event_type", .. })));
    let b06_app = vec![UWP_MAGIC_V1, 0x06, 1, 1, 1, 0, 9, 1, b'A'];
    assert!(matches!(decode_packet(&with_crc(b06_app)), Err(UwpError::OutOfRange { field: "app_id", .. })));
}
