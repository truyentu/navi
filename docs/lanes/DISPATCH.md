# DISPATCH.md — Bảng Chỉ thị Wave 2 (`M1-G1.3`) từ `AG-0` cho `AG-1..AG-5`

**Trạng thái:** `[WAVE 2 ACTIVE — STAGE 2A SONG SONG]` • **Cập nhật:** 26/12/2026 • **Trần:** `≤ 120L`  
**Nền hiện hành:** `origin/main` (đã gồm `W2-G0.1` trên nền `tag wave-1` @ `6247002`) • **Contracts:** **`contracts-v1.0.0` ĐÓNG BĂNG tới hết `M1`** *(Phương án B đã duyệt: dời `D-009` sang 1 đợt `contracts-v1.1.0` đầu `M2`; phần vendor binary/hardware của `D-012` tách sang `M1-G2.1/G2.2` `PoC-H1/H2`)*.

> **Cách worker đọc nhanh:** `git fetch origin --tags && git show origin/main:docs/lanes/DISPATCH.md`

---

## 1. Đồng bộ Worktree Trước Khi Bắt Đầu Stage 2A
- **5 worktree chính (`C:\dev\navi2-workspace\wt-*`):** chạy lệnh đồng bộ fast-forward (không cần `--force`):
  ```bash
  git fetch origin --tags && git rebase origin/main
  ```
- **4 worktree dự phòng `E:\DEV_CONTEXT_PROJECTs\navi2-workspace\wt-{core,ios,android,watches}`** *(nếu đồng bộ)*: cất 1 stub untracked Wave 0 trước khi rebase — **0 xóa file**:
  ```bash
  git stash push -u -m "archive-wave0-stub" -- shared_status/ && git fetch origin --tags && git rebase origin/main
  ```

---

## 2. Bảng Phân công Unit Wave 2 (`M1-G1.3` — 6 Lane `Zero-Overlap Write Scope`)

| Unit | Lane | Stage / Loại | Risk | Phụ thuộc | Scope & Deliverables chính (tuân trần `AGENTS.md` §2) |
| :--- | :---: | :--- | :---: | :--- | :--- |
| **`W2-G0.1`** | `AG-0` | `2A` Feature | `R2` | `wave-1` | **[MERGED trên `main` — CI `ci-gates`/`ios-build`/`rust-android-aar`/APK Audit thật PASS]** Nâng cấp `ios-build.yml` (`macos-15` `NaviCore.xcframework` + `Headers/` BUILT), tạo mới `android-build.yml` (`ubuntu-latest` NDK AArch64 16 KB + ARM32 `navi-core.aar` BUILT + Assemble & Audit APK thật PASS `3.1s`), tests governance & `.gitignore`; race Wave 1 `D-014` ở bước unit test Android đã được `AG-4` sửa, `android-build` `51834272194` PASS `2/2` job. |
| **`W2-W1`** | `AG-5` | `2A` Feature | `R3` | `wave-1` | **Ưu tiên Merge #2:** `transport_codec.js` (`≤ 120L`, ES5), đổi outbound `vela_bridge.js` sang `BASE64_WRAP` (`≤ 940 chars`), rebuild `capsule.rpk`/`band-pro.rpk` (`--enable-jsc`) & cập nhật `WATCH_ARTIFACTS_SHA256.txt`. |
| **`W2-B1`** | `AG-1` | `2A` Feature | `R2` | `wave-1` | `backend/tests/test_wave2_e2e_integration.py` (`≤ 260L`, HTTP + local TLS, 9/9 endpoint, `200`/`400 ROUTE_NO_PATH`/`400` malformed `fallback_offline: false`/`401`/`429`/`503`) + `backend/README.md` (`≤ 120L`). |
| **`W2-C1`** | `AG-2` | `2A` Feature | `R3` | `wave-1` | `tls_transport.rs` (`≤ 200L`, `#[forbid(unsafe_code)]`, `rustls 0.23` `ring`+`std`+`tls12` + `webpki-roots`), `deny.toml` (`ISC`, `CDLA-Permissive-2.0`, `ring` clarify), đọc `error_code`/`fallback_offline` trên `400` ở `routing.rs`, `uniffi_tls_tests.rs`. |
| **`W2-C2`** | `AG-2` | `2A→2B` Feature | `R2` | `W2-W1` | Sửa `package_sdk.py` dòng 206 (`cwd=manifest.parent` cho `cargo ndk`) & dòng 257–258 + `--verify-target` + 16 KB flag + rà `ZIP_STORED`; cập nhật `profiles/xiaomi/band9*.json` (`BASE64_WRAP`, `base64_max_chars: 940`, `pinned_rpk_sha256` thật); niêm phong `CORE_SDK_SHA256.txt` cuối. |
| **`W2-I1a`** | `AG-3` | `2A` Feature | `R2` | `wave-1` | `Resources/Profiles/{band9,band9pro,fit5}.json` + parity test, sửa GNSS `weakGnssAccuracyThresholdM = 30.0`, `KeychainAuthTokenStore.swift` (`≤ 220L`), StoreKit 2 `Transaction.updates`, tự lưu `RideRecord` + `ParkedVehiclePin`. |
| **`W2-I1b`** | `AG-3` | `2A→2B` Feature | `R3` | `W2-W1` | `XiaomiInterconnectCodec.swift` (`≤ 180L`, `BASE64_WRAP`), công khai `stopScanning()`, thay `MASS:PREP` bằng SPP v2/MASS opcodes khớp `mass.rs`, thay `.rpk` thật + pin SHA-256 từ `WATCH_ARTIFACTS_SHA256.txt`. |
| **`W2-I2`** | `AG-3` | `2B` Feature | `R3` | `W2-G0.1`, `W2-C2`, `I1a/b` | Swap `NaviCoreStub` → `build/NaviCore/NaviCore.xcframework` + `Sources/NaviCore/navi_core.swift`; xử lý xung đột tên `NaviCoreSessionProtocol`, `17/17` lỗi PascalCase, nạp full 11-field JSON, `planRoute` ngoài `@MainActor`, `RealRustCoreE2eTests.swift` *(chưa xóa `Stubs/NaviCoreStub/`)*. |
| **`W2-A1`** | `AG-4` | `2A` **Refactor** + bugfix `D-014` riêng | `R2` | `wave-1` | **[(b) MERGED @ `cca1dd3`, còn (a)]** (a) Commit **Refactor** tách riêng: chuyển state & coroutine khỏi `NaviShellRoot.kt` sang `NaviShellViewModel.kt` (`≤ 280L`, `StateFlow`); (b) Commit **Device-Fix/Bugfix** tách riêng đóng ngay **`D-014`** (`BleV2FallbackAdapter.kt:188-189 & 203-204` không rewind `idleSinceMs` + tiêm fake `clockMs`/`autoYieldScope` tại 4 file `WatchTransport{EdgeCases,Soak,Coordinator,Regression}Test.kt`) để xanh 100% `android-build.yml` Linux. |
| **`W2-A2`** | `AG-4` | `2A→2B` Feature | `R3` | `W2-W1` | Sửa `WEAK_ACCURACY_M = 30f` (`GnssSensorFusionBridge.kt:157`), `XiaomiInterconnectCodec.kt` (`≤ 180L`, `BASE64_WRAP` + `.rpk` SHA), nối `onSelectOffering` theo flavor (`playStore` `0` chuỗi chuyển khoản) + Robolectric tests. |
| **`W2-A3`** | `AG-4` | `2B` Feature | `R3` | `W2-G0.1`, `W2-C2`, `A1/A2` | Bỏ `KotlinStub`, gắn `-PnaviCoreAar` + JNA `5.15.0@aar` + host `.so`, chuyển sang `uniffi.navi_core.*` (`17/17` `NaviException`), nạp full 11-field JSON từ `assets`, `planRoute` qua `Dispatchers.IO`, odometer Haversine từ `TripSnapshot`, `RustNaviCoreE2eTest.kt`. |
| **`W2-G0.2`** | `AG-0` | `2B` Feature | `R2` | `W2-I2`, `W2-A3`, `W2-B1` | Khóa fail-closed `0-stub` trên `ios-build.yml` & `android-build.yml`, gỡ `ndk-shim` tạm sau `W2-C2`, chạy full `gate_local` + `pytest` + `replay_runner`, cập nhật `CURRENT_STATE.md`/`DEBT.md`/`TASKS.md` đóng `M1-G1.3` → `PoC-H1/H2`. |

---

## 3. Thứ tự Merge DAG Wave 2 & 9 Khóa Kỹ thuật Bắt buộc
- **Thứ tự Merge vào `main`:** `#1 AG-0 (W2-G0.1)` → `#2 AG-5 (W2-W1)` & `#3 AG-1 (W2-B1)` → `#4 AG-2 (W2-C1 + W2-C2)` → `#5a AG-3 (W2-I1a/I1b/I2)` & `#5b AG-4 (W2-A1/A2/A3)` → `#6 AG-0 (W2-G0.2)`.
- **9 khóa chống hồi quy đã xác minh:** (1) GNSS yếu `30.0 m` ở cả iOS & Android; (2) tránh va chạm `NaviCoreSessionProtocol` của UniFFI `0.33.0` trên Swift; (3) giải nén iOS SDK vào `mobile-ios/build/NaviCore/`; (4) Android cần JNA `5.15.0` + host `.so` (`-Djna.library.path=...`); (5) cờ CLI là `--targets ios|android` & sửa chuỗi `SKIPPED` dòng 257–258; (6) tách `tls_transport.rs` khỏi `http_wire.rs` (`373/400L`), đọc `fallback_offline` trên `400`, chạy `planRoute` ngoài UI thread; (7) `BASE64_WRAP` `≤ 940 chars` (`0` sửa `contracts/`); (8) odometer Android tính Haversine từ `TripSnapshot`; (9) Android `.so` căn lề `16 KB` (`-Wl,-z,max-page-size=16384`).

---

## 4. Cổng Bắt buộc & Báo cáo Lane
- Mỗi unit tuân trần `AGENTS.md` §2 (`2–5 files`, `≤ 800 dòng diff`, tách riêng `Feature` vs `Refactor`), **CẤM tự sửa `contracts/`**, **CẤM xóa file** khi chưa có duyệt riêng của chủ dự án.
- Trước khi push `origin/lane/<x>`, bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-<X>`, chạy đủ test bộ lane, soát chéo `R2`/`R3` và cập nhật `shared_status/LANE_<X>.md` (`≤ 100L`).
- Các mục phụ thuộc nhị phân/phần cứng hãng (`HiWear.xcframework`, AAR `xms-wearable`/WearEngine thật, Apple Team `WidgetKit` `.appex`, đo dây Mi Band 9) giữ `PENDING_HARDWARE_POC` cho `M1-G2.1`/`M1-G2.2`.
