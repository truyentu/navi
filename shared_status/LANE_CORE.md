# LANE_CORE Status — Wave 1 (Updated: 2026-12-18)

- **Branch / Head:** `lane/core-rust` @ `d2b6858` (tách từ `contracts-v1.0.0` @ `f7acb7e`; `M1-C1` @ `5452254..6470a35`, `M1-C2` @ `cf0517c..75a2e0c`, `M1-C3` @ `909694f..1ab49dd`, `M1-C4` @ `4eb571f..d2b6858`)
- **Gate Result:** `python -B scripts/gate_local.py --strict --lane=AG-2` → **PASS** (`9/9` checks, `0 violation(s)`)
- **Workspace Verification:**
  - `cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4` → **PASS** (`68/68` tests: `uwp-codec-scheduler` 16, `nav-engine` 6, `gnss-fusion` 4, `speedcam-engine` 4, `map-packer` 8, `ble-v2-cleanroom` 11, `uniffi-sdk-producer` 19)
  - `cargo test --manifest-path core-rust/Cargo.toml --release -p ble-v2-cleanroom -j 4` → **PASS** (`11/11`, Step-2 local HMAC `< 1 ms`)
  - `cargo clippy --manifest-path core-rust/Cargo.toml --workspace --all-targets -j 4` → **PASS** (`0` warning; `M02..M07` `unsafe_code = "forbid"`, `M08` `#[forbid(unsafe_code)]` toàn bộ code viết tay & chỉ `#[allow(unsafe_code)]` cho `uniffi::include_scaffolding!`)
  - `cargo deny --manifest-path core-rust/Cargo.toml check licenses` & `--all-features` → **PASS** (`licenses ok`, `MIT / Apache-2.0 / Apache-2.0 WITH LLVM-exception / BSD-3-Clause / Unicode-3.0`, `MPL-2.0` giới hạn độc quyền 10 crate `uniffi*` theo `ADR-001`, `0` AGPL/GPL/NONE)
  - `python -B core-rust/scripts/package_sdk.py --verify` → **PASS** (`7/7` file trong `core-rust/CORE_SDK_SHA256.txt`, xác minh 47 token Swift/Kotlin & 113/113 C-ABI exports + `contract_version=33` trên `navi_core.dll`); `unittest test_package_sdk.py` → **PASS** (`7/7`)
  - `python -B tests/golden-traces/replay_runner.py --all --profiles profiles/` → **PASS** (`15/15`)
- **R3 Cross-Review:**
  - `M1-C1`, `M1-C2`, `M1-C3`: `brand-spec-reviewer` **APPROVED** + `brand-code-reviewer` **APPROVED**.
  - `M1-C4`: `brand-spec-reviewer` **APPROVED** + `brand-code-reviewer` **APPROVED** (0 Blocker/Major/Minor sau khắc phục toàn bộ phát hiện vòng 1 theo TDD RED→GREEN).
  - Trạng thái R3: **4/4 Unit Wave 1 `AG-2` đạt chuẩn kỹ thuật R3**, sẵn sàng mở PR Wave 1 cho `AG-0` & chờ chủ dự án duyệt cuối khi chốt Wave 1 / merge theo `AGENTS.md` §3.
- **Completed Units (Wave 1 `AG-2` — 4/4):**
  - [x] `M1-C1` (`R3`, `5452254`, `6470a35`): Workspace `core-rust/{Cargo.toml,deny.toml}`, 3 Anchor `profiles/` & `M05 uwp-codec-scheduler` (`7/7` valid & `9/9` invalid `.bin`, 3-Tier TX + `clear_non_critical`, Haptic `≥ 15s` + `is_request_enabled`, Idle Silence, soak 4h).
  - [x] `M1-C2` (`R3`, `cf0517c`, `2cc48db`, `75a2e0c`): `M02 nav-engine`, `M03 gnss-fusion`, `M04 speedcam-engine`.
  - [x] `M1-C3` (`R3`, `909694f`, `1ab49dd`): `M06 map-packer` & `M07 ble-v2-cleanroom` (100% clean-room).
  - [x] `M1-C4` (`R2/R3`, `4eb571f`, `6a4669d`, `d2b6858`): `M08 uniffi-sdk-producer` khớp 100% `contracts/uniffi/navi_core.udl` (4 top-level fn + 1 constructor + 24 methods `Send+Sync` + 17 `NaviError`, `plan_generation` fencing, `Arrived` dọn `P1/P2` + Auto-Yield `30s`, bám tuyến chống quay đầu & đúng bước rẽ, HTTP/1.1 deadline + RFC 9112 framing), `core-rust/scripts/{package_sdk.py,sdk_manifest.py,test_package_sdk.py}`, và `core-rust/CORE_SDK_SHA256.txt`.
- **Contract Change Requests (`CR`):** None (giữ nguyên `contracts/uniffi/navi_core.udl` @ `cfe68d8b...`).
- **Out-of-Scope Debt Spotted (chuyển `AG-0` ghi `DEBT.md` cho Wave 2):**
  1. **HTTPS TLS cho `OnlineHttpProvider` (`M1-G1.3`):** Wave 1 chỉ chạy HTTP (`http://`) cho local mock/backend và fail-closed `NetTlsOrHttpError` với `https://api.navi.vn` (chưa thêm crate TLS); Wave 2 cần tích hợp `rustls` sạch license hoặc transport proxy từ thin shell.
  2. **Offline road-graph `valhalla-mobile` (`D-005` / `M1-G1.3`):** `OfflineRouteProvider` Wave 1 mới dựng tuyến nối waypoint từ gói offline đã xác thực checksum, chưa link C++ `valhalla-mobile`.
  3. **Build native iOS/Android binaries (`D-006` / `M1-G1.1`):** Host Windows sinh trung thực host lib + Swift/Kotlin bindings (`CORE_SDK_SHA256.txt` ghi rõ `PENDING_CI_MACOS15` & `PENDING_ANDROID_NDK`); cần CI `macos-15` cho `NaviCore.xcframework.zip` và runner `cargo-ndk` + `kotlinc` + `JNA_JAR` cho `navi-core.aar` (gồm `classes.jar` + 2 ABI `.so`; lưu ý `core-rust/dist/` gitignored nên `--verify` chạy trên host/CI sau khi build).
  4. **Lưu ý bàn giao `AG-3`/`AG-4` (`M1-G1.3`):** Bindings UniFFI `0.33` sinh Kotlin `package uniffi.navi_core` với `sealed class NaviException` (`NetServerException`, `NetTlsOrHttpException`, `WatchMapRenderException`) và Swift `enum NaviError` PascalCase (`.RouteNoPath(message: String)`); cần khớp tên khi thay `KotlinStub`/`SwiftStub`.
  5. **Bench phần cứng `PoC-H1` (`D-001`):** Xác nhận framing dây CTR legacy trên Mi Band 9/9 Pro thật so với Encrypt-then-MAC 8B.
