# LANE_ANDROID (`AG-4`) — Thin Native Jetpack Compose Shell & Android Watch Adapters

**Trạng thái:** `[READY AFTER M0]` • **Worktree:** `../wt-android/` • **Nhánh:** `lane/mobile-android` • **Module:** `M11` (`Risk: R2`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `mobile-android/**`, `adapters/xiaomi-android-xms/**`, `adapters/huawei-wearengine-android/**`, `shared_status/LANE_ANDROID.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `sim-mock/navi-mock-core/**`, `sim-mock/navi-mock-api/**`, `docs/design-spec-v1.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-ios/`, `adapters/*-ios*`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:**
  1. Giao diện **Jetpack Compose** mỏng theo Vertical Feature Slice (`MapLibre Native`, 6 trụ cột tính năng, Device Dashboard & Live Preview, `Tùy chỉnh Chữ & Màu`, Ride Journal, `geo:` & Share Intent).
  2. Định vị & cảm biến nền: Foreground Service (`location|connectedDevice`) + **FLP 3DMA** + Barometer + Accelerometer đẩy vào `navi-core.aar` (giai đoạn đầu phát triển dùng `sim-mock/navi-mock-core/`).
  3. **2 Notification Listener an toàn tuyệt đối:**
     - **Zalo / OTT `Strict Incoming-Only Classifier`:** Yêu cầu đủ **CẢ 2 nút `Nghe + Từ chối`**, chặn `"Đang gọi"` và `usesChronometer == true` → đẩy `0x06 CallAlert` `< 200 ms`.
     - **Hybrid Google Maps Mirror (mặc định TẮT — Opt-In):** Lọc chặt `FLAG_ONGOING_EVENT + CATEGORY_NAVIGATION + nút Thoát`, bỏ qua Glanceable Preview.
  4. **2 Adapter tách biệt hoàn toàn (cấm import chéo):**
     - `adapters/xiaomi-android-xms/`: `xms-wearable` + fallback BLE V2/SPP (hỗ trợ cả `Band 8 Pro`), khai báo `<queries>` đủ **`com.xiaomi.wearable` & `com.mi.health`**.
     - `adapters/huawei-wearengine-android/`: Wear Engine Android SDK + quản lý 1-in-flight `isTransferring`.
  5. **OEM Diagnostics Wizard & Phân phối 2 Flavor Đúng Luật:**
     - Deep Intent cho HyperOS, OneUI, **ColorOS Associated Launch**, OriginOS, EMUI; phát hiện Non-GMS trong `1s`; timeout Play Billing `8s`; dùng thử 7 ngày **không khóa Play Integrity**.
     - **Flavor `playStore`:** Chỉ dùng Google Play Billing (**CẤM tuyệt đối** nút nhập mã chuyển khoản!). **Flavor `directAppGallery`:** AppGallery IAP / Direct APK VietQR hợp pháp cho máy nội địa CN.
- **OUT:** Không viết logic routing, ZUPT, R-Tree hay crypto BLE V2 bằng Kotlin.

## 3. Trần & Cổng Kiểm định
- UI Compose `≤ 280L`/file, Adapter/Service `≤ 300L`/file; PC Windows giới hạn Gradle `--max-workers=4`.
- Bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-4` (gồm Onboarding `48×48 dp` Chế độ Máy bay + cỡ chữ `200%`).
- **Nhiệm vụ Wave 1 cụ thể:** *(AG-0 sẽ điền chi tiết ngay khi M0 đóng băng `contracts-v1.0.0`.)*
