"""Coverage for CrossVendorIsolationGate and StoreComplianceGate."""

from __future__ import annotations

import unicodedata
from pathlib import Path

import pytest
from conftest import make_clean_repo, run_gate


@pytest.mark.parametrize(
    ("rel_path", "content", "should_fail"),
    [
        ("adapters/xiaomi-ios-blev2/client.swift", "import HuaweiWearEngine\n", True),
        ("adapters/xiaomi-android-xms/Client.kt", "import com.huawei.wearengine.WearEngine\n", True),
        ("adapters/huawei-wearengine-android/build.gradle.kts", 'implementation("com.xiaomi.xms:wearable:1.0")\n', True),
        ("watches/huawei-shared-core/src/fsm.ts", "import device from '@system.device'\n", True),
        ("watches/huawei-shared-core/src/fsm_ok.ts", "export function step(x: number): number { return x + 1; }\n", False),
        ("watches/huawei-lite-js/shared/a.js", "// ref ../../huawei-next-arkts/entry\n", True),
        ("watches/amazfit-zeppos/shared/a.js", "// import xiaomi-vela\n", True),
    ],
    ids=[
        "ios_swift_huawei_import", "android_kt_huawei_import", "gradle_cross_vendor",
        "m15_sdk_import_fail", "m15_pure_ts_ok", "hw_lite_ref_arkts", "zepp_ref_xiaomi",
    ],
)
def test_cross_vendor_isolation_gate(tmp_path: Path, rel_path: str, content: str, should_fail: bool) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    target = repo / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    if should_fail:
        assert code != 0 and "CrossVendorIsolationGate" in report, report
    else:
        assert code == 0, report


@pytest.mark.parametrize(
    ("rel_path", "content", "should_fail"),
    [
        ("mobile-ios/PaywallView.swift", 'Button("Chuyển khoản ngân hàng") {}\n', True),
        ("mobile-ios/directAppGallery/Pay.swift", 'Button("VietQR") {}\n', True),
        ("mobile-android/app/src/main/java/appgallery/Pay.kt", 'val s = "Nhập mã quà tặng"\n', True),
        ("mobile-android/app/src/playStore/Pay.kt", unicodedata.normalize("NFD", 'val s = "Nhập mã kích hoạt"\n'), True),
        ("mobile-android/app/src/directAppGallery/VietQr.kt", 'val s = "Thanh toán VietQR chuyển khoản"\n', False),
        ("mobile-android/app/src/directAppGallery/Err.kt", 'val s = "RPK_PREPARE_TIMEOUT"\n', True),
        ("mobile-ios/ErrorBanner.swift", 'Text("NSURLErrorDomain -1011")\n', True),
        ("mobile-ios/ErrorMapper.swift", "let isNet = (err.domain == NSURLErrorDomain)\n", False),
        ("contracts/uwp-nav-v1/meta.json", '{"author_dir":"C:/Users/brand/OneDrive"}\n', True),
        ("core-rust/Cargo.lock", 'license = "AGPLv3"\n', True),
        ("core-rust/ble-v2-cleanroom/src/lib.rs", "// SPDX-License-Identifier: GPL-3.0-only\n", True),
        ("core-rust/ble-v2-cleanroom/src/ok.rs", "// SPDX-License-Identifier: LGPL-2.1-or-later\n", False),
    ],
    ids=[
        "ios_bank_transfer", "ios_fake_direct_dir", "android_main_fake_appgallery",
        "play_nfd_code", "direct_flavor_vietqr_ok", "direct_raw_err_still_fails",
        "ios_raw_err_string", "ios_error_domain_symbol_ok", "contracts_dev_path_leak",
        "cargo_lock_agplv3", "rust_spdx_gpl3", "rust_spdx_lgpl_ok",
    ],
)
def test_store_compliance_gate(tmp_path: Path, rel_path: str, content: str, should_fail: bool) -> None:
    import lock_rules  # noqa: PLC0415

    repo = make_clean_repo(tmp_path)
    target = repo / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")
    if rel_path.startswith("contracts/"):
        lock_rules.seal_contracts(repo)
    lock_rules.seal_protected(repo)
    code, report = run_gate(repo)
    if should_fail:
        assert code != 0 and "StoreComplianceGate" in report, report
    else:
        assert code == 0, report
