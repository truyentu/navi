//! R3 geometry clipping, strict PNG validation, CRC-32 KAT, and MTU boundary tests for `M06 map-packer`.

use std::fs;
use std::path::{Path, PathBuf};

use map_packer::{
    crc32_ieee, douglas_peucker, encode_indexed_png, pack_micro_bitmap, pack_vector_frame,
    pack_vector_frame_simple, simplify_to_max_points, validate_png_header, IndexedColorDepth,
    MapPackError,
};
use miniz_oxide::inflate::decompress_to_vec_zlib;
use uwp_codec_scheduler::{decode_packet, DeviceProfile, TransportEncoding, UwpPacket};

fn load_anchor(rel: &str) -> DeviceProfile {
    let p: PathBuf = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../profiles").join(rel);
    DeviceProfile::from_json(&fs::read_to_string(p).unwrap()).unwrap()
}

fn encode_poly6(pts: &[(f64, f64)]) -> String {
    let mut out = String::new();
    let (mut plat, mut plon) = (0i64, 0i64);
    for &(lat, lon) in pts {
        let clat = (lat * 1e6).round() as i64;
        let clon = (lon * 1e6).round() as i64;
        for d in [clat - plat, clon - plon] {
            let mut v = if d < 0 { !((d as u64) << 1) } else { (d as u64) << 1 };
            while v >= 0x20 {
                out.push((((0x20 | (v & 0x1F)) + 63) as u8) as char);
                v >>= 5;
            }
            out.push(((v + 63) as u8) as char);
        }
        plat = clat;
        plon = clon;
    }
    out
}

fn make_chunk(ctype: &[u8; 4], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(12 + data.len());
    out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    out.extend_from_slice(ctype);
    out.extend_from_slice(data);
    let crc = crc32_ieee(&out[4..]);
    out.extend_from_slice(&crc.to_be_bytes());
    out
}

#[test]
fn m4_vector_liang_barsky_clipping_preserves_bearing_and_drops_outside_segs_and_pois() {
    let fit5 = load_anchor("huawei/fit5.json");
    let origin: (f64, f64) = (10.7700, 106.7000);
    // ~1000m East, ~200m North (bearing ~78.7 deg ENE, NOT 45 deg!).
    const METERS_PER_DEG: f64 = 111_194.926_6;
    let dlat_200m = 200.0 / METERS_PER_DEG;
    let dlon_1000m = 1000.0 / (METERS_PER_DEG * origin.0.to_radians().cos());
    let poly = encode_poly6(&[origin, (origin.0 + dlat_200m, origin.1 + dlon_1000m)]);

    // Side segment completely outside [-127m, +127m]^2 (~300m..400m East) & POI 5km away.
    let dlon_300m = 300.0 / (METERS_PER_DEG * origin.0.to_radians().cos());
    let dlon_400m = 400.0 / (METERS_PER_DEG * origin.0.to_radians().cos());
    let outside_seg = (
        (origin.0, origin.1 + dlon_300m),
        (origin.0 + dlat_200m * 0.5, origin.1 + dlon_400m),
    );
    let far_poi = (origin.0 + 0.05, origin.1 + 0.05, 1u8); // ~7.7 km away
    let near_poi = (origin.0 + dlat_200m * 0.25, origin.1 + dlon_1000m * 0.05, 2u8); // ~50m East, ~50m North

    let wire = pack_vector_frame(
        &fit5,
        5,
        100, // 1m per unit -> viewport [-127m, +127m]^2
        Some(origin),
        None,
        &poly,
        &[outside_seg],
        &[far_poi, near_poi],
    )
    .unwrap();
    let UwpPacket::VectorPolylineFrame(v) = decode_packet(&wire).unwrap() else {
        panic!("expected 0x03");
    };
    assert_eq!(v.route_pts.len(), 2);
    assert_eq!((v.route_pts[0].x, v.route_pts[0].y), (0, 0));
    // Clipped at East border x=127 -> y must be ~25 (127 * 200 / 1000 = 25.4), NOT clamped to 127!
    assert_eq!(v.route_pts[1].x, 127);
    assert!((v.route_pts[1].y - 25).abs() <= 2, "got y={}", v.route_pts[1].y);
    // Out-of-viewport side segment MUST be dropped (zero phantom border line!).
    assert!(v.side_segs.is_empty(), "expected outside side_seg to be dropped");
    // Out-of-viewport POI MUST be dropped; only near POI retained!
    assert_eq!(v.pois.len(), 1);
    assert_eq!(v.pois[0].cam_type, 2);
}

#[test]
fn m5_png_validation_rejects_corrupt_zlib_nonconsecutive_idat_critical_chunk_and_interlace() {
    let band9 = load_anchor("xiaomi/band9.json");
    let band9pro = load_anchor("xiaomi/band9pro.json");
    let sig = [0x89u8, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A];

    // Canonical IEEE CRC-32 KAT.
    assert_eq!(crc32_ieee(b"123456789"), 0xCBF4_3926);

    // 1. Corrupt zlib inside valid-CRC IDAT rejected.
    let mut bad_zlib = Vec::from(sig);
    let ihdr_4c = [0, 0, 0, 4, 0, 0, 0, 4, 2, 3, 0, 0, 0];
    bad_zlib.extend_from_slice(&make_chunk(b"IHDR", &ihdr_4c));
    bad_zlib.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0, 255, 255, 255]));
    bad_zlib.extend_from_slice(&make_chunk(b"IDAT", &[0xDE, 0xAD, 0xBE, 0xEF]));
    bad_zlib.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(validate_png_header(&bad_zlib), Err(MapPackError::InvalidPng(_))));

    // 2. Non-consecutive IDAT chunks (IHDR -> IDAT -> tEXt -> IDAT -> IEND) rejected.
    let valid_4x4 = encode_indexed_png(4, 4, &[[0, 0, 0], [255, 0, 0]], &[0u8; 16], IndexedColorDepth::Colors4).unwrap();
    let mut non_consec = Vec::from(sig);
    non_consec.extend_from_slice(&make_chunk(b"IHDR", &ihdr_4c));
    non_consec.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0, 255, 0, 0]));
    let idat_payload = &valid_4x4[8 + 25 + 18 + 8..valid_4x4.len() - 12 - 4];
    let split = idat_payload.len() / 2;
    non_consec.extend_from_slice(&make_chunk(b"IDAT", &idat_payload[..split]));
    non_consec.extend_from_slice(&make_chunk(b"tEXt", b"k\0v"));
    non_consec.extend_from_slice(&make_chunk(b"IDAT", &idat_payload[split..]));
    non_consec.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(validate_png_header(&non_consec), Err(MapPackError::InvalidPng(_))));

    // 3. PLTE on grayscale (color_type=0) rejected.
    let mut gray_plte = Vec::from(sig);
    gray_plte.extend_from_slice(&make_chunk(b"IHDR", &[0, 0, 0, 4, 0, 0, 0, 4, 8, 0, 0, 0, 0]));
    gray_plte.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0]));
    gray_plte.extend_from_slice(&make_chunk(b"IDAT", idat_payload));
    gray_plte.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(validate_png_header(&gray_plte), Err(MapPackError::InvalidPng(_))));

    // 4. Unknown critical chunk (uppercase first letter 'A') rejected.
    let mut unk_crit = Vec::from(sig);
    unk_crit.extend_from_slice(&make_chunk(b"IHDR", &ihdr_4c));
    unk_crit.extend_from_slice(&make_chunk(b"ABCD", &[1, 2]));
    unk_crit.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0, 255, 0, 0]));
    unk_crit.extend_from_slice(&make_chunk(b"IDAT", idat_payload));
    unk_crit.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(validate_png_header(&unk_crit), Err(MapPackError::InvalidPng(_))));

    // 5. Adam7 interlaced PNG rejected by pack_micro_bitmap.
    let mut interlace = Vec::from(sig);
    interlace.extend_from_slice(&make_chunk(b"IHDR", &[0, 0, 0, 4, 0, 0, 0, 4, 2, 3, 0, 0, 1]));
    interlace.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0, 255, 0, 0]));
    interlace.extend_from_slice(&make_chunk(b"IDAT", idat_payload));
    interlace.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, 4, 4, &interlace, None),
        Err(MapPackError::InvalidPng(_))
    ));

    // 6. RGB (color_type=2) & 8-bit 256-color indexed PNG rejected by pack_micro_bitmap.
    let rgb_raw = vec![0u8; 4 * (1 + 4 * 3)];
    let rgb_z = miniz_oxide::deflate::compress_to_vec_zlib(&rgb_raw, 6);
    let mut rgb_png = Vec::from(sig);
    rgb_png.extend_from_slice(&make_chunk(b"IHDR", &[0, 0, 0, 4, 0, 0, 0, 4, 8, 2, 0, 0, 0]));
    rgb_png.extend_from_slice(&make_chunk(b"IDAT", &rgb_z));
    rgb_png.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, 4, 4, &rgb_png, None),
        Err(MapPackError::InvalidPng(_))
    ));
    let idx8_raw = vec![0u8; 4 * (1 + 4)];
    let idx8_z = miniz_oxide::deflate::compress_to_vec_zlib(&idx8_raw, 6);
    let mut idx8_png = Vec::from(sig);
    idx8_png.extend_from_slice(&make_chunk(b"IHDR", &[0, 0, 0, 4, 0, 0, 0, 4, 8, 3, 0, 0, 0]));
    idx8_png.extend_from_slice(&make_chunk(b"PLTE", &[0, 0, 0, 255, 255, 255]));
    idx8_png.extend_from_slice(&make_chunk(b"IDAT", &idx8_z));
    idx8_png.extend_from_slice(&make_chunk(b"IEND", &[]));
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, 4, 4, &idx8_png, None),
        Err(MapPackError::InvalidPng(_))
    ));

    // 7. Band 9 Pro rejects oversized 201x200 viewport (> 200x200 partial viewport).
    let px201 = vec![0u8; 201 * 200];
    let png201 = encode_indexed_png(201, 200, &[[0, 0, 0], [0, 229, 255]], &px201, IndexedColorDepth::Colors4).unwrap();
    assert!(pack_micro_bitmap(&band9pro, 1, 1, 1, 201, 200, &png201, None).is_err());
}

#[test]
fn odd_width_png_roundtrip_and_tight_mtu_base64_and_flat_int32_profiles() {
    // Round-trip inflate exact pixel verification on odd widths (1x1, 3x5, 175x199).
    let pal16: Vec<[u8; 3]> = (0..16u8).map(|i| [i * 15, 255 - i * 10, i * 8]).collect();
    for (w, h, depth) in [
        (1u8, 1u8, IndexedColorDepth::Colors4),
        (3u8, 5u8, IndexedColorDepth::Colors4),
        (3u8, 5u8, IndexedColorDepth::Colors16),
        (175u8, 199u8, IndexedColorDepth::Colors4),
    ] {
        let max_c = if depth == IndexedColorDepth::Colors4 { 4 } else { 16 };
        let px: Vec<u8> = (0..(w as usize * h as usize)).map(|i| ((i * 7 + 3) % max_c) as u8).collect();
        let png = encode_indexed_png(w, h, &pal16[..max_c], &px, depth).unwrap();
        let (pw, ph, bd, ct) = validate_png_header(&png).unwrap();
        assert_eq!((pw, ph, ct), (w as u32, h as u32, 3));

        // Extract IDAT & decode scanlines bit-for-bit to verify exact pixel fidelity.
        let mut pos = 8usize;
        let mut idat = Vec::new();
        while pos < png.len() {
            let len = u32::from_be_bytes([png[pos], png[pos + 1], png[pos + 2], png[pos + 3]]) as usize;
            if &png[pos + 4..pos + 8] == b"IDAT" {
                idat.extend_from_slice(&png[pos + 8..pos + 8 + len]);
            }
            pos += 12 + len;
        }
        let raw = decompress_to_vec_zlib(&idat).unwrap();
        let row_bytes = (w as usize * bd as usize).div_ceil(8);
        assert_eq!(raw.len(), h as usize * (1 + row_bytes));
        for y in 0..h as usize {
            let row = &raw[y * (1 + row_bytes)..(y + 1) * (1 + row_bytes)];
            assert_eq!(row[0], 0);
            for x in 0..w as usize {
                let actual = if bd == 2 {
                    (row[1 + x / 4] >> (6 - 2 * (x % 4))) & 0x03
                } else {
                    (row[1 + x / 2] >> (4 - 4 * (x % 2))) & 0x0F
                };
                assert_eq!(actual, px[y * w as usize + x]);
            }
        }
    }

    // Tight Base64Wrap (base64_max_chars = 256 -> raw <= 192B) & FlatInt32Array (max_msg_bytes = 510 -> raw <= 504B).
    let mut tight_b64 = load_anchor("huawei/fit5.json");
    tight_b64.transport.base64_max_chars = Some(256);
    let dense: Vec<(f64, f64)> = (0..120)
        .map(|i| {
            let t = i as f64 / 119.0;
            (10.7700 + t * 0.001 + (t * 11.0).sin() * 0.0001, 106.7000 + t * 0.001)
        })
        .collect();
    let poly = encode_poly6(&dense);
    let wire_b64 = pack_vector_frame_simple(&tight_b64, 1, 150, &poly).unwrap();
    assert!(wire_b64.len() <= 192);
    assert!(tight_b64.check_transport_fit(wire_b64.len()).is_ok());

    let mut tight_flat = load_anchor("huawei/fit5.json");
    tight_flat.transport.encoding = Some(TransportEncoding::FlatInt32Array);
    tight_flat.transport.max_msg_bytes = 510;
    let wire_flat = pack_vector_frame_simple(&tight_flat, 2, 150, &poly).unwrap();
    assert!(wire_flat.len() <= 504);
    assert!(tight_flat.check_transport_fit(wire_flat.len()).is_ok());

    // Douglas-Peucker NaN safety & simplify_to_max_points exactness on collinear/loop.
    let nan_pts = [(10.77, 106.70), (f64::NAN, 106.71), (10.78, 106.72)];
    let dp_nan = douglas_peucker(&nan_pts, 5.0);
    assert_eq!(dp_nan.len(), 2);
    let loop_pts = [(10.77, 106.70), (10.771, 106.701), (10.77, 106.70)];
    assert!(simplify_to_max_points(&loop_pts, 2).len() == 2);
}
