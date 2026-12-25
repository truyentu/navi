# LANE_ANDROID Status — Wave 2 (Updated: 2026-12-26)

- **Branch / Base:** `lane/mobile-android` (tách từ `contracts-v1.0.0` @ `f7acb7e` — **Wave 1 COMPLETE**, đã merge vào `main` & gắn `tag wave-1`; Wave 2 chạy trên nền `origin/main` @ `67f15e3`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-4` → **PASS (0 violation(s))**
- **Reviews:** `M1-A1` & `M1-A2` (`R2`) đạt **COMPLIANT / APPROVED**; `M1-A3` (`R3`) qua 2 vòng soát chéo độc lập (`brand-spec-reviewer`: **COMPLIANT**, `brand-code-reviewer`: **APPROVED** — `0` Critical, `0` Important) và đã được **chủ dự án ký duyệt R3** (`2026-12-18`).

## Completed Units
- [x] **M1-A1 (`R2` @ `8f01bbb` — Compose Thin Shell 2 Flavor, Offline Onboarding & 31/31 Error Catalog):**
  - Gradle 2 flavor (`playStore` & `directAppGallery`) nối `KotlinStub`, `error_catalog.json`, `navi-mock-api`; Zero-Blocker Offline Onboarding (`≥ 48×48 dp`, Chính sách 100% offline, Airplane + font `200%`); `31/31` lỗi; MapLibre, Search (`normalizeVnQuery`, debounce `320 ms`, LRU 24h) + `NavIntentParser`; Billing `playStore` (`8s` timeout, `1s` Non-GMS, `<queries>`, `0` chuỗi thanh toán ngoài) vs `directAppGallery` (AppGallery IAP + VietQR).
- [x] **M1-A2 (`R2` @ `7fcc016` — FGS GNSS 3DMA, Zalo/GMaps Listeners An toàn, OEM Wizard, WatchDashboard & RideJournal):**
  - `ZaloIncomingClassifier` + `ZaloCallAlertBridge` + `NaviNotificationListenerService` (Strict Incoming-Only, đủ 2 nút `Nghe + Từ chối`, chặn `"Đang gọi"`/`usesChronometer`, enqueue `0x06` `< 200 ms`).
  - `GmapsMirrorListener` (mặc định TẮT Opt-In, chặn Glanceable Preview), `NavForegroundService` (`location|connectedDevice`, FLP 3DMA + `GPS_PROVIDER` Doppler + Baro/Accel), `OemDiagnosticsWizard` (HyperOS/OneUI/ColorOS/OriginOS/EMUI), `WatchDashboard` & `RideJournal` (SQLite async + GPX `%.6f`).
- [x] **M1-A3 (`R3` — Owner Approved, Wave 1 trên `KotlinStub` hoàn tất):**
  - `adapters/xiaomi-android-xms/` (`:xiaomi-android-xms`, `≤ 296L`/file): `BleV2FallbackAdapter.kt` (`296L`), `XiaomiTxScheduler.kt` (`259L`), `XmsWearableAdapter.kt` (`175L`), `XiaomiAuthKeyFilter.kt` (`146L`), `XiaomiAdapterModels.kt` (`139L`), `AndroidManifest.xml` (`<queries>` `com.xiaomi.wearable` & `com.mi.health`, quyền `BLUETOOTH`/`BLUETOOTH_ADMIN` `maxSdkVersion="30"` + `BLUETOOTH_CONNECT`).
    - Đã vá & gia cố: `gattLifecycleLock` + `connectionEpoch` chống race `checkAutoYieldIdle`/`yieldToCompanionNow` cắt ngang `connectAndAuthenticate` mới; `remainingIdleYieldMs` neo `idleSinceMs` khi null tránh chờ 60s (phần neo lại khi `nowMs` lùi đã gỡ vì gây `D-014`, không đưa trở lại); `failAndDisconnect`, `BLE_LINK_LOST`, `BLE_SESSION_HELD_BY_COMPANION`, `OEM_ASSOCIATED_LAUNCH_DENIED` reset `connected`/`authenticated`; `try/catch` chống rò `isTransferring` & tránh nhân đôi lỗi sync NACK+Failure; bảo toàn FIFO P0 khi Force-Unlock `800ms`; `onAckReceived(false)` dừng drain; `XiaomiAuthKeyFilter` chặn false-positive banner/ngày (`***2026-12-18***`, đường phân cách, `access/refresh/service/device_token`).
  - `adapters/huawei-wearengine-android/` (`:huawei-wearengine-android`, `≤ 290L`/file): `WearEngineAdapter.kt` (`290L`), `SingleInFlightQueue.kt` (`153L`), `HuaweiAdapterModels.kt` (`81L`), `HuaweiWireCodec.kt` (`70L`), `AndroidManifest.xml` (`<queries>` `com.huawei.health`, quyền `BLUETOOTH`/`BLUETOOTH_ADMIN` `maxSdkVersion="30"` + `BLUETOOTH_CONNECT`).
    - Đã vá & gia cố: `SingleInFlightQueue.enqueueOrBegin` nguyên tử chống `BLE_QUEUE_FULL` kẹt 8 gói P0 khi Force-Unlock `1500ms`; `lifecycleLock` tuần tự hóa `connect`/`releaseConnection`; `SDK 7`/`SDK 5` xóa cả `connectedDevice = null` lẫn `receiverRegistered = false` & dừng async drain; chốt `updatingStuckLatched` riêng không bị lỗi Base64 ghi đè; `try/catch` chống rò `isTransferring` & không nhân đôi lỗi sync; encode Base64 1 lần/frame, chặn Base64 khoảng trắng & kiểm trần 1 KB cho `RAW_BINARY`.
  - Tích hợp `mobile-android/app/` (`≤ 278L`/file): `WatchTransportCoordinator.kt` (`278L`), `NaviShellRoot.kt` (`273L`), `WatchDashboardController.kt` (`260L`), `WatchTransportState.kt` (`246L`), `MapRoutingController.kt` (`233L`), `NavForegroundService.kt` (`190L`), `WatchTransportBindings.kt` (`186L`), `ZaloIncomingClassifier.kt` (`175L`), `NaviCoreGateway.kt` (`153L`), `WatchAutoYieldTimer.kt` (`143L`), `NaviShellTabs.kt` (`141L`), `NaviApp.kt` (`99L`), `AndroidManifest.xml`.
    - Đã vá & gia cố: `WatchAutoYieldTimer` cấp app `30s` có thể hủy (`0` gói khi IDLE); `StopNav (0x05/8)` dùng `stopTripIfMatches` nguyên tử, bỏ race `LaunchedEffect(watchConnState)` xóa nhầm `RideRecord`, đọc `app.gnssBridge.state` sống & chặn `NavForegroundService` chạy mồ côi khi chuyến đã dừng; đồng hồ monotonic `SystemClock.elapsedRealtime()`; `ZaloCallAlertBridge` dùng `pushIncomingCallIfNavigating` nguyên tử chống rò `0x06` khi race với `stopTrip()` & dọn `activeRinging` lúc IDLE; `executeHuaweiForegroundPing` gọi `connectWithReceiver()` khi `connectedDevice == null || !isReceiverRegistered()`; cô lập lỗi async theo vendor đang chọn, bảo toàn `connected` của Huawei khi `authenticateXiaomiBleV2` fail & không drop gói `P0` khi `bleV2Adapter.tick()` mất link; `collectAsStateWithLifecycle()`.
  - **Verification:**
    - Unit + negative + concurrency + regression + audit + soak tests (có chèn xen kẽ inbound RX, chạy `--rerun` từng task): **153/153 PASS** (`:xiaomi-android-xms` `21/21`, `:huawei-wearengine-android` `17/17`, `:app:testPlayStoreDebugUnitTest` `59/59`, `:app:testDirectAppGalleryDebugUnitTest` `56/56`, `0` fail, `0` skipped).
    - Dual-flavor APK build: `:app:assemblePlayStoreDebug` (`app-playStore-debug.apk`, `52.46 MB`) & `:app:assembleDirectAppGalleryDebug` (`app-directAppGallery-debug.apk`, `51.71 MB`) → **BUILD SUCCESSFUL**.
    - Binary & manifest scan: `app-playStore-debug.apk` có **`0` chuỗi thanh toán ngoài** (UTF-8 & UTF-16LE trên `.dex/.arsc/.xml/.json`, đối chứng dương `app-directAppGallery-debug.apk` phát hiện đúng `vietqr`/`chuyển khoản`); `aapt2 dump xmltree` xác nhận `<queries>` đủ `com.xiaomi.wearable`, `com.mi.health`, `com.huawei.health` và đủ quyền `BLUETOOTH`/`BLUETOOTH_ADMIN` (`maxSdkVersion=30`) + `BLUETOOTH_CONNECT` ở cả 2 APK.
    - Governance gate: `python scripts/gate_local.py --strict --lane=AG-4` → **PASS (`0` violation(s))**.

- [ ] **W2-A1 (b) — Device-Fix `D-014` (`R2`), code xong, chờ `android-build.yml` xanh `2/2` job trên Linux:**
  - **Nguyên nhân:** `WatchAutoYieldTimer` đọc clock cũ hơn luồng foreground, và `BleV2FallbackAdapter` ghi đè lùi `idleSinceMs` theo giá trị đó nên nhả phiên BLE trước 30s.
  - **Sửa:** `remainingIdleYieldMs` và `checkAutoYieldIdle` giữ nguyên mốc idle khi `nowMs < idleSinceMs`. Tiêm `clockMs`/`autoYieldScope` giả cho đủ 11 điểm tạo coordinator trong 4 file `WatchTransport{EdgeCases,Soak,Coordinator,Regression}Test.kt`, thêm 1 test hồi quy.
  - **Bằng chứng (`2026-12-26`, Windows, `KotlinStub`):** `155/155` PASS (`21` Xiaomi, `17` Huawei, `60` playStore, `57` directAppGallery, `0` skipped). Test hồi quy `staleTimerReadAfterTripEndCannotYieldBeforeTheOriginalDeadline` FAIL khi chạy với adapter cũ, PASS với adapter mới. `gate_local --strict --lane=AG-4` PASS.
  - **Soát chéo:** 2 reviewer độc lập theo vai spec (**COMPLIANT**) và code (**APPROVED**), `0` Critical. Máy này không cài agent `brand-spec-reviewer`/`brand-code-reviewer` nên dùng agent thường với cùng vai.
  - **Ngoại lệ cần `AG-0` biết:** 7 file code/test, vượt trần `2–5 files`. `D-014` chỉ định 5 file; 2 test adapter phải sửa theo vì đang khẳng định hành vi lỗi cũ.

## In Progress / Blockers
- **W2-A1 (a):** Refactor `NaviShellViewModel` chưa bắt đầu.
- **Wave 2 (`M1-G1.3`):** Chưa thay `KotlinStub` → `navi-core.aar` (đúng kế hoạch Wave 2).

## Contract Change Requests (`CR`)
- None.

## Out-of-Scope Debt Spotted
- **Kênh BLE V2 Xiaomi, sửa trước khi gắn GATT thật (`PoC-H1`)** — có sẵn từ Wave 1, phát hiện khi soát `D-014`; chưa ảnh hưởng vì `authenticateXiaomiBleV2` chưa có nơi gọi trong production và `AndroidBleV2GattClient` còn là stub:
  - `WatchTransportCoordinator.kt:93,109`: `nowMs` đọc trước handshake rồi dùng làm mốc idle, handshake 5s thì nhả phiên sau 25s. Hướng sửa: đọc lại clock sau khi xác thực xong.
  - `WatchTransportCoordinator.kt:144→157→219`: chuyến dừng giữa lúc `pumpTxOnce` đang chạy thì `setSessionActive(true)` bật lại phiên, link bị giữ tới lần sync/pump kế tiếp. Hướng sửa: kiểm lại snapshot sau khi bật phiên.
  - `WatchTransportCoordinator.kt:230-240`: xác thực lại chen ngang lúc auto-yield thì timer mới bị hủy và UI báo mất kết nối sai. Hướng sửa: bỏ qua khi epoch đã đổi.
  - `WatchAutoYieldTimer.kt:31`: `delay` không chạy khi CPU ngủ sâu nên có thể giữ link quá 30s thực. Chưa đo trên máy thật.
- **Wave 2 / CI follow-ups (AG-4):** Thay ước lượng quãng đường chuyến trong `buildCompletedRideRecord` bằng odometer từ `navi-core.aar`; chuyển toàn bộ state `NaviShellRoot` sang `ViewModel`; bổ sung instrumented/Robolectric tests cho `NavForegroundService`, `SqliteRideJournalRepository` & Compose `200%` khi có emulator CI; nối `onSelectOffering` với checkout thật; gắn SDK binary thật của `xms-wearable` & `Huawei WearEngine` khi bench phần cứng `PoC-H1`/`PoC-H2`.
