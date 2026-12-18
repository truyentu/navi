"""UWP-NAV v1 fixture, error catalog, and contract cap tests (M0-U3, Risk: R3)."""

from __future__ import annotations

import json
import re
import struct
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
CONTRACTS_DIR = REPO_ROOT / "contracts"
for p in (Path(__file__).resolve().parent, REPO_ROOT / "scripts"):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))

import gate_checks  # noqa: E402
import lock_rules  # noqa: E402
from uwp_codec_ref import UWP_MAGIC_V1, UwpDecodeError, crc8_ccitt, decode_uwp, encode_uwp  # noqa: E402

RAW_LEAK_PATTERNS = [
    re.compile(r"\b442\b"),
    re.compile(r"\bHTTP\b"),
    re.compile(r"\bJSON\b"),
    re.compile(r"NullPointer", re.IGNORECASE),
    re.compile(r"TimeoutException", re.IGNORECASE),
    re.compile(r"NSURLErrorDomain"),
    re.compile(r"RPK_PREPARE_TIMEOUT"),
    re.compile(r"MICRO_PAYMENTS_RESTRICTED_TITLE"),
    re.compile(r"WESErrorCode|SKError"),
    re.compile(r"\b[A-Z]{2,}(?:_[A-Z0-9]{2,}){1,}\b"),
]
VN_DIACRITIC_RE = re.compile(
    r"[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ"
    r"ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ]"
)


def _with_crc(body: bytes) -> bytes:
    return body + bytes([crc8_ccitt(body)])


def _pascal_to_upper_snake(name: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).upper()


def test_crc8_ccitt_canonical_vector() -> None:
    assert crc8_ccitt(b"123456789") == 0xF4


def test_uwp_schema_defines_all_6_packets_and_zone_flags_offset_28() -> None:
    schema_path = CONTRACTS_DIR / "uwp-nav-v1" / "schema.json"
    assert schema_path.is_file(), "Missing contracts/uwp-nav-v1/schema.json"
    data = json.loads(schema_path.read_text(encoding="utf-8"))
    assert data["protocol"] == "UWP-NAV" and data["version"] == 1
    assert data["endian"] == "little" and data["magic_ver"] == "0xA1"
    assert data["crc8"]["algorithm"] == "CRC-8/CCITT"
    assert data["crc8"]["poly"] == "0x07" and data["crc8"]["check_123456789"] == "0xF4"
    packets = data["packets"]
    assert set(packets.keys()) == {"0x01", "0x02", "0x03", "0x04", "0x05", "0x06"}
    assert packets["0x01"]["fixed_bytes"] == 24
    assert packets["0x02"]["max_bytes"] == 64
    assert packets["0x03"]["max_bytes"] == 600 and packets["0x03"]["flags_bits"] == ["heading_up_hint"]
    assert packets["0x04"]["max_chunk_bytes"] == 680
    assert packets["0x05"]["fixed_bytes"] == 14
    assert packets["0x06"]["max_bytes"] == 56
    zone_fields = [f for f in packets["0x02"]["fields"] if f["name"] == "zone_flags"]
    assert len(zone_fields) == 1 and zone_fields[0]["offset"] == 28
    ver_fields = [f for f in packets["0x01"]["fields"] if f["name"] == "watch_app_ver"]
    assert ver_fields[0]["encoding"] == "(major<<16)|(minor<<8)|patch"


def test_uwp_valid_fixtures_cover_all_6_types_and_round_trip() -> None:
    valid_dir = CONTRACTS_DIR / "uwp-nav-v1" / "fixtures" / "valid"
    bins = sorted(valid_dir.glob("*.bin"))
    assert len(bins) >= 6
    seen_types: set[int] = set()
    saw_02_max64 = False
    saw_06_max56 = False
    for path in bins:
        raw = path.read_bytes()
        decoded = decode_uwp(raw)
        assert encode_uwp(decoded) == raw, f"Round-trip mismatch for {path.name}"
        mt = decoded["msg_type"]
        seen_types.add(mt)
        if mt == 0x02:
            assert len(raw) <= 64 and raw[28] == decoded["zone_flags"]
            saw_02_max64 = saw_02_max64 or len(raw) == 64
        elif mt == 0x06:
            assert len(raw) <= 56
            saw_06_max56 = saw_06_max56 or len(raw) == 56
    assert seen_types == {0x01, 0x02, 0x03, 0x04, 0x05, 0x06}
    assert saw_02_max64 and saw_06_max56


def test_uwp_invalid_fixtures_all_rejected() -> None:
    invalid_dir = CONTRACTS_DIR / "uwp-nav-v1" / "fixtures" / "invalid"
    all_bins = sorted(invalid_dir.glob("*.bin"))
    assert len(all_bins) >= 9
    expected_tokens = {
        "bad_magic_0xa2.bin": "bad_magic",
        "bad_crc8_0x02.bin": "bad_crc8",
        "invalid_msg_type_0x07.bin": "invalid_msg_type",
        "overflow_0x02_65b.bin": "overflow",
        "overflow_0x06_57b.bin": "overflow",
        "overflow_0x04_694b.bin": "overflow",
        "overflow_0x03_601b.bin": "overflow",
        "truncated_0x01_23b.bin": "truncated",
        "invalid_utf8_0x02.bin": "invalid_utf8",
    }
    for fpath in all_bins:
        token = expected_tokens.get(fpath.name, "")
        with pytest.raises(UwpDecodeError, match=token):
            decode_uwp(fpath.read_bytes())
    assert set(expected_tokens).issubset({p.name for p in all_bins})


def test_uwp_codec_rejects_domain_range_and_mismatch_violations() -> None:
    bad_frames = [
        ("out_of_range_vendor_id", _with_crc(struct.pack("<BBBBBBHHBHHHBBI", UWP_MAGIC_V1, 0x01, 1, 0, 9, 0, 466, 466, 0, 256, 940, 1, 16, 40, 1))),
        ("out_of_range_heading_deg", _with_crc(struct.pack("<BBBBHHHBBHBBIHHHBBBB", UWP_MAGIC_V1, 0x02, 1, 1, 1, 1000, 100, 50, 0, 0, 1, 0, 100, 5, 10, 360, 0, 0, 0, 0))),
        ("out_of_range_cam_type", _with_crc(struct.pack("<BBBBHHHBBHBBIHHHBBBB", UWP_MAGIC_V1, 0x02, 1, 1, 1, 1000, 100, 50, 5, 0, 1, 0, 100, 5, 10, 90, 0, 0, 0, 0))),
        ("out_of_range_maneuver_id", _with_crc(struct.pack("<BBBBHHHBBHBBIHHHBBBB", UWP_MAGIC_V1, 0x02, 1, 1, 1, 1000, 100, 50, 0, 0, 16, 0, 100, 5, 10, 90, 0, 0, 0, 0))),
        ("len_mismatch_0x02", _with_crc(struct.pack("<BBBBHHHBBHBBIHHHBBBB", UWP_MAGIC_V1, 0x02, 1, 1, 1, 1000, 100, 50, 0, 0, 1, 0, 100, 5, 10, 90, 0, 0, 0, 5) + b"AB")),
        ("out_of_range_i8_route_pt", _with_crc(struct.pack("<BBBBHhhBBBbb", UWP_MAGIC_V1, 0x03, 1, 0, 150, 0, 0, 1, 0, 0, -128, 0))),
        ("out_of_range_route_pt_count", _with_crc(struct.pack("<BBBBHhhBBB", UWP_MAGIC_V1, 0x03, 1, 0, 150, 0, 0, 91, 0, 0) + b"\x01" * 182)),
        ("invalid_chunk_index_0x04", _with_crc(struct.pack("<BBBBHBBBBBB", UWP_MAGIC_V1, 0x04, 1, 0, 1, 1, 2, 2, 176, 200, 2) + b"\x00")),
        ("out_of_range_fmt", _with_crc(struct.pack("<BBBBHBBBBBB", UWP_MAGIC_V1, 0x04, 1, 0, 1, 1, 0, 1, 176, 200, 4) + b"\x00")),
        ("out_of_range_watch_bat_pct", _with_crc(struct.pack("<BBBBHBHHBB", UWP_MAGIC_V1, 0x05, 1, 0, 1, 7, 0, 0, 101, 60))),
        ("out_of_range_event_type", _with_crc(struct.pack("<BBBBHBHHBB", UWP_MAGIC_V1, 0x05, 1, 0, 1, 20, 0, 0, 80, 60))),
        ("out_of_range_app_id", _with_crc(struct.pack("<BBBBHBB", UWP_MAGIC_V1, 0x06, 1, 1, 1, 9, 1) + b"A")),
        ("invalid_utf8", _with_crc(struct.pack("<BBBBHBB", UWP_MAGIC_V1, 0x06, 1, 1, 1, 1, 2) + b"\xff\xfe")),
    ]
    for expected_err, raw in bad_frames:
        with pytest.raises(UwpDecodeError, match=expected_err):
            decode_uwp(raw)


def test_error_catalog_vietnamese_store_safe_and_udl_synced() -> None:
    cat_path = CONTRACTS_DIR / "errors" / "error_catalog.json"
    raw_text = cat_path.read_text(encoding="utf-8")
    assert not gate_checks.RAW_ERR_STR_RE.search(raw_text), "error_catalog.json matches StoreComplianceGate RAW_ERR_STR_RE"
    assert not gate_checks.PAY_RE.search(raw_text), "error_catalog.json matches StoreComplianceGate PAY_RE"

    errors = json.loads(raw_text)["errors"]
    by_code: dict[str, dict] = {}
    for entry in errors:
        code = entry["code"]
        assert code not in by_code, f"Duplicate error code: {code}"
        by_code[code] = entry
        for field in ("title_vi", "message_vi", "action_vi", "cta_vi"):
            val = entry.get(field, "")
            assert isinstance(val, str) and len(val.strip()) >= 3
            assert VN_DIACRITIC_RE.search(val), f"{code}.{field} missing Vietnamese diacritics: {val!r}"
            for pat in RAW_LEAK_PATTERNS:
                assert not pat.search(val), f"{code}.{field} leaks raw token ({pat.pattern}): {val!r}"

    udl_text = (CONTRACTS_DIR / "uniffi" / "navi_core.udl").read_text(encoding="utf-8")
    m = re.search(r"\[Error\]\s*enum\s+NaviError\s*\{([^}]+)\}", udl_text, re.DOTALL)
    assert m, "Missing [Error] enum NaviError in navi_core.udl"
    variants = re.findall(r'"([A-Za-z0-9]+)"', m.group(1))
    assert len(variants) >= 16
    for v in variants:
        expected_code = _pascal_to_upper_snake(v)
        assert expected_code in by_code, f"NaviError::{v} missing in error_catalog.json ({expected_code})"

    assert by_code["ROUTE_NO_PATH"]["fallback_offline"] is False
    for net_code in ("NET_SERVER_ERROR", "NET_RATE_LIMITED", "NET_TIMEOUT", "NET_TLS_OR_HTTP_ERROR"):
        assert by_code[net_code]["fallback_offline"] is True


def test_contracts_180_line_cap_lf_zero_runtime_deps_and_seal_verified() -> None:
    text_files = [
        p for p in sorted(CONTRACTS_DIR.rglob("*"))
        if p.is_file() and p.suffix.lower() not in {".bin", ".png"} and p.name != "CONTRACTS_SHA256.txt"
    ]
    assert len(text_files) >= 7
    forbidden_runtime = re.compile(r"@system\.|@ohos\.|@kit\.|CoreBluetooth|WearEngine|valhalla|ferrostar")
    for p in text_files:
        raw = p.read_bytes()
        assert b"\r\n" not in raw, f"{p.relative_to(REPO_ROOT)} contains CRLF"
        text = raw.decode("utf-8")
        assert len(text.splitlines()) <= 180, f"{p.relative_to(REPO_ROOT)} exceeds 180L cap"
        assert not forbidden_runtime.search(text), f"{p.relative_to(REPO_ROOT)} leaks runtime SDK token"
    assert lock_rules.verify_contracts(REPO_ROOT) == []
