# LANE_ANDROID (`AG-4`) — Thin Native Jetpack Compose Shell & Android Watch Adapters

**Trạng thái:** `[ACTIVE — WAVE 1 • contracts-v1.0.0]` • **Cập nhật:** 18/12/2026 • **Worktree:** `../wt-android/` • **Nhánh:** `lane/mobile-android` • **Module:** `M11` (`Risk: R2`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `mobile-android/**`, `adapters/xiaomi-android-xms/**`, `adapters/huawei-wearengine-android/**`, `shared_status/LANE_ANDROID.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `sim-mock/navi-mock-core/KotlinStub/**`, `sim-mock/navi-mock-api/**`, `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-ios/`, `adapters/*-ios*`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:** Thin Jetpack Compose shell (`playStore` & `directAppGallery`), MapLibre Native, FGS (`location|connectedDevice`) + FLP 3DMA + `GPS_PROVIDER` Doppler, 2 Notification Listeners an toàn (Zalo `Strict Incoming-Only` & GMaps Mirror Opt-In), OEM Diagnostics Wizard, và 2 adapter Android tách rời cấm import chéo.
- **OUT:** Không viết logic routing, ZUPT, R-Tree hay crypto BLE V2 bằng Kotlin; **flavor `playStore` CẤM tuyệt đối chuỗi chuyển khoản/nhập mã** (`StoreComplianceGate` HARD FAIL); không khóa Trial bằng Play Integrity.

## 3. Nhiệm vụ Wave 1 Cụ thể (Căn cứ `contracts-v1.0.0` — Chi tiết tại [M1 TASKS](../roadmap/M1_v1_anchors/TASKS.md))
1. **`M1-A1` (`R2` — Compose Thin Shell 2 Flavor & Offline Onboarding trên `KotlinStub`):**
   - Khởi tạo Gradle `mobile-android/` (2 flavor `playStore` & `directAppGallery`) dùng `sim-mock/navi-mock-core/KotlinStub/` & `sim-mock/navi-mock-api/`.
   - Implement `Zero-Blocker Offline Onboarding` (`≥ 48×48 dp`, Airplane Mode + cỡ chữ `200%`), `MapRouting` MapLibre, `Search` + `ACTION_VIEW` `geo:`/Share Intent, ánh xạ **31/31 `error_catalog.json`**; Billing `playStore` (timeout `8s`, Non-GMS detect `1s`) vs `directAppGallery` (AppGallery IAP/VietQR).
2. **`M1-A2` (`R2` — FGS GNSS 3DMA, Zalo/GMaps Listeners An toàn & OEM Diagnostics):**
   - Viết failing unit tests & implement `ZaloIncomingClassifier` (đủ **2 nút `Nghe + Từ chối`**, chặn `"Đang gọi"` & `usesChronometer == true` → `0x06 < 200 ms`) và `GmapsMirrorListener` (mặc định TẮT, lọc `FLAG_ONGOING_EVENT + CATEGORY_NAVIGATION + nút Thoát`, bỏ qua Glanceable Preview).
   - Implement `NavForegroundService` (FLP 3DMA + `GPS_PROVIDER` + Baro/Accel), `OemDiagnosticsWizard` (HyperOS, OneUI, ColorOS Associated Launch, OriginOS, EMUI), `WatchDashboard` & `RideJournal`.
3. **`M1-A3` (`R3` — 2 Android Watch Adapters Tách rời & Chuyển Sang `navi-core.aar` ở Wave 2):**
   - `adapters/xiaomi-android-xms/`: `xms-wearable` + fallback BLE V2/SPP, `<queries>` đủ `com.xiaomi.wearable` & `com.mi.health`, Pre-Flight `GET_INSTALLED_LIST` + retry `PREPARE_INSTALL_APP` (`1s→2s→4s`) + xác minh luồng Non-Root `authKey` (`D-001`).
   - `adapters/huawei-wearengine-android/`: WearEngine Android SDK + 1-in-flight `isTransferring`; Wave 2 đổi `KotlinStub` → `navi-core.aar`.

## 4. Cổng Kiểm định & Bàn giao Cuối Sóng
- **Trần & Tài nguyên:** Mọi `.kt`/`.java` trong `mobile-android/**` `≤ 280L`/file (theo `gate_checks.py`), mọi file trong `adapters/**` `≤ 300L`/file; Windows chạy Gradle `--max-workers=4`.
- **Lệnh bắt buộc trước PR:** Trong `mobile-android/`: `./gradlew testPlayStoreDebugUnitTest assemblePlayStoreDebug assembleDirectAppGalleryDebug --max-workers=4`; tại repo root: `python scripts/gate_local.py --strict --lane=AG-4`.
- **Báo cáo & CR:** Cập nhật `shared_status/LANE_ANDROID.md` (`≤ 100L`); ghi `CR` nếu cần thay đổi `contracts/`.
