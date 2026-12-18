# LANE_ANDROID Status — Wave 1 (Updated: 2026-12-18)

- **Branch / Base:** `lane/mobile-android` (tách từ `contracts-v1.0.0` @ `f7acb7e`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-4` → **PASS (0 violation(s))**
- **R2 Reviews:** `M1-A1` & `M1-A2` đều đạt **COMPLIANT / APPROVED** từ cả `brand-spec-reviewer` & `brand-code-reviewer` (`0` Critical, `0` Important)

## Completed Units
- [x] **M1-A1 (`R2` @ `8f01bbb` — Compose Thin Shell 2 Flavor, Offline Onboarding & 31/31 Error Catalog):**
  - Gradle 2 flavor (`playStore` & `directAppGallery`) nối `KotlinStub`, `error_catalog.json`, `navi-mock-api`; Zero-Blocker Offline Onboarding (`≥ 48×48 dp`, tóm tắt Chính sách 100% offline, Airplane Mode + font `200%`); ánh xạ `31/31` lỗi; MapLibre, Search (`normalizeVnQuery`, debounce `320 ms`, LRU 24h) + `NavIntentParser` (`geo:`/GMaps/Share); Billing `playStore` (`8s` timeout, `1s` Non-GMS, `<queries>`, `0` chuỗi thanh toán ngoài cả source lẫn APK) vs `directAppGallery` (AppGallery IAP + VietQR).
- [x] **M1-A2 (`R2` — FGS GNSS 3DMA, Zalo/GMaps Listeners An toàn, OEM Wizard, WatchDashboard & RideJournal):**
  - `ZaloIncomingClassifier` + `ZaloCallAlertBridge` + `NaviNotificationListenerService`: Strict Incoming-Only (đủ 2 nút `Nghe + Từ chối`, bắt buộc ngữ cảnh cuộc gọi `CATEGORY_CALL`/`CallStyle`/ongoing, chặn 100% `"Đang gọi"`, NBSP `\u00A0`, `usesChronometer`, lời mời kết bạn; chỉ enqueue `0x06` `P0_CRITICAL` `< 200 ms`, không tự pop hàng đợi TX; dọn TTL + `onListenerDisconnected`).
  - `GmapsMirrorListener`: mặc định **TẮT (Opt-In)**, lọc `FLAG_ONGOING_EVENT + CATEGORY_NAVIGATION + nút Thoát`, chặn 100% Glanceable Preview, khóa theo `activeNotificationKey`, parse NBSP & `1.200 m`.
  - `NavForegroundService` (`location|connectedDevice`, `START_NOT_STICKY`, kiểm tra runtime `ACCESS_FINE_LOCATION`/`BLUETOOTH_CONNECT` an toàn `targetSdk = 35`) + `DualStreamLocationSource` (`playStore` FLP 3DMA + `GPS_PROVIDER` Doppler vs `directAppGallery` 0 GMS) + `GnssSensorFusionBridge` (ưu tiên vị trí FLP 3DMA, lọc `NaN`, dung sai lệch UTC `±3s`, `GNSS_SIGNAL_WEAK` lên UI, 0 gói khi `IDLE`).
  - `OemDiagnosticsWizard` + `OemDeepIntentResolver` (HyperOS, OneUI, ColorOS Associated Launch, OriginOS, EMUI, đọc quyền hệ thống thật ở `ON_RESUME`, `OEM_ASSOCIATED_LAUNCH_DENIED`), `WatchDashboard` (4 Style, 4 Sleep gồm `Auto Eco` & `Dim Sleep 75–80%`, `Tùy chỉnh Chữ & 5 Màu tuyến` trong `clamp()`, Ma trận Rung đầy đủ `cooldown ≥ 15s`, ping chỉ khi Foreground) và `RideJournal` (SQLite cục bộ async `Dispatchers.IO`, `GpxExporter` `%.6f`).
  - **Verification:** `./gradlew testPlayStoreDebugUnitTest testDirectAppGalleryDebugUnitTest --max-workers=4` (`40/40` playStore PASS, `37/37` directAppGallery PASS, `0` warning); `49/49` file `.kt` `≤ 270L` (trần `280L`).

## In Progress / Blockers
- [ ] **M1-A3 (`R3`):** 2 Android Watch Adapters tách rời (`adapters/xiaomi-android-xms/`, `adapters/huawei-wearengine-android/`) và thay `KotlinStub` → `navi-core.aar` ở Wave 2.

## Contract Change Requests (`CR`)
- None.

## Out-of-Scope Debt Spotted
- **Wave 2 / CI follow-ups (AG-4):** Thay ước lượng quãng đường chuyến trong `buildCompletedRideRecord` bằng odometer từ `navi-core.aar`; chuyển toàn bộ state `NaviShellRoot` sang `ViewModel`; bổ sung instrumented/Robolectric tests cho `SqliteRideJournalRepository` & Compose 200% khi có Android emulator runner trên CI; nối `onSelectOffering` với luồng checkout thật.
