# LANE_IOS (`AG-3`) — Thin Native SwiftUI Shell & iOS Watch Adapters

**Trạng thái:** `[READY AFTER M0]` • **Worktree:** `../wt-ios/` • **Nhánh:** `lane/mobile-ios` • **Module:** `M10` (`Risk: R2`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `mobile-ios/**`, `adapters/xiaomi-ios-blev2/**`, `adapters/huawei-wearengine-ios/**`, `shared_status/LANE_IOS.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `sim-mock/navi-mock-core/**`, `sim-mock/navi-mock-api/**`, `docs/design-spec-v1.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-android/`, `adapters/*-android*`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:**
  1. Giao diện **SwiftUI** mỏng theo Vertical Feature Slice (`MapLibre Native`, 6 trụ cột tính năng, Device Dashboard & Live Watch Preview, `Tùy chỉnh Chữ & Màu`, Ride Journal, Diagnostics Wizard).
  2. Cảm biến nền chuẩn iOS 17/18: `CLServiceSession` + `CLLocationUpdate.liveUpdates` + `CMAltimeter` + `CMMotionManager` đẩy vào `NaviCore.xcframework` (giai đoạn đầu phát triển song song dùng stub `sim-mock/navi-mock-core/`).
  3. **Share Extension & Clipboard Parser** cho Google Maps / Apple Maps / Zalo; Dynamic Island Live Activity; TTS tiếng Việt.
  4. **2 Adapter tách biệt hoàn toàn (cấm import chéo):**
     - `adapters/xiaomi-ios-blev2/`: `CoreBluetooth` (`0xFE95`, `005E/005F`) + State Restoration + `UIDocumentPicker` copy đủ `manifest.sqlite + -wal + -shm`.
     - `adapters/huawei-wearengine-ios/`: Huawei Wear Engine iOS SDK + xử lý App-Switch `WESErrorCode = 9` + cảnh báo nền cho iPhone RAM 4–6 GB.
  5. **Tuân thủ Apple App Store 100%:** Dùng thử 7 ngày Non-IAP (`SKError.paymentNotAllowed`-safe), Apple IAP chuẩn + đồng bộ tài khoản `3.1.3(b)` (**CẤM tuyệt đối** mọi nút/text nhập mã chuyển khoản!), `Zero-Blocker Offline Onboarding` (`44×44 pt`, Airplane Mode + cỡ chữ `200%`).
- **OUT:** Không viết logic routing, ZUPT, R-Tree hay crypto BLE V2 bằng Swift; không sửa `contracts/uniffi/navi_core.udl`.

## 3. Trần & Cổng Kiểm định
- UI SwiftUI `≤ 280L`/file, Adapter/Service `≤ 300L`/file; biên dịch Xcode/IPA chạy trên **GitHub Actions `macos-15`** (hoặc Mac cục bộ).
- Bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-3` (`StoreComplianceGate` + `CrossVendorIsolationGate` + `LaneScopeGate`).
- **Nhiệm vụ Wave 1 cụ thể:** *(AG-0 sẽ điền chi tiết ngay khi M0 đóng băng `contracts-v1.0.0`.)*
