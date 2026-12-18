//! TDD tests for `M06 map-packer`: Douglas-Peucker Int8 `0x03`, Partial Viewport PNG `0x04 <= 2.5KB`,
//! Long-Straight Freeze `> 800m` hysteresis, and strict DeviceProfile render-tier/viewport guards.

use std::fs;
use std::path::{Path, PathBuf};

use map_packer::{
    douglas_peucker, encode_indexed_png, pack_micro_bitmap, pack_vector_frame,
    pack_vector_frame_simple, should_freeze_map, simplify_to_max_points, validate_png_header,
    IndexedColorDepth, LongStraightFreezePolicy, MapPackError, DEFAULT_MAX_PNG_BYTES,
};
use uwp_codec_scheduler::{decode_packet, DeviceProfile, UwpPacket};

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

#[test]
fn douglas_peucker_and_vector_frame_0x03_respect_huawei_fit5_limits() {
    let fit5 = load_anchor("huawei/fit5.json");
    let band9 = load_anchor("xiaomi/band9.json");

    // Dense 200-point curved urban route simplified cleanly to <= 45 points (Fit 5 budget).
    let dense: Vec<(f64, f64)> = (0..200)
        .map(|i| {
            let t = (i as f64) / 199.0;
            (10.7700 + t * 0.0025 + (t * 9.0).sin() * 0.00025, 106.7000 + t * 0.0022)
        })
        .collect();
    let simplified_dp = douglas_peucker(&dense, 5.0);
    assert!(simplified_dp.len() >= 2 && simplified_dp.len() < dense.len());
    let capped = simplify_to_max_points(&dense, 45);
    assert!(capped.len() <= 45 && capped.len() >= 2);

    let poly = encode_poly6(&dense);
    let side_segs = vec![((10.7705, 106.7002), (10.7705, 106.7008))];
    let pois = vec![(10.7712, 106.7010, 2u8)];
    let wire = pack_vector_frame(&fit5, 7, 150, Some(dense[0]), Some(45), &poly, &side_segs, &pois).unwrap();
    assert!(wire.len() <= 600);
    assert!(fit5.check_transport_fit(wire.len()).is_ok());

    let decoded = decode_packet(&wire).unwrap();
    let UwpPacket::VectorPolylineFrame(v) = decoded else {
        panic!("expected 0x03 VectorPolylineFrame");
    };
    assert_eq!(v.flags, 0x01); // heading_up_hint set
    assert!(v.route_pts.len() <= 45);
    assert!(v.route_pts.iter().all(|p| p.x != i8::MIN && p.y != i8::MIN));
    assert_eq!(v.pois.len(), 1);

    // Convenience helper matches UDL pack_vector_frame(scale_cm, polyline6).
    let simple_wire = pack_vector_frame_simple(&fit5, 8, 150, &poly).unwrap();
    assert!(decode_packet(&simple_wire).is_ok());

    // Band 9 (MICRO_BITMAP_PARTIAL) rejects 0x03 VectorPolylineFrame.
    assert!(pack_vector_frame_simple(&band9, 9, 150, &poly).is_err());
    // scale_cm = 0 or empty polyline6 rejected.
    assert!(pack_vector_frame_simple(&fit5, 9, 0, &poly).is_err());
    assert!(pack_vector_frame_simple(&fit5, 9, 150, "").is_err());
}

#[test]
fn indexed_png_and_micro_bitmap_0x04_stay_under_2500b_and_enforce_viewport() {
    let band9 = load_anchor("xiaomi/band9.json");
    let band9pro = load_anchor("xiaomi/band9pro.json");
    let fit5 = load_anchor("huawei/fit5.json");

    // Render synthetic 176x200 Band 9 partial map with 4 colors (OLED black + road + route cyan + marker).
    let (w, h) = (176u8, 200u8);
    let palette4 = [[0, 0, 0], [30, 41, 59], [0, 229, 255], [255, 23, 68]];
    let mut pixels = vec![0u8; (w as usize) * (h as usize)];
    for y in 20..180usize {
        for x in 82..94usize {
            pixels[y * (w as usize) + x] = 2;
        }
    }
    for y in 95..105usize {
        for x in 40..136usize {
            pixels[y * (w as usize) + x] = 1;
        }
    }

    let png4 = encode_indexed_png(w, h, &palette4, &pixels, IndexedColorDepth::Colors4).unwrap();
    assert!(png4.len() <= DEFAULT_MAX_PNG_BYTES, "4-color partial PNG {}B > 2500B", png4.len());
    let (pw, ph, bd, ct) = validate_png_header(&png4).unwrap();
    assert_eq!((pw, ph, bd, ct), (176, 200, 2, 3));

    let chunks = pack_micro_bitmap(&band9, 20, 1024, 3, w, h, &png4, None).unwrap();
    assert!(!chunks.is_empty());
    let mut reassembled = Vec::new();
    for (idx, raw) in chunks.iter().enumerate() {
        let UwpPacket::MicroBitmapChunk(c) = decode_packet(raw).unwrap() else {
            panic!("expected 0x04 MicroBitmapChunk");
        };
        assert_eq!(c.chunk_idx as usize, idx);
        assert_eq!(c.chunk_total as usize, chunks.len());
        assert_eq!(c.fmt, 1); // PNG_INDEXED_4C
        reassembled.extend_from_slice(&c.chunk_data);
    }
    assert_eq!(reassembled, png4);

    // 16-color indexed PNG on Band 9 Pro 200x200 partial viewport also stays <= 2500B.
    let palette16: Vec<[u8; 3]> = (0..16u8).map(|i| [i * 16, i * 12, 255 - i * 10]).collect();
    let pixels_pro = vec![0u8; 200 * 200];
    let png16 = encode_indexed_png(200, 200, &palette16, &pixels_pro, IndexedColorDepth::Colors16).unwrap();
    assert!(png16.len() <= DEFAULT_MAX_PNG_BYTES);
    let chunks_pro = pack_micro_bitmap(&band9pro, 1, 99, 2, 200, 200, &png16, None).unwrap();
    assert!(!chunks_pro.is_empty());

    // Guard 1: Huawei Lite strictly forbids 0x04 MicroBitmapChunk.
    assert!(pack_micro_bitmap(&fit5, 1, 1, 1, w, h, &png4, None).is_err());
    // Guard 2: Oversized PNG > 2500B rejected.
    let mut huge_png = png4.clone();
    huge_png.resize(2_600, 0);
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, w, h, &huge_png, None),
        Err(MapPackError::PayloadTooLarge { .. })
    ));
    // Guard 3: Oversized viewport (240x240 > Band 9 partial viewport 176x200) rejected.
    let big_px = vec![0u8; 240 * 240];
    let big_png = encode_indexed_png(240, 240, &palette4, &big_px, IndexedColorDepth::Colors4).unwrap();
    assert!(pack_micro_bitmap(&band9, 1, 1, 1, 240, 240, &big_png, None).is_err());
    // Guard 4: Non-PNG garbage rejected.
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, w, h, b"NOT_A_PNG", None),
        Err(MapPackError::InvalidPng(_))
    ));
}

#[test]
fn long_straight_freeze_enforces_800m_freeze_and_500m_hysteresis() {
    let band9 = load_anchor("xiaomi/band9.json");
    assert!(should_freeze_map(&band9, 801));
    assert!(!should_freeze_map(&band9, 800));

    let mut policy = LongStraightFreezePolicy::from_profile(&band9);
    assert!(!policy.is_frozen());
    assert!(policy.update(1_200)); // > 800m -> enter freeze (0 B/s map TX)
    assert!(policy.update(650));   // between 500..=800m -> stay frozen (hysteresis)
    assert!(policy.update(500));   // exact 500m -> stay frozen
    assert!(!policy.update(499));  // < 500m -> unfreeze and resume map TX
    assert!(!policy.update(750));  // <= 800m -> stay active
    policy.update(1_000);
    assert!(policy.is_frozen());
    policy.reset();
    assert!(!policy.is_frozen());
}

#[test]
fn vector_r3_negative_inputs_heading_rotation_and_int8_clamping() {
    let fit5 = load_anchor("huawei/fit5.json");
    let valid_poly = encode_poly6(&[(10.7700, 106.7000), (10.7700, 106.7010)]);

    // Heading-up = 90 deg (facing East): point 100m due East rotates to (x ~= 0, y > 0).
    let wire = pack_vector_frame(
        &fit5,
        1,
        100, // 1m per unit
        Some((10.7700, 106.7000)),
        Some(90),
        &valid_poly,
        &[],
        &[],
    )
    .unwrap();
    let UwpPacket::VectorPolylineFrame(v) = decode_packet(&wire).unwrap() else {
        panic!("expected 0x03");
    };
    assert_eq!(v.route_pts.len(), 2);
    assert_eq!((v.route_pts[0].x, v.route_pts[0].y), (0, 0));
    assert!(v.route_pts[1].x.abs() <= 1 && v.route_pts[1].y > 90);

    // Extreme far SW point clips cleanly to viewport boundary (preserving bearing, never -128).
    let far_poly = encode_poly6(&[(10.7700, 106.7000), (10.0000, 106.0000)]);
    let far_wire = pack_vector_frame_simple(&fit5, 2, 100, &far_poly).unwrap();
    let UwpPacket::VectorPolylineFrame(vf) = decode_packet(&far_wire).unwrap() else {
        panic!("expected 0x03");
    };
    assert_eq!(vf.route_pts[1].y, -127);
    assert!((vf.route_pts[1].x - (-113)).abs() <= 1);
    assert!(vf.route_pts.iter().all(|p| p.x != i8::MIN && p.y != i8::MIN));

    // Malformed polyline6 (UTF-8 / bad byte / truncated / out-of-range WGS-84).
    assert!(pack_vector_frame_simple(&fit5, 3, 100, "Quận 1").is_err());
    assert!(pack_vector_frame_simple(&fit5, 3, 100, "~~~~").is_err());
    assert!(pack_vector_frame_simple(&fit5, 3, 100, "?").is_err()); // odd delta
    let bad_lat = encode_poly6(&[(95.0, 106.7)]);
    assert!(pack_vector_frame_simple(&fit5, 3, 100, &bad_lat).is_err());

    // Invalid heading >= 360, invalid POI cam_type > 4, NaN origin.
    assert!(pack_vector_frame(&fit5, 4, 100, None, Some(360), &valid_poly, &[], &[]).is_err());
    assert!(pack_vector_frame(&fit5, 4, 100, None, None, &valid_poly, &[], &[(10.77, 106.7, 5)]).is_err());
    assert!(pack_vector_frame(&fit5, 4, 100, Some((f64::NAN, 106.7)), None, &valid_poly, &[], &[]).is_err());
}

#[test]
fn bitmap_r3_negative_png_crc_dimensions_palette_and_rle_override() {
    let band9 = load_anchor("xiaomi/band9.json");
    let pal4 = [[0, 0, 0], [255, 255, 255], [0, 229, 255], [255, 23, 68]];
    let px = vec![0u8; 16 * 16];

    // Encoder rejects bad dimensions, empty/oversized palette, out-of-range pixel index.
    assert!(encode_indexed_png(0, 16, &pal4, &[], IndexedColorDepth::Colors4).is_err());
    assert!(encode_indexed_png(16, 16, &[], &px, IndexedColorDepth::Colors4).is_err());
    let pal5 = [[0, 0, 0]; 5];
    assert!(encode_indexed_png(16, 16, &pal5, &px, IndexedColorDepth::Colors4).is_err());
    let mut bad_px = px.clone();
    bad_px[0] = 4;
    assert!(encode_indexed_png(16, 16, &pal4, &bad_px, IndexedColorDepth::Colors4).is_err());

    let valid_png = encode_indexed_png(16, 16, &pal4, &px, IndexedColorDepth::Colors4).unwrap();

    // Corrupted CRC-32 in IHDR rejected.
    let mut bad_crc = valid_png.clone();
    bad_crc[30] ^= 0x80;
    assert!(matches!(validate_png_header(&bad_crc), Err(MapPackError::InvalidPng(_))));

    // Trailing garbage after IEND rejected.
    let mut trailing = valid_png.clone();
    trailing.push(0x00);
    assert!(matches!(validate_png_header(&trailing), Err(MapPackError::InvalidPng(_))));

    // Dimension mismatch against requested width/height rejected.
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, 32, 32, &valid_png, None),
        Err(MapPackError::InvalidPng(_))
    ));

    // Invalid fmt_override rejected; 4-bit 16-color PNG with fmt=1 (4-color) rejected.
    assert!(pack_micro_bitmap(&band9, 1, 1, 1, 16, 16, &valid_png, Some(0)).is_err());
    assert!(pack_micro_bitmap(&band9, 1, 1, 1, 16, 16, &valid_png, Some(4)).is_err());
    let png16 = encode_indexed_png(16, 16, &pal4, &px, IndexedColorDepth::Colors16).unwrap();
    assert!(matches!(
        pack_micro_bitmap(&band9, 1, 1, 1, 16, 16, &png16, Some(1)),
        Err(MapPackError::InvalidPng(_))
    ));

    // RLE_4C (fmt=3) passes with non-empty payload within max_png_bytes.
    let rle_chunks = pack_micro_bitmap(&band9, 10, 77, 1, 16, 16, &[0x01, 0x02, 0x03], Some(3)).unwrap();
    assert_eq!(rle_chunks.len(), 1);
    let UwpPacket::MicroBitmapChunk(c) = decode_packet(&rle_chunks[0]).unwrap() else {
        panic!("expected 0x04");
    };
    assert_eq!(c.fmt, 3);
    assert_eq!(c.chunk_data, vec![0x01, 0x02, 0x03]);
}
