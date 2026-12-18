# LANE_IOS (`AG-3`) — Thin Native SwiftUI Shell & iOS Watch Adapters

**Trạng thái:** `[ACTIVE — WAVE 1 • contracts-v1.0.0]` • **Cập nhật:** 18/12/2026 • **Worktree:** `../wt-ios/` • **Nhánh:** `lane/mobile-ios` • **Module:** `M10` (`Risk: R2`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `mobile-ios/**`, `adapters/xiaomi-ios-blev2/**`, `adapters/huawei-wearengine-ios/**`, `shared_status/LANE_IOS.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `sim-mock/navi-mock-core/SwiftStub/**`, `sim-mock/navi-mock-api/**`, `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-android/`, `adapters/*-android*`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:** Thin SwiftUI shell theo Vertical Feature Slice (`MapLibre Native`, 6 trụ cột UX), cảm biến nền iOS 17/18 (`CLServiceSession`, `liveUpdates`, `CMAltimeter`, `CMMotionManager`), Share Extension + Clipboard parser, Dynamic Island, TTS tiếng Việt, 2 adapter iOS tách rời cấm import chéo, và tuân thủ Apple App Store 100% (`2.5.2`, `3.1.1`, `3.1.3(b)`, `5.2.1`).
- **OUT:** Không viết logic routing, ZUPT, R-Tree hay crypto BLE V2 bằng Swift; **CẤM tuyệt đối** nút/text nhập mã chuyển khoản hay tải `.rpk` từ server.

## 3. Nhiệm vụ Wave 1 Cụ thể (Căn cứ `contracts-v1.0.0` — Chi tiết tại [M1 TASKS](../roadmap/M1_v1_anchors/TASKS.md))
1. **`M1-I1` (`R2` — Thin Shell, Offline Onboarding & Error Catalog trên `SwiftStub`):**
   - Khởi tạo `mobile-ios/` tiêu thụ `sim-mock/navi-mock-core/SwiftStub/` & `sim-mock/navi-mock-api/` (`python sim-mock/navi-mock-api/server.py --port 8089`).
   - Implement `Zero-Blocker Offline Onboarding` (tóm tắt điều khoản 100% offline, tap `≥ 44×44 pt`, pass Airplane Mode + Dynamic Type `200%`), `MapRouting` (`MapLibre Native`, tắt `1.1×` lag), `Search` (debounce `300–350 ms`, LRU 24h), `ShareExtension` & ánh xạ đủ **31/31 mã `contracts/errors/error_catalog.json`** (0 chuỗi thô).
2. **`M1-I2` (`R2` — Background GNSS, 6 Trụ cột UX & Apple IAP `3.1.3(b)`):**
   - Implement `CLServiceSession` + `CLLocationUpdate.liveUpdates(.automotiveNavigation)` + `CLBackgroundActivitySession` + `CMAltimeter`/`CMMotionManager`, Dynamic Island Live Activity & TTS tiếng Việt.
   - Implement `WatchDashboard` + Live Watch Preview (`Tùy chỉnh Chữ & Màu` khóa trong `clamp()`, 4 chế độ AMOLED Sleep/`Auto Eco`, Haptic Matrix), `RideJournal` SQLite + GPX, Non-IAP Trial 7 ngày (`SKError.paymentNotAllowed`-safe) + Apple IAP + đồng bộ `3.1.3(b)`.
3. **`M1-I3` (`R3` — 2 iOS Watch Adapters Tách rời & Chuyển Sang `NaviCore.xcframework` ở Wave 2):**
   - `adapters/xiaomi-ios-blev2/`: `CoreBluetooth` (`0xFE95`, `005E/005F`), State Restoration, `UIDocumentPicker` copy đồng bộ `manifest.sqlite + -wal + -shm`, `Auto-Yield` `cancelPeripheralConnection()`, nhúng cứng `.rpk` cài/gỡ offline.
   - `adapters/huawei-wearengine-ios/`: WearEngine iOS SDK, xử lý App-Switch `WESErrorCode = 9`, cảnh báo nền cho iPhone RAM 4–6 GB; Wave 2 đổi `SwiftStub` → `NaviCore.xcframework` & chạy CI `macos-15` (`D-006`).

## 4. Cổng Kiểm định & Bàn giao Cuối Sóng
- **Trần:** Mọi `.swift` trong `mobile-ios/**` `≤ 280L`/file (theo `gate_checks.py`), mọi file trong `adapters/**` `≤ 300L`/file; PR `2–5 files / ≤ 800 diff`.
- **Lệnh bắt buộc trước PR:** `python scripts/gate_local.py --strict --lane=AG-3` (`StoreComplianceGate` + `CrossVendorIsolationGate`) + CI `macos-15` build/test xanh.
- **Báo cáo & CR:** Cập nhật `shared_status/LANE_IOS.md` (`≤ 100L`); phối hợp `AG-0` + `AG-5` ở Wave 2 hoàn tất `PoC-H2` (`D-002`).
