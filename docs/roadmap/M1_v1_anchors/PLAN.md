# M1 (Wave 1–2) — 3 Anchor Models `v1.0` & Full 6-Pillar Implementation Plan

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Nền hợp đồng:** `contracts-v1.0.0` ([CONTRACTS_SHA256.txt](../../../contracts/CONTRACTS_SHA256.txt))

> **For agentic workers:** REQUIRED SUB-SKILL: Use `brand-dev-kit:executing-plans` (5 worker `AG-1..AG-5` chạy song song trên 5 `git worktree` từ tag `contracts-v1.0.0`; `AG-0` điều phối merge DAG & nghiệm thu phần cứng `PoC-H1/H2`). Theo dõi checkbox (`- [ ]`) tại [TASKS.md](TASKS.md) và tiêu chí qua mốc tại [ACCEPTANCE.md](ACCEPTANCE.md).

**Goal:** Triển khai đầy đủ 6 trụ cột tính năng (Backend VN, Shared Rust Core `UniFFI`, Thin Native iOS/Android & RTOS Watch Apps) căn cứ tuyệt đối trên `contracts-v1.0.0` và hoàn tất nghiệm thu thực tế trên **3 đồng hồ Anchor Đợt 1 (`Xiaomi Smart Band 9`, `Xiaomi Smart Band 9 Pro`, `Huawei Watch Fit 5`)** kèm đóng `PoC-H1` (`D-001`), `PoC-H2` (`D-002`) và CI `macos-15` (`D-006`).

**Architecture:** Chạy 2 sóng đồng bộ trên 6 `git worktree` không chồng lấn ghi (`Zero-Overlap Write Scope`). Ở **Wave 1**, 5 worker `AG-1..AG-5` phát triển độc lập ngay ngày 1 bằng 3 bộ `sim-mock/` (`navi-mock-phone`, `navi-mock-core`, `navi-mock-api`) và 23 file `contracts/` đóng băng. Ở **Wave 2**, `AG-0` merge theo đúng thứ tự DAG (`lane/backend → lane/core-rust → lane/watches-v1 → lane/mobile-ios & lane/mobile-android`), thay stub bằng `NaviCore.xcframework` / `navi-core.aar` có băm `CORE_SDK_SHA256.txt`, rồi chạy E2E 5 Golden Traces và bench phần cứng thật.

**Tech Stack:** Rust (`Ferrostar v0.61`, `UniFFI`, `cargo-deny`, `valhalla-mobile`), SwiftUI + `MapLibre Native` + `CoreBluetooth` + `WearEngine iOS`, Jetpack Compose + `MapLibre Native` + `FLP 3DMA` + `xms-wearable` + `WearEngine Android`, Xiaomi Vela QuickApp (`conditional-compilation-webpack-plugin`, `--enable-jsc`), TypeScript → ES5.1 (`acorn --ecma5`) + DevEco 3.1 FA Model (`compatible: 6`), Docker (`Valhalla-VN 3.9.2`, `Meilisearch CE v1.60.2`, `maplibre/martin`), FastAPI/Python, GitHub Actions (`ubuntu-latest`, `macos-15`).

---

## Phạm vi Mốc `M1 / Wave 1–2` (`Scope IN / Scope OUT`)
- **Scope IN:**
  - `M09` (`AG-1`): 9/9 endpoint `contracts/api/openapi-v1.yaml` (Routing `Valhalla-VN`, Search `Meilisearch CE`, Martin tiles, Manifest 34 tỉnh, Trial 7 ngày Non-IAP, Refresh Token, Entitlements `3.1.3(b)`, Personal Pins, SpeedCam Delta, Device Overrides Ed25519) + CGNAT-safe rate-limit theo `X-Device-Token`.
  - `M02..M08` + `profiles/` (`AG-2`): Toàn bộ Rust Core khớp `contracts/uniffi/navi_core.udl`, `contracts/uwp-nav-v1/schema.json`, 3 Anchor JSON (`xiaomi.band9`, `xiaomi.band9pro`, `huawei.watch_fit5`) khớp `device_profile.schema.json`, Clean-Room BLE V2, xuất `NaviCore.xcframework` + `navi-core.aar` + `CORE_SDK_SHA256.txt`.
  - `M10` (`AG-3`) & `M11` (`AG-4`): Full 6 trụ cột trên SwiftUI & Jetpack Compose (2 flavor Android `playStore` / `directAppGallery`), Onboarding offline (`44×44 pt` / `48×48 dp`, Airplane + font `200%`), 31/31 `error_catalog.json`, Zalo `Strict Incoming-Only`, GMaps Opt-In Mirror, OEM Diagnostics Wizard, 4 adapter tách rời cấm import chéo.
  - `M12`, `M13`, `M15` (`AG-5`): Xiaomi Vela single-codebase (`capsule.rpk` + `band-pro.rpk`), Huawei Zero-SDK Shared Core (`M15` → ES5.1) + DevEco 3.1 `entry-rect` (`408*480`) & khung `entry-round` (`466*466`), `WATCH_ARTIFACTS_SHA256.txt`.
  - `AG-0`: CI `.github/workflows/ios-build.yml` (`macos-15`, `D-006`), xử lý `CR` hợp đồng (nếu có qua ADR mới), merge DAG, nghiệm thu **PoC-H1** (`D-001`) & **PoC-H2** (`D-002`).
- **Scope OUT:**
  - **KHÔNG** port 18 mẫu `v1.0` còn lại (`Band 10/11`, `Watch S4/S5`, `RW 6`, `GT 4–7`, `Fit 3–4`) — thực hiện tại `M2`.
  - **KHÔNG** viết mã `M14` (`watches/amazfit-zeppos/`, `garmin-monkeyc/`, `huawei-next-arkts/`, `wearos-kotlin/`, `adapters/{amazfit,garmin,wearos}*`) — thực hiện tại `M3/M4`.
  - **KHÔNG** build `Planetiler` PMTiles hay hợp nhất Overture Places (`D-007`/`D-008` thuộc `M2`).
  - Worker **CẤM** tự sửa `contracts/`, `CURRENT_STATE.md`, `DEBT.md` hoặc file ngoài `Write Scope`.

---

## Phân rã Unit Thực thi Theo 6 Lane (Wave 1 → Wave 2)

### Lane `AG-1` (`lane/backend` • `M09` — Backend & VN Data)
- **Unit `M1-B1` (`Risk: R3`): Routing API `POST /v1/route` bọc `Valhalla-VN 3.9.2`**
  - **Scope OUT:** Không viết mã `UWP-NAV`, không thay đổi `scripts/poc_d1/`.
  - **Files (`≤ 300L`/file):** `backend/README.md`, `backend/routing/{app.py,valhalla_client.py,anti_zigzag.py,anti_442.py}`, `backend/docker/docker-compose.yml`, tests `backend/tests/test_routing_contract.py`.
  - **Contracts:** `contracts/api/openapi-v1.yaml` (`/v1/route`, `RouteRequest`, `RouteResponse`, `NoPath400`, `RateLimited429`, `Unavailable503`), `contracts/errors/error_catalog.json`.
  - **Verify:** `pytest backend/tests/test_routing_contract.py -v` + `python scripts/poc_d1/run_poc_d1.py --routes-url http://127.0.0.1:8002 --route-mode patched-vn` (`0` `442`, `0` lọt cao tốc) + `python scripts/gate_local.py --strict --lane=AG-1`.
- **Unit `M1-B2` (`Risk: R2`): Search `GET /v1/search`, Martin Vector Tiles & CGNAT-Safe Rate Limit**
  - **Scope OUT:** Không lưu/cache geocoding Google Maps (TOS); chưa chạy ETL Overture (`D-008`).
  - **Files (`≤ 300L`/file):** `backend/search/{meili_client.py,vn_normalizer.py,router.py}`, `backend/tiles/martin.yaml`, `backend/api/rate_limit.py` (keyed by `X-Device-Token`, cấm ban IPv4), tests `backend/tests/test_search_and_ratelimit.py`.
  - **Contracts:** `openapi-v1.yaml` (`/v1/search`, `SearchResponse`, `deviceToken` header).
  - **Verify:** `pytest backend/tests/test_search_and_ratelimit.py -v` (`đ→d`, hẻm nhiều xuyệt, `include_legacy_63`, `P95 < 120 ms`).
- **Unit `M1-B3` (`Risk: R2`): Packs Manifest, Auth/Trial Non-IAP, Entitlements & Signed Deltas**
  - **Scope OUT:** Không khóa Trial bằng Google Play Integrity; DB schema `≤ 200L`/file.
  - **Files:** `backend/api/{auth_router.py,entitlements_router.py,packs_router.py,community_router.py,signing.py}` (`≤ 300L`), `backend/db/schema.sql` (`≤ 200L`), tests `backend/tests/test_api_contracts.py`.
  - **Contracts:** Đủ 7 endpoint còn lại (`/v1/packs/manifest`, `/v1/auth/trial`, `/v1/auth/refresh`, `/v1/entitlements`, `/v1/pins`, `/v1/speedcams/delta`, `/v1/config/device-overrides`).
  - **Verify:** `pytest backend/tests/ -v` (9/9 endpoint khớp `openapi-v1.yaml`) + `python scripts/gate_local.py --strict --lane=AG-1`.

### Lane `AG-2` (`lane/core-rust` • `M02..M08` + `profiles/` — Shared Rust Core)
- **Unit `M1-C1` (`Risk: R3`): Cargo Workspace, `cargo-deny`, `M05 uwp-codec-scheduler` & 3 Anchor `profiles/`**
  - **Scope OUT:** Cấm `if model == "..."`; cấm crate AGPL/GPL; cấm gọi BLE/OS API.
  - **Files (`≤ 400L` Rust):** `core-rust/{Cargo.toml,deny.toml}`, `core-rust/uwp-codec-scheduler/src/{lib.rs,codec.rs,scheduler.rs,haptic.rs,profile.rs}`, `profiles/xiaomi/{band9.json,band9pro.json}`, `profiles/huawei/fit5.json`.
  - **Contracts:** `contracts/uwp-nav-v1/{schema.json,fixtures/{valid,invalid}/*.bin}`, `contracts/profiles/device_profile.schema.json`.
  - **Verify:** `cargo test --manifest-path core-rust/Cargo.toml -p uwp-codec-scheduler -j 4` (7/7 valid & 9/9 invalid `.bin` PASS) + `cargo deny --manifest-path core-rust/Cargo.toml check licenses`.
- **Unit `M1-C2` (`Risk: R3`): `M02 nav-engine`, `M03 gnss-fusion` & `M04 speedcam-engine`**
  - **Scope OUT:** Không gọi mạng trực tiếp ngoài `RouteProvider` trait; không persist trạng thái `Arrived` qua khởi động lại.
  - **Files (`≤ 400L`/file):** `core-rust/nav-engine/src/{lib.rs,trip_fsm.rs,ranker.rs,fallback.rs,share_link.rs}`, `core-rust/gnss-fusion/src/{lib.rs,zupt.rs,baro.rs}`, `core-rust/speedcam-engine/src/{lib.rs,rtree.rs,regulations.rs}`.
  - **Contracts:** `navi_core.udl` (`plan_route`, `start_trip`, `stop_trip`, `start_free_ride`, `push_sensor_sample`, `add_personal_pin`, `check_route_regulations`, `parse_share_link`, `normalize_vn_query`).
  - **Verify:** `cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4` (Online→Offline fallback `< 200 ms`, ZUPT bất biến góc xoay, chẵn/lẻ `P.131b/c` `0 ms`, `Detach ≠ End Trip`).
- **Unit `M1-C3` (`Risk: R3`): `M06 map-packer` & `M07 ble-v2-cleanroom` (100% Clean-Room)**
  - **Scope OUT:** 0% mã copy AGPL/GPL/NONE; cấm `app_capability = 0xFFFFFFFF`; cấm CoreBluetooth/GATT calls.
  - **Files (`≤ 400L`/file):** `core-rust/map-packer/src/{lib.rs,vector.rs,bitmap.rs}`, `core-rust/ble-v2-cleanroom/src/{lib.rs,crypto.rs,handshake.rs,mass.rs}`.
  - **Contracts:** `navi_core.udl` (`pack_vector_frame`, `pack_micro_bitmap`, `ble_v2_*`), `uwp-nav-v1/schema.json` (`0x03`, `0x04`).
  - **Verify:** `cargo test --manifest-path core-rust/Cargo.toml -p map-packer -p ble-v2-cleanroom -j 4` (PNG `≤ 2,5 KB`, freeze `> 800m`, Step-2 local HMAC `< 1 ms`, Auto-Yield `30s`) + `python scripts/gate_local.py --strict --lane=AG-2`.
- **Unit `M1-C4` (`Risk: R2`): `M08 uniffi-sdk-producer` & `CORE_SDK_SHA256.txt`**
  - **Scope OUT:** Không thêm/sửa chữ ký ngoài `contracts/uniffi/navi_core.udl` (nếu cần phải mở `CR`).
  - **Files (`≤ 400L`/file):** `core-rust/uniffi-sdk-producer/{Cargo.toml,build.rs,src/{lib.rs,session.rs,errors.rs}}`, `core-rust/scripts/package_sdk.py`, `core-rust/CORE_SDK_SHA256.txt`.
  - **Verify:** `cargo test --manifest-path core-rust/Cargo.toml -p uniffi-sdk-producer -j 4` + kiểm khớp `4` top-level fn, `24` method & `17` `NaviError` của `navi_core.udl` + 5 Golden Traces trên 3 Anchor.

### Lane `AG-3` (`lane/mobile-ios` • `M10` — Thin SwiftUI Shell & iOS Adapters)
- **Unit `M1-I1` (`Risk: R2`): SwiftUI Thin Shell, Offline Onboarding & Error Localization (trên `SwiftStub`)**
  - **Scope OUT:** Không chứa logic routing/ZUPT/crypto trong Swift; **0 chuỗi thanh toán ngoài**.
  - **Files (`≤ 280L`/file cho mọi `.swift` trong `mobile-ios/**` theo `gate_checks.py`):** `mobile-ios/NaviApp/{NaviApp.swift,Features/{Onboarding,MapRouting,Search,Errors}/*.swift}`, `mobile-ios/Tests/OnboardingAndErrorTests.swift`.
  - **Contracts & Mock:** `sim-mock/navi-mock-core/SwiftStub/`, `sim-mock/navi-mock-api/`, `contracts/errors/error_catalog.json` (31/31 mã lỗi).
  - **Verify:** CI `macos-15` UI/unit tests (Airplane Mode + Dynamic Type `200%` + tap `≥ 44×44 pt`, 0 chuỗi lỗi thô) + `python scripts/gate_local.py --strict --lane=AG-3`.
- **Unit `M1-I2` (`Risk: R2`): Background GNSS, 6 Trụ cột UX, Dynamic Island & Apple IAP (`3.1.3(b)`)**
  - **Scope OUT:** Cấm nút nhập mã quà tặng/chuyển khoản; không khóa Trial 7 ngày bằng StoreKit.
  - **Files (`≤ 280L`/file trong `mobile-ios/**`):** `mobile-ios/NaviApp/Features/{Location,WatchDashboard,RideJournal,Billing,ShareExtension}/*.swift`.
  - **Verify:** Unit tests `CLServiceSession`/Live Activity, `Tùy chỉnh Chữ & Màu` trong `clamp()`, `SKError.paymentNotAllowed`-safe + `StoreComplianceGate` PASS.
- **Unit `M1-I3` (`Risk: R3`): 2 iOS Watch Adapters tách rời & Gắn `NaviCore.xcframework` (Wave 2)**
  - **Scope OUT:** Cấm import chéo giữa `xiaomi-ios-blev2` và `huawei-wearengine-ios`; cấm tải `.rpk` từ server (Apple `2.5.2`).
  - **Files (`≤ 300L`/file trong `adapters/**`):** `adapters/xiaomi-ios-blev2/{BleV2Transport.swift,MiFitnessSqlitePicker.swift,RpkOfflineInstaller.swift}`, `adapters/huawei-wearengine-ios/{WearEngineBridge.swift,BgHealthMonitor.swift}`.
  - **Verify:** `CrossVendorIsolationGate` + `StoreComplianceGate` + CI `macos-15` build xanh với `NaviCore.xcframework`.

### Lane `AG-4` (`lane/mobile-android` • `M11` — Thin Compose Shell & Android Adapters)
- **Unit `M1-A1` (`Risk: R2`): Compose Thin Shell (2 Flavor `playStore`/`directAppGallery`) & Onboarding (trên `KotlinStub`)**
  - **Scope OUT:** Flavor `playStore` cấm tuyệt đối chuỗi chuyển khoản/VietQR; không khóa Trial bằng Play Integrity.
  - **Files (`≤ 280L`/file cho mọi `.kt`/`.java` trong `mobile-android/**` theo `gate_checks.py`):** `mobile-android/app/{build.gradle.kts,src/main/java/vn/navi/{NaviApp.kt,features/{onboarding,routing,search,billing}/},src/playStore/,src/directAppGallery/}`.
  - **Contracts & Mock:** `sim-mock/navi-mock-core/KotlinStub/`, `sim-mock/navi-mock-api/`, `contracts/errors/error_catalog.json`.
  - **Verify:** Trong `mobile-android/`: `./gradlew testPlayStoreDebugUnitTest --max-workers=4` (Onboarding `48×48 dp` Airplane + font `200%`, Play timeout `8s`, Non-GMS `1s`); tại repo root: `python scripts/gate_local.py --strict --lane=AG-4`.
- **Unit `M1-A2` (`Risk: R2`): FGS GNSS 3DMA, Zalo/GMaps Listeners An toàn & OEM Diagnostics Wizard**
  - **Scope OUT:** Không tự bật GMaps Mirror mặc định; không để lọt cuộc gọi Zalo đi.
  - **Files (`≤ 280L`/file trong `mobile-android/**`):** `mobile-android/app/src/main/java/vn/navi/features/{location/NavForegroundService.kt,listeners/ZaloIncomingClassifier.kt,listeners/GmapsMirrorListener.kt,diagnostics/OemDiagnosticsWizard.kt,dashboard/,journal/}`.
  - **Verify:** Unit tests Zalo (`Nghe + Từ chối` PASS, `"Đang gọi"`/`usesChronometer` REJECT 100%) & GMaps (Glanceable Preview REJECT 100%, Ongoing Nav PASS).
- **Unit `M1-A3` (`Risk: R3`): 2 Android Watch Adapters tách rời & Gắn `navi-core.aar` (Wave 2)**
  - **Scope OUT:** Cấm import chéo giữa `xiaomi-android-xms` và `huawei-wearengine-android`.
  - **Files (`≤ 300L`/file trong `adapters/**`):** `adapters/xiaomi-android-xms/{XmsWearableAdapter.kt,BleV2FallbackAdapter.kt,AndroidManifest.xml}` (`<queries>` đủ `com.xiaomi.wearable` & `com.mi.health`), `adapters/huawei-wearengine-android/{WearEngineAdapter.kt,SingleInFlightQueue.kt}`.
  - **Verify:** Trong `mobile-android/`: `./gradlew assemblePlayStoreDebug assembleDirectAppGalleryDebug --max-workers=4` với `navi-core.aar`; tại repo root: `python scripts/gate_local.py --strict --lane=AG-4`.

### Lane `AG-5` (`lane/watches-v1` • `M12`, `M13`, `M15` — 3 Anchor Watches `v1.0`)
- **Unit `M1-W1` (`Risk: R3`): Xiaomi Vela Single-Codebase (`capsule.rpk` Band 9 + `band-pro.rpk` Band 9 Pro)**
  - **Scope OUT:** Cấm `@system.bluetooth.ble` & `vibrator.start` ở `capsule`/`band-pro`; cấm decode PNG trong `onInit`; cấm `designWidth: 466` ở 2 target này; không chạm `M13/M14`.
  - **Files (`≤ 300L` JS / `≤ 280L` UX):** `watches/xiaomi-vela/{quickapp.config.js,package.json,shared/{uwp_decoder.js,trip_state.js,countdown.js,views/},targets/{capsule/manifest.json,band-pro/manifest.json}}`.
  - **Contracts & Mock:** `contracts/uwp-nav-v1/schema.json`, `contracts/design-tokens/{tokens.json,build-assets.mjs}`, `sim-mock/navi-mock-phone/mock_phone.py`.
  - **Verify:** Build `TARGET=CAPSULE` & `TARGET=BANDPRO` với `--enable-jsc`, replay mock `0x01..0x06`, `gate_local --strict --lane=AG-5`.
- **Unit `M1-W2` (`Risk: R2`): Huawei Zero-SDK Shared Core (`M15` → ES5.1)**
  - **Scope OUT:** 0 import `@system.*`/`@ohos.*`/`@kit.*`/`wearengine`.
  - **Files (`≤ 300L`/file):** `watches/huawei-shared-core/{package.json,tsconfig.es5.json,src/{uwp.ts,fsm.ts,safe_area.ts,haptic.ts,lunar.ts},scripts/emit-dual.mjs}`.
  - **Verify:** `npm test` + `node scripts/emit-dual.mjs` + `npx acorn --ecma5` PASS 100% file xuất vào `watches/huawei-lite-js/shared/generated/`.
- **Unit `M1-W3` (`Risk: R3`): Huawei Lite Wearable (`M13` — Anchor `Watch Fit 5` `408*480` + khung `466*466`)**
  - **Scope OUT:** Cấm `sendFile`, ES6, CSS `margin` âm, `"480*408"`, DevEco 6.x `compileSdkVersion`/`60101024`, JS `> 48 KB`, cấm import `M14`.
  - **Files (`≤ 300L` JS / `≤ 280L` HML-CSS):** `watches/huawei-lite-js/{targets/entry-rect/src/main/config.json,targets/entry-round/src/main/config.json,shared/{boot.js,p2p_bridge.js,canvas_renderer.js,pages/}}`, `watches/WATCH_ARTIFACTS_SHA256.txt`.
  - **Verify:** `acorn --ecma5` + kiểm file JS `< 48 KB` + `gate_local --strict --lane=AG-5` (`WatchSafetyTokenScanGate` 0 lỗi).

### Lane `AG-0` (`main` — Wave 1→2 Integrator & Bench Phần cứng `PoC-H1/H2`)
- **Unit `M1-G1` (`Risk: R2`):** Thêm `.github/workflows/ios-build.yml` (`macos-15`, đóng `D-006`), duyệt `CR` (nếu có), merge đúng thứ tự DAG (`backend → core-rust → watches-v1 → mobile-ios & mobile-android`) sau khi mỗi lane pass R2/R3 reviewers.
- **Unit `M1-G2` (`Risk: R3` — Hardware Gate):** Chạy E2E 5 Golden Traces + bench phần cứng thật **PoC-H1** (`Band 9` + `Band 9 Pro`, 4h Soak, đóng `D-001`) & **PoC-H2** (`Watch Fit 5`, 60p Lite Vector, đóng `D-002`) → cập nhật `CURRENT_STATE.md`/`DEBT.md` → gắn tag `m1-v1-anchors` (chủ dự án duyệt).
