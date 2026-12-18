# DISPATCH.md — Bảng Chỉ thị Sóng từ `AG-0` cho `AG-1..AG-5`

**Trạng thái:** `[ACTIVE — M1 / WAVE 1]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 120 dòng`  
**Nền hiện hành:** `origin/main` (sau `CR-AG5-001 @ d6dedef` & [ADR-006](../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md)) • **Contracts:** **`contracts-v1.0.0` ĐÓNG BĂNG suốt Wave 1** (`0` sửa `contracts/**`).

> **Cách worker đọc nhanh (không cần rebase giữa sóng):** `git fetch origin main && git show origin/main:docs/lanes/DISPATCH.md` *(hoặc đọc trực tiếp `..\navi2\docs\lanes\DISPATCH.md` trên cùng máy)*.

---

## Luật chung Đang Áp dụng cho Cả 5 Lane
1. **Đóng băng `contracts-v1.0.0` (`ADR-006`):** Giữ nguyên `23` file hợp đồng & `31` mã `error_catalog.json` suốt Wave 1; mọi CR không chặn được gom sang đợt `contracts-v1.0.1` (`D-009`) sau merge `wave-1`.
2. **Thứ tự Merge DAG (`M1-G1.2`):** `lane/backend → lane/core-rust → lane/watches-v1 → lane/mobile-ios & lane/mobile-android`. Chỉ mở PR Wave 1 khi **hoàn tất 100% unit Wave 1 của lane**, đã `git rebase origin/main`, PASS `gate_local --strict --lane=<AG-X>`, PASS đủ unit tests & cập nhật `shared_status/LANE_<X>.md`.

---

## Chỉ thị Riêng Từng Lane

### `AG-1` (`lane/backend` • Đã đạt `d32a2e0`)
- **R3 Sign-Off:** Chủ dự án **ĐÃ DUYỆT `M1-B1` (`R3`)** → **MỞ KHÓA chạy ngay `M1-B2` & `M1-B3`**.
- **CR-B1-01 & CR-B1-02 (`ADR-006`):** Giữ nguyên quy ước khớp `sim-mock/navi-mock-api/server.py` trong Wave 1:
  - Validation error → HTTP `400` + `{"error_code": "NET_TLS_OR_HTTP_ERROR", "retryable": false, "fallback_offline": false}` (`INVALID_REQUEST` chuyển sang `v1.0.1` / `D-009`).
  - Thiếu/rỗng/quá dài `X-Device-Token` trên mọi endpoint (`9/9`) → `401 AUTH_SESSION_EXPIRED`.
  - Bước cuối khi có `WalkLastMile` → **`[..., Arrive(14), WalkLastMile(15)]`** (đã khớp 100% `AG-2`).
- **Đích mở PR Wave 1 (nút #1 DAG):** Hoàn tất `M1-B2` (`GET /v1/search`, `martin.yaml`, rate-limit CGNAT-safe chung) + `M1-B3` (`backend/db/schema.sql ≤ 200L` + 7 endpoint còn lại → `9/9` endpoint PASS), rebase `origin/main`, chạy `pytest backend/tests/ -v` + `gate_local --strict --lane=AG-1`, cập nhật `LANE_BACKEND.md` & mở PR.

### `AG-2` (`lane/core-rust` • Đã đạt `f31d41d`)
- **R3 Sign-Off:** Chủ dự án **ĐÃ DUYỆT `M1-C1` & `M1-C2` (`R3`)** → tiếp tục ngay **`M1-C3` (`R3`)** (`map-packer` + `ble-v2-cleanroom`) và **`M1-C4` (`R2`)** (`uniffi-sdk-producer` + `package_sdk.py` + `core-rust/CORE_SDK_SHA256.txt`).
- **Lưu ý đối chiếu:** Thứ tự `[Arrive(14), WalkLastMile(15)]` đã khớp `AG-1`; `pinned_rpk_sha256` trong `profiles/xiaomi/band9*.json` chưa cần pin trong Wave 1 (đồng bộ sau khi `watches-v1` hoàn tất `M1-W2..W3`).
- **Đích mở PR Wave 1 (nút #2 DAG):** Xong `M1-C3..C4`, PASS `cargo test --workspace -j 4`, `cargo deny check licenses`, `gate_local --strict --lane=AG-2`, R3 review `M1-C3`, rebase `origin/main` & mở PR.

### `AG-5` (`lane/watches-v1` • Đã đạt `b0af34c` trên `d6dedef`)
- **R3 Sign-Off:** Chủ dự án **ĐÃ DUYỆT `M1-W1` (`R3`)** (`CR-AG5-001` đã đóng @ `d6dedef`) → tiếp tục ngay **`M1-W2` (`R2`)** (`watches/huawei-shared-core/` → ES5.1 `acorn --ecma5`) và **`M1-W3` (`R3`)** (`watches/huawei-lite-js/` Anchor `Watch Fit 5` `408*480` + khung `466*466`).
- **Điểm tích hợp `D-010`:** Ghi rõ quy ước framing outbound `hex` (và inbound linh hoạt) của `vela_bridge.js` trong `LANE_WATCHES.md` để `AG-3`/`AG-4` khớp khi làm `M1-I3`/`M1-A3`.
- **Đích mở PR Wave 1 (nút #3 DAG):** Xong `M1-W2..W3`, cập nhật đầy đủ `watches/WATCH_ARTIFACTS_SHA256.txt`, PASS `gate_local --strict --lane=AG-5`, R3 review `M1-W3`, rebase `origin/main` & mở PR.

### `AG-3` (`lane/mobile-ios` • Đã đạt `3f79cdb`)
- **Việc ngay trước mắt (`M1-I2`):** Chờ/xác nhận xanh job Swift `ios-build.yml` (`50315415076`), hoàn tất R2 cross-review và **cập nhật `shared_status/LANE_IOS.md`** (hiện đang trễ ở `20009d8`). Đề xuất `SwiftStub/Package.swift` ghi nhận không chặn Wave 1.
- **Triển khai tiếp (`M1-I3` `R3`) & khóa sẵn bẫy `D-010`:**
  1. **Quan trọng (`D-010`):** Thay `deviceProfileJson: #"{"model_id":"xiaomi.band9"}"#` trong `NaviApp.swift` bằng full JSON 11 trường khớp `profiles/xiaomi/band9.json` (và đồng bộ `weakGnssAccuracyThresholdM = 30.0` khớp `gnss-fusion`) để không crash `InvalidDeviceProfile` khi thay `SwiftStub` → `NaviCore.xcframework` ở `M1-G1.3`.
  2. Xây dựng 2 adapter tách rời `adapters/xiaomi-ios-blev2/` & `adapters/huawei-wearengine-ios/`, khớp framing `@system.interconnect` với `AG-5` (`vela_bridge.js`), rebase `origin/main`, PASS `macos-15` CI + `gate_local --strict --lane=AG-3` & mở PR (nút #4 DAG).

### `AG-4` (`lane/mobile-android` • Đã đạt `8f01bbb`)
- **Trạng thái:** `M1-A1` (`R2`) đã xanh hoàn toàn (`39/39` unit tests, 2 flavor sạch StoreCompliance) → tiếp tục ngay **`M1-A2` (`R2`)** (`NavForegroundService`, `ZaloIncomingClassifier`, `GmapsMirrorListener`, `OemDiagnosticsWizard`, `WatchDashboard`, `RideJournal`) và **`M1-A3` (`R3`)** (`adapters/xiaomi-android-xms/`, `adapters/huawei-wearengine-android/`).
- **Khóa sẵn bẫy `D-010`:** Thay `DEFAULT_PROFILE_JSON` rút gọn trong `NaviCoreGateway.kt` bằng full JSON 11 trường khớp `profiles/xiaomi/band9.json` để tránh `InvalidDeviceProfile` khi gắn `navi-core.aar` ở `M1-G1.3`; khớp framing `@system.interconnect` với `AG-5` (`vela_bridge.js`) trong `M1-A3`.
- **Đích mở PR Wave 1 (nút #4 DAG):** Xong `M1-A2..A3`, PASS `./gradlew testPlayStoreDebugUnitTest testDirectAppGalleryDebugUnitTest assemblePlayStoreDebug assembleDirectAppGalleryDebug --max-workers=4` + `gate_local --strict --lane=AG-4`, rebase `origin/main` & mở PR.
