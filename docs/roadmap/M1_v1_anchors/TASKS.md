# M1 (Wave 1–2) — Danh sách Tác vụ Chi tiết (`TASKS.md`)

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Chế độ:** 5 Worker Song song (`AG-1..AG-5`) + `AG-0` Integrator • **Quy tắc:** TDD (test fail trước, code tối thiểu sau), chỉ đánh dấu `[x]` khi có bằng chứng lệnh PASS thật; báo cáo tiến độ tại `shared_status/LANE_<X>.md`.

---

## Wave 1 — Phát triển Song song trên `contracts-v1.0.0` & `sim-mock/`

### `AG-1` (`lane/backend` • `M09` — Backend & VN Data)
- [x] **M1-B1.1 (`R3`):** Viết failing contract tests `backend/tests/test_routing_contract.py` phủ `POST /v1/route` (`200`, `400/ROUTE_NO_PATH`, `429`, `503`), Anti-ZigZag & 3-Tier Anti-442 *(MERGED vào `main` Nút #1 DAG @ `1c2a197`)*.
- [x] **M1-B1.2 (`R3`):** Implement `backend/routing/{app.py,valhalla_client.py,anti_zigzag.py,anti_442.py}` (`≤ 300L`) tái sử dụng bản vá `Valhalla-VN 3.9.2` từ `M0-U2`; dựng `backend/docker/docker-compose.yml` *(MERGED vào `main`, `CR-B1-01/02` theo `ADR-006`)*.
- [x] **M1-B1.3 (`R3`):** Chạy 50 tuyến VN (`0` `442`, `0` lọt cao tốc) + `pytest backend/tests/test_routing_contract.py -v` (`13/13`) + `gate_local --strict --lane=AG-1` + R3 review & chủ dự án duyệt *(MERGED vào `main`)*.
- [x] **M1-B2.1 (`R2`):** Viết failing tests `backend/tests/test_search_and_ratelimit.py` (`đ→d`, hẻm nhiều xuyệt, `include_legacy_63`, rate-limit CGNAT-safe theo `X-Device-Token`) *(MERGED vào `main`)*.
- [x] **M1-B2.2 (`R2`):** Implement `backend/search/{meili_client.py,vn_normalizer.py,router.py}`, `backend/api/rate_limit.py`, `backend/tiles/martin.yaml`; xác nhận `P95 = 24.8 ms < 120 ms` & `0` lưu geocoding Google Maps *(MERGED vào `main`)*.
- [x] **M1-B3.1 (`R2`):** Viết `backend/db/schema.sql` (`76L ≤ 200L`) & implement 7 endpoint còn lại của `openapi-v1.yaml` (`/v1/packs/manifest`, `/v1/auth/{trial,refresh}`, `/v1/entitlements`, `/v1/pins`, `/v1/speedcams/delta`, `/v1/config/device-overrides` ký Ed25519) *(MERGED vào `main`)*.
- [x] **M1-B3.2 (`R2`):** Chạy `pytest backend/tests/ -v` (**29/29 PASS**, 9/9 endpoint) + `gate_local --strict --lane=AG-0` (**9/9 PASS**) → **MERGED Nút #1 DAG vào `main`**.

### `AG-2` (`lane/core-rust` • `M02..M08` + `profiles/` — Shared Rust Core)
- [x] **M1-C1.1 (`R3`):** Tạo `core-rust/{Cargo.toml,deny.toml}` (cấm AGPL/GPL) và 3 file bất biến `profiles/xiaomi/{band9.json,band9pro.json}`, `profiles/huawei/fit5.json` hợp lệ 100% `contracts/profiles/device_profile.schema.json` *(R3 APPROVED @ `origin/lane/core-rust` `5452254..43ad4a6`, chờ merge DAG)*.
- [x] **M1-C1.2 (`R3`):** Viết failing tests đọc toàn bộ `contracts/uwp-nav-v1/fixtures/{valid,invalid}/*.bin` (7 valid, 9 invalid) → implement `core-rust/uwp-codec-scheduler/` (CRC-8, `0x01..0x06`, 3-Tier Latest-Only TX, Haptic Matrix cooldown `≥ 15s`, Zero-Spam Idle Silence) *(R3 APPROVED @ `6470a35`)*.
- [x] **M1-C2.1 (`R3`):** Viết failing unit/property tests cho Pure RAM Trip FSM (`Detach ≠ End Trip`, `trip_id` fencing, Arrival Hysteresis `< 25m` `≥ 3s` `< 5 km/h`), Online→Offline fallback `< 200 ms`, ZUPT bất biến góc xoay, R-Tree `< 500 KB` & `check_route_regulations` (`P.131b/c` + khung giờ cấm) *(R3 APPROVED @ `f31d41d`)*.
- [x] **M1-C2.2 (`R3`):** Implement `core-rust/{nav-engine,gnss-fusion,speedcam-engine}/` (`≤ 400L`/file), gồm `parse_share_link` (`/maps/dir/...`) & `normalize_vn_query` (`đ→d`), không chứa `if model == "..."` *(R3 APPROVED @ `cf0517c..f31d41d`, `29/29` test + `15/15` replay PASS, chờ merge DAG)*.
- [x] **M1-C3.1 (`R3`):** Implement `core-rust/map-packer/` (Douglas-Peucker Int8 `0x03` `200–600 B`, Partial Viewport PNG 4–16 màu `0x04` `≤ 2,5 KB`, Long-Straight Freeze `> 800m`) *(R3 APPROVED @ `origin/lane/core-rust` `a9a1995`, chờ `M1-C4` & merge DAG)*.
- [x] **M1-C3.2 (`R3`):** Viết failing vector tests & implement `core-rust/ble-v2-cleanroom/` (100% clean-room: SPP v2, HKDF, Step-2 local `HMAC-SHA256 < 1 ms`, `Least-Privilege app_capability` cấm `0xFFFFFFFF`, AES-CCM/CTR, `Auto-Yield BLE 30s`, MASS install/uninstall) *(R3 APPROVED @ `a9a1995`, `48/48` cargo test + `AG-0` audit PASS)*.
- [ ] **M1-C4.1 (`R2`):** Implement `core-rust/uniffi-sdk-producer/` khớp 100% `contracts/uniffi/navi_core.udl` (4 fn + 24 method + 17 `NaviError`), tạo `core-rust/scripts/package_sdk.py` & xuất `core-rust/CORE_SDK_SHA256.txt`.
- [ ] **M1-C4.2 (`R3`):** Chạy `cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4`, `cargo deny --manifest-path core-rust/Cargo.toml check licenses`, `python scripts/gate_local.py --strict --lane=AG-2`, R3 review & cập nhật `shared_status/LANE_CORE.md` → mở PR Wave 1.

### `AG-3` (`lane/mobile-ios` • `M10` — Thin SwiftUI Shell & iOS Adapters)
- [x] **M1-I1.1 (`R2`):** Dựng dự án `mobile-ios/` dùng `sim-mock/navi-mock-core/SwiftStub/` & `sim-mock/navi-mock-api/`; viết UI/unit tests cho `Zero-Blocker Offline Onboarding` (`44×44 pt`, Airplane Mode + cỡ chữ `200%`) và ánh xạ 31/31 mã `contracts/errors/error_catalog.json` *(R2 PASS @ `51fc8a1`, `macos-15` `#50310981646`)*.
- [x] **M1-I1.2 (`R2`):** Implement Vertical Feature Slices `Onboarding`, `MapRouting` (`MapLibre Native`, tắt `1.1×` lag), `Search` (debounce `300–350 ms`, LRU 24h), `ShareExtension` + Clipboard parser *(R2 PASS @ `51fc8a1`)*.
- [x] **M1-I2.1 (`R2`):** Implement `CLServiceSession` + `CLLocationUpdate.liveUpdates(.automotiveNavigation)` + `CLBackgroundActivitySession` + `CMAltimeter`/`CMMotionManager`, Dynamic Island Live Activity & TTS tiếng Việt *(R2 PASS @ `503f92b`, `macos-15` `#50320536857` `31/31` XCTest)*.
- [x] **M1-I2.2 (`R2`):** Implement `WatchDashboard` + Live Watch Preview (`Tùy chỉnh Chữ & Màu` trong `clamp()`, 4 chế độ Sleep/`Auto Eco`, Haptic Matrix), `RideJournal` SQLite + GPX, Non-IAP 7 ngày Trial + Apple IAP + `3.1.3(b)` sync (`SKError.paymentNotAllowed`-safe, **0 chuỗi chuyển khoản**) *(R2 PASS @ `503f92b`)*.
- [ ] **M1-I3.1 (`R3`):** Implement 2 adapter tách rời `adapters/xiaomi-ios-blev2/` (`CoreBluetooth 0xFE95`, State Restoration, `UIDocumentPicker` copy đủ `manifest.sqlite + -wal + -shm`, Auto-Yield, `.rpk` offline) và `adapters/huawei-wearengine-ios/` (`WESErrorCode = 9`, cảnh báo nền RAM 4–6 GB).
- [ ] **M1-I3.2 (`R2`):** Xác nhận `gate_local --strict --lane=AG-3` PASS (`StoreComplianceGate` + `CrossVendorIsolationGate`), cập nhật `shared_status/LANE_IOS.md` → mở PR Wave 1.

### `AG-4` (`lane/mobile-android` • `M11` — Thin Compose Shell & Android Adapters)
- [x] **M1-A1.1 (`R2`):** Dựng Gradle project `mobile-android/` với 2 flavor `playStore` & `directAppGallery` dùng `sim-mock/navi-mock-core/KotlinStub/` & `sim-mock/navi-mock-api/`; viết tests Onboarding (`48×48 dp`, Airplane + font `200%`) & 31/31 `error_catalog.json` *(R2 PASS @ `8f01bbb`)*.
- [x] **M1-A1.2 (`R2`):** Implement Compose Vertical Feature Slices (`Onboarding`, `MapRouting` MapLibre, `Search`, `ACTION_VIEW` `geo:`/Share Intent, Play Billing `8s` timeout + Non-GMS detect `1s` trong `playStore` vs AppGallery/VietQR trong `directAppGallery`) *(R2 PASS @ `8f01bbb`)*.
- [x] **M1-A2.1 (`R2`):** Viết failing unit tests & implement `ZaloIncomingClassifier` (bắt buộc đủ 2 nút `Nghe + Từ chối`, chặn `"Đang gọi"` & `usesChronometer == true`) và `GmapsMirrorListener` (mặc định TẮT, chặn Glanceable Preview) *(R2 PASS @ `7fcc016`)*.
- [x] **M1-A2.2 (`R2`):** Implement `NavForegroundService` (`location|connectedDevice`, FLP 3DMA + `GPS_PROVIDER` Doppler + Baro/Accel), `OemDiagnosticsWizard` (HyperOS/OneUI/ColorOS/OriginOS/EMUI), `WatchDashboard` & `RideJournal` *(R2 PASS @ `7fcc016`, `40/40` + `37/37` test)*.
- [ ] **M1-A3.1 (`R3`):** Implement 2 adapter tách rời `adapters/xiaomi-android-xms/` (`xms-wearable` + BLE V2/SPP fallback, `<queries>` đủ `com.xiaomi.wearable` & `com.mi.health`, Pre-Flight retry `1s→2s→4s`) và `adapters/huawei-wearengine-android/` (1-in-flight `isTransferring`).
- [ ] **M1-A3.2 (`R2`):** Trong `mobile-android/`: `./gradlew testPlayStoreDebugUnitTest --max-workers=4`; tại repo root: `python scripts/gate_local.py --strict --lane=AG-4`, cập nhật `shared_status/LANE_ANDROID.md` → mở PR Wave 1.

### `AG-5` (`lane/watches-v1` • `M12`, `M13`, `M15` — 3 Anchor Watches `v1.0`)
- [x] **M1-W1.1 (`R3`):** Khởi tạo `watches/xiaomi-vela/` (`quickapp.config.js` dùng `conditional-compilation-webpack-plugin` + `cross-env` + `--enable-jsc`), xuất tạm `node contracts/design-tokens/build-assets.mjs --out-dir debug_output/design-tokens` rồi chỉ chép `tokens_es5.js`, `icons-svg/`, `asset_manifest.json` vào `watches/xiaomi-vela/shared/generated/` (không đưa `.ets`/`.mc` `M14` vào `M12`); tạo manifest `capsule` (`designWidth: 192`) & `band-pro` (`designWidth: 336`, `deviceTypeList: ["watch"]`, `hapjs.permission.DEVICE_INFO`) *(R3 APPROVED @ `origin/lane/watches-v1` `b0af34c`, chờ merge DAG)*.
- [x] **M1-W1.2 (`R3`):** Implement `shared/` Vela (`Vela Safe-Boot < 50 ms`, 0 PNG trong `onInit`, double-buffer `m0/m1.png`, decoder `0x01..0x06`, MCU countdown 4–5 Hz, Watchdog `5s/10s`, Anti-Black-Screen `> 5s`, 4 Style, xoay `0°/90°/180°/270°`, `0x06 CallAlert` banner `35–40%`, `Auto Eco` pill, 3 nút đáy, 1 dòng Âm lịch Idle) *(R3 APPROVED @ `b0af34c`)*.
- [x] **M1-W1.3 (`R3`):** Chạy test tương tác với `sim-mock/navi-mock-phone/mock_phone.py` + build 2 gói `capsule.rpk` & `band-pro.rpk` + kiểm `WatchSafetyTokenScanGate` (`0` lỗi) *(R3 APPROVED @ `b0af34c`, `29/29` test + `CR-AG5-001` đóng @ `d6dedef`)*.
- [x] **M1-W2.1 (`R2`):** Implement `watches/huawei-shared-core/` (`M15`, 0 SDK import: UWP decoder, Pure RAM FSM, countdown, Safe-Area `408×480`/`466×466`, haptic, Âm lịch) + `scripts/emit-dual.mjs` kiểm `acorn --ecma5` PASS 100% *(R2 PASS @ `ec59b03`, `18/18` test + CI `50321513040`)*.
- [ ] **M1-W3.1 (`R3`):** Implement `watches/huawei-lite-js/` (`M13`, DevEco 3.1 `apiVersion.compatible: 6`, `entry-rect` `"408*480"` + khung `entry-round` `"466*466"`, dùng chung `tokens_es5.js`/SVG đã lọc từ `debug_output/design-tokens` không chứa `.ets`/`.mc`, `Non-Blocking Safe-Boot < 50 ms`, `setTimeout(..., 200)` đăng ký `P2pClient`, Vector `<canvas>` 1 Hz `< 20 KB` RAM, mọi JS `< 48 KB`).
- [ ] **M1-W3.2 (`R3`):** Ký `watches/WATCH_ARTIFACTS_SHA256.txt`, PASS `gate_local --strict --lane=AG-5`, R3 review & cập nhật `shared_status/LANE_WATCHES.md` → mở PR Wave 1.

---

## Wave 2 — Hợp nhất DAG (`AG-0`), Chuyển Sang SDK Thật & Bench Phần cứng `PoC-H1/H2`

- [x] **M1-G1.1 (`R2` • `AG-0`):** Thêm `.github/workflows/ios-build.yml` (`macos-15`, `dc5fa48`, Run `50296321908` PASS → đóng `D-006`); đóng `CR-AG5-001` (`d6dedef`, Run `50314337114` PASS); ban hành [ADR-006](../../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md) chốt giữ đóng băng `contracts-v1.0.0` suốt Wave 1 (`CR-B1-01/02/B3-01` → `D-009`), dựng [DISPATCH.md](../../lanes/DISPATCH.md) + runbook Wave 2, & ghi nhận duyệt checkpoint R3 (`M1-B1`, `M1-C1..C3`, `M1-W1`).
- [ ] **M1-G1.2 (`R2` • `AG-0`):** Merge Wave 1 PR theo đúng thứ tự DAG: **`[x] lane/backend` (Nút #1 MERGED)** → `lane/core-rust` (`CORE_SDK_SHA256.txt`) → `lane/watches-v1` (`WATCH_ARTIFACTS_SHA256.txt`) → `lane/mobile-ios` & `lane/mobile-android`; tag `wave-1` để 5 worktree `git rebase wave-1`.
- [ ] **M1-G1.3 (`R2` • `AG-3` + `AG-4`):** Thay `SwiftStub`/`KotlinStub` bằng `NaviCore.xcframework` & `navi-core.aar` khớp `CORE_SDK_SHA256.txt`, xác nhận E2E kết nối Backend & 3 Watch Anchor thật.
- [ ] **M1-G2.1 (`R3` • `AG-0` + `AG-2` + `AG-5`):** Thực thi **PoC-H1** trên `Xiaomi Smart Band 9` + `Band 9 Pro` (sideload/gỡ `.rpk` offline, 4h Soak Test `14.400` nhịp, `0` OOM/reboot, `0` `Xiaomi SmartHub`, `30s` `Auto-Yield BLE`, xác minh Non-Root Android `authKey` UX → đóng `D-001`).
- [ ] **M1-G2.2 (`R3` • `AG-0` + `AG-3` + `AG-5`):** Thực thi **PoC-H2** trên `Huawei Watch Fit 5` (`Non-Blocking Safe-Boot < 50 ms`, `0` Error 30/40/47, 60p `1–2 msg/s` `0` OOM trên iPhone RAM 4–6 GB + Android, xác nhận hồ sơ Huawei Enterprise → đóng `D-002`).
- [ ] **M1-G2.3 (`R3` • `AG-0`):** Kiểm đạt 100% [ACCEPTANCE.md](ACCEPTANCE.md) (`G1-1..G1-8`), lưu log `docs/plans/m1-poc-h1-h2-report.md`, cập nhật `CURRENT_STATE.md`/`DEBT.md` → chủ dự án duyệt gắn tag `m1-v1-anchors`!
