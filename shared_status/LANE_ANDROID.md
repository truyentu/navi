# LANE_ANDROID Status — Wave 1 (Updated: 2026-12-18)

- **Branch / Base:** `lane/mobile-android` (tách từ `contracts-v1.0.0` @ `f7acb7e`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-4` → **PASS (0 violation(s))**
- **R2 Reviews:** `brand-spec-reviewer` (**COMPLIANT**, 0 Critical / 0 Important) & `brand-code-reviewer` (**APPROVED WITH MINOR RECOMMENDATIONS**, 0 Critical / 0 Important)

## Completed Units
- [x] **M1-A1 (`R2` — Compose Thin Shell 2 Flavor, Offline Onboarding & 31/31 Error Catalog):**
  - Dựng Gradle `mobile-android/` (Gradle 8.9, AGP 8.7.3, Kotlin 2.0.21, Compose BOM `2024.10.01`, MapLibre Native `11.12.0`) với 2 flavor `playStore` & `directAppGallery`, nối trực tiếp `sim-mock/navi-mock-core/KotlinStub/`, `contracts/errors/error_catalog.json` và `sim-mock/navi-mock-api/`.
  - **Zero-Blocker Offline Onboarding:** tóm tắt Điều khoản & Chính sách 100% offline + ô tích `Đồng ý chính sách` `≥ 48×48 dp` tách khỏi nút xem tóm tắt, chạy 0 network ở Chế độ Máy bay, không khóa Play Integrity, `verticalScroll` & xếp dọc nút an toàn ở cỡ chữ `200%`.
  - **Ánh xạ 31/31 `error_catalog.json`:** phủ đủ `17/17` `NaviError` + `14` mã platform/billing/watch/OEM/GNSS, 0 chuỗi lỗi thô hay `UPPER_SNAKE_CASE` lọt ra UI.
  - **Vertical Slices:** `NaviApp` (UUID `SharedPreferences`), `MainActivity`/`NaviShellRoot` (`safeDrawingPadding()`, hủy job cũ), `MapRouting` (MapLibre lifecycle an toàn, online→offline fallback `< 200 ms`, `via_points`, giữ `400/ROUTE_NO_PATH` không fallback), `Search` (`normalizeVnQuery`, debounce `320 ms`, LRU 24h thread-safe) + `NavIntentParser` (`ACTION_VIEW` `geo:`/RFC 5870/GMaps URL & `ACTION_SEND`).
  - **Dual-Flavor Billing & StoreCompliance:** `playStore` có `<queries>` GMS/Vending, timeout tải giá `8s` (`BILLING_PLAY_PRICE_TIMEOUT`), nhận diện Non-GMS `1s` (`BILLING_NON_GMS_DEVICE`), `queryProductDetailsAsync`, tách lỗi mạng tạm thời khỏi Non-GMS, Trial 7 ngày Non-IAP, và **0 chuỗi/class thanh toán ngoài** (xác minh cả source lẫn nhị phân `app-playStore-debug.apk`); `directAppGallery` cô lập AppGallery IAP + VietQR trong `src/directAppGallery/`.
  - **Verification Evidence:** `./gradlew testPlayStoreDebugUnitTest testDirectAppGalleryDebugUnitTest --max-workers=4` (`21/21` playStore PASS, `18/18` directAppGallery PASS), `assemblePlayStoreDebug` + `assembleDirectAppGalleryDebug` PASS, toàn bộ 24 `.kt` `≤ 276L` (trần `280L`).

## In Progress / Blockers
- [ ] **M1-A2 (`R2`):** FGS GNSS 3DMA (`NavForegroundService`), `ZaloIncomingClassifier` (`Strict Incoming-Only`), `GmapsMirrorListener` (Opt-In), `OemDiagnosticsWizard`, `WatchDashboard`, `RideJournal`.
- [ ] **M1-A3 (`R3`):** 2 Android Watch Adapters tách rời (`adapters/xiaomi-android-xms/`, `adapters/huawei-wearengine-android/`) và chuyển `KotlinStub` → `navi-core.aar` ở Wave 2.

## Contract Change Requests (`CR`)
- None.

## Out-of-Scope Debt Spotted
- **M1-A2 follow-ups (AG-4):** Chuyển state trong `NaviShellRoot` sang `ViewModel` + lưu trạng thái đồng ý chính sách vào `SharedPreferences`; tách `OfflinePolicyConsentSection` khỏi `OnboardingScreen.kt` (`276L/280L`) khi mở rộng; vẽ polyline lên `MapLibreHost`; nối `onSelectOffering` khi tích hợp luồng checkout thật; thêm instrumented Compose UI test khi có runner Android emulator trên CI.
