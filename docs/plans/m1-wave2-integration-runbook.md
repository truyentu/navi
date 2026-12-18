# Runbook Hợp nhất Wave 2 (`M1-G1.2` & `M1-G1.3`) — DAG Merge & `NaviCore.xcframework`

**Trạng thái:** `[READY — CHUẨN BỊ SÓNG 2]` • **Cập nhật:** 18/12/2026 • **Chủ trì:** `AG-0` • **Risk Tier:** `R2` (`R3` nếu chạm file sealed)  
**Tham chiếu:** [PLAN.md](../roadmap/M1_v1_anchors/PLAN.md) • [TASKS.md](../roadmap/M1_v1_anchors/TASKS.md) • [ACCEPTANCE.md](../roadmap/M1_v1_anchors/ACCEPTANCE.md) • [ADR-006](../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md)

---

## 1. Hàng đợi Merge DAG Wave 1 (`M1-G1.2`) — Thứ tự Bất biến
Chỉ merge nút kế tiếp khi nút trước đã xanh CI trên `main`. Mỗi nút phải **rebase lên `origin/main` mới nhất**, có **0 sửa `contracts/`**, đủ R2/R3 reviewer + duyệt R3 của chủ dự án.

| Nút | Nhánh (`Owner`) | Điều kiện cứng trước khi Merge vào `main` | Lệnh kiểm chứng sau khi Merge trên `main` |
| :-: | :--- | :--- | :--- |
| **1** | `lane/backend` (`AG-1`) | Đủ `M1-B1..B3` (**9/9 endpoint**), R3 `M1-B1` đã duyệt, rebase `origin/main`, PR mở | `pytest backend/tests/ -v` && `python scripts/gate_local.py --strict --lane=AG-0` |
| **2** | `lane/core-rust` (`AG-2`) | Đủ `M1-C1..C4`, R3 `M1-C1..C3` đã duyệt, có `core-rust/CORE_SDK_SHA256.txt`, rebase `origin/main` | `cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4` && `cargo deny --manifest-path core-rust/Cargo.toml check licenses` && `python tests/golden-traces/replay_runner.py --all --profiles profiles/` |
| **3** | `lane/watches-v1` (`AG-5`) | Đủ `M1-W1..W3` (Vela + Huawei `M15`/`M13`), R3 `M1-W1` & `M1-W3` đã duyệt, đủ hash trong `watches/WATCH_ARTIFACTS_SHA256.txt` | `node watches/huawei-shared-core/scripts/emit-dual.mjs` && `python scripts/gate_local.py --strict --lane=AG-0` |
| **4a** | `lane/mobile-ios` (`AG-3`) | Đủ `M1-I1..I3` (`R3` adapters đã duyệt), đã sửa **`D-010`** (full 11-field profile JSON + framing `@system.interconnect`), xanh `macos-15` `ios-build.yml` | CI `ios-build.yml` (`macos-15`) + `ci-gates.yml` PASS |
| **4b** | `lane/mobile-android` (`AG-4`) | Đủ `M1-A1..A3` (`R3` adapters đã duyệt), đã sửa **`D-010`**, xanh 2 flavor `playStore` & `directAppGallery` | Trong `mobile-android/`: `./gradlew testPlayStoreDebugUnitTest testDirectAppGalleryDebugUnitTest assemblePlayStoreDebug assembleDirectAppGalleryDebug --max-workers=4` |

### Chốt Wave 1 (`tag wave-1`)
1. Xác minh toàn bộ `python scripts/gate_local.py --strict --lane=AG-0` + `python -m pytest tests/ -v` + `replay_runner.py --all --profiles profiles/` PASS 100%.
2. Gắn tag **`wave-1`** trên `main` và đẩy `git push origin main --tags`.
3. Cập nhật [DISPATCH.md](../lanes/DISPATCH.md) lệnh cho 5 worktree `git fetch origin --tags && git rebase wave-1`.
4. *(Tùy chọn theo `D-009`)* Quyết định chạy đợt **`contracts-v1.0.1`** nguyên tử (`CR-B1-01`, `CR-B1-02`) ngay sau `wave-1` hoặc dời sang đầu `M2` (nếu mở `v1.0.1`, cập nhật đồng bộ `contracts/`, `CONTRACTS_SHA256.txt`, `.audit/protected_checksums.sha256`, `sim-mock/`, và parity tests iOS/Android dưới phê duyệt R3).

---

## 2. Thiết kế Nâng cấp `.github/workflows/ios-build.yml` cho `M1-G1.3` (`NaviCore.xcframework` Thật)
Áp dụng ngay sau khi **Nút #2 (`lane/core-rust` có `M1-C4` `uniffi-sdk-producer`)** và **Nút #4a (`lane/mobile-ios`)** đã merge vào `main`:

1. **Trong job `rust-ios-xcframework` (`macos-15`):**
   - Sau khi `cargo build --manifest-path core-rust/uniffi-sdk-producer/Cargo.toml --lib --release --target aarch64-apple-ios` & `aarch64-apple-ios-sim` PASS:
   - Chạy `python3 core-rust/scripts/package_sdk.py --target ios` (sinh Swift UniFFI bindings từ `contracts/uniffi/navi_core.udl`, đóng gói `NaviCore.xcframework` bằng `xcodebuild -create-xcframework` gồm device `arm64` + simulator `arm64`, và kiểm khớp chữ ký `core-rust/CORE_SDK_SHA256.txt`).
   - Upload artifact `NaviCore.xcframework` + generated Swift module (`actions/upload-artifact@v4`, retention `1` day) cho job downstream.
2. **Trong job `ios-app-build-and-test` (`needs: [rust-ios-xcframework]` ở Wave 2):**
   - Download `NaviCore.xcframework` vào đúng vị trí binaryTarget trong `mobile-ios/Package.swift` (thay thế `mobile-ios/Stubs/NaviCoreStub/`).
   - Chạy `xcodebuild test -scheme NaviApp` trên iOS Simulator **với Rust Core thật** (kiểm chứng `17/17` `NaviError`, `load_device_profile` với full `profiles/xiaomi/band9.json`, `plan_route` đi qua `NaviCoreSession`, và `0` phụ thuộc `SwiftStub` trong target production).
   - Giữ bước smoke-test `sim-mock/navi-mock-core/SwiftStub` ở nhánh riêng hoặc đổi sang verify `NaviCore.xcframework` để khớp `G1-4` (*"0 còn stub"*).
3. **Đồng bộ `tests/governance/test_ios_build_workflow.py`:**
   - Cập nhật assertions workflow (thêm kiểm chứng bước đóng gói `NaviCore.xcframework` & `CORE_SDK_SHA256.txt`, giữ fail-closed `set -euo pipefail`, `permissions: contents: read`, `CARGO_BUILD_JOBS=4`).

---

## 3. Checklist Khóa Bẫy `D-010` Trước Khi Đóng `M1-G1.3`
- [ ] **iOS (`AG-3`) & Android (`AG-4`):** Khởi tạo `NaviCoreSession` bằng full JSON 11 trường từ `profiles/xiaomi/band9.json` (không dùng chuỗi rút gọn `{"model_id":"xiaomi.band9"}`).
- [ ] **Định tuyến qua Core (`boundary-walkthroughs.md` Luồng 1):** Chuyển gọi `/v1/route` trong `MapRoutingViewModel` (iOS) & `MapRoutingController` (Android) đi qua `NaviCoreSession::plan_route` để `PureRamTripFsm` giữ đúng `active_route`.
- [ ] **Đồng bộ ngưỡng GNSS:** `weakGnssAccuracyThresholdM` trên iOS khớp `GPS_WEAK_ACCURACY_M = 30.0 m` trong `gnss-fusion`.
- [ ] **Framing `@system.interconnect`:** `adapters/xiaomi-ios-blev2/` & `adapters/xiaomi-android-xms/` khớp 100% với `watches/xiaomi-vela/shared/vela_bridge.js`.
- [ ] **Pin `pinned_rpk_sha256`:** Cập nhật SHA-256 thực từ `watches/WATCH_ARTIFACTS_SHA256.txt` vào `profiles/xiaomi/{band9,band9pro}.json` trước khi vào bench `PoC-H1`.
