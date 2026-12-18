# BÁO CÁO NGHIÊN CỨU CHUYÊN SÂU: CHIẾN LƯỢC ANCHOR MODEL (1 MẪU NEO CHUẨN VÀNG / HÃNG), VỰC GÃY SDK, MA TRẬN PORTING 38+ MODEL & DỰ TOÁN GOLDEN BENCH

**Trạng thái:** Đã xác minh trực tiếp trên tài liệu SDK chính hãng & thị trường VN • **Ngày lập:** 18/12/2026  
**Mục tiêu:** Chọn đúng **1 Anchor Model (Mẫu Neo Chuẩn Vàng) cho mỗi hệ sinh thái** (Xiaomi Vela, Huawei Lite/HarmonyOS, Amazfit Zepp OS, Garmin Connect IQ — bắt buộc chạy cả **iOS & Android**) sao cho khi hoàn thiện 100% trên Mẫu Neo, việc port sang toàn bộ các model còn lại trong cùng hãng đạt **tỉ lệ tái sử dụng mã tối đa, tốn ít công sức nhất và không phát sinh lỗi OOM / vỡ layout / mất API**.

**Tài liệu nền đã đối chiếu:**
- [design-spec-v1.md](design-spec-v1.md) (Master Design Spec v1.1 — 38+ model, 6-Lane Worktree, 4 Isolation Gates, Golden Bench).
- [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md) (`UWP-NAV v1`, BLE V2, Wear Engine, Zepp OS, Connect IQ, License Audit).
- [research-vn-market-and-responsive-watch-ui.md](research-vn-market-and-responsive-watch-ui.md) (38 model, 7 độ phân giải, 3 khuôn gốc + Landscape Mount, Responsive Watch UI).

---

## TÓM TẮT ĐIỀU HÀNH: CHỐT 4 ANCHOR MODEL CHUẨN VÀNG (1 MẪU NEO / HÃNG)

| Đợt / Hãng | **Anchor Model Chốt (#1)** | Điểm (/100) | Giá VN chính hãng (2026) | Phương án 1 máy vs 2 máy cho vực gãy không thể giả lập |
| :--- | :--- | :---: | :---: | :--- |
| **Đợt 1 (`v1.0`) — 1. Xiaomi Vela** *(9 model)* | **`Xiaomi Smart Band 9`** (`192×490` Capsule, BES2700iMP, `16 MB PSRAM`) | **94 / 100** | **850k – 990k VNĐ** | **BẮT BUỘC 2 MÁY (vực gãy OOM duy nhất toàn dự án không thể giả lập):** Ghép thêm **`Xiaomi Smart Band 9 Pro`** (`92/100`, `336×480` Rect `0.70`, cùng `16 MB PSRAM` nuôi `1,71×` số pixel + `DPR = 2.1`, **1,40 – 1,65 triệu VNĐ**). Cả cặp chỉ **~2,4 triệu VNĐ** — vẫn rẻ hơn 1 chiếc Watch S4 (~3,6 triệu)! |
| **Đợt 1 (`v1.0`) — 2. Huawei Lite Wearable** *(12 model Lite + lộ trình 3 mẫu Full)* | **`Huawei Watch Fit 5`** (`408×480` Rect, HarmonyOS 5/6 Lite, JerryScript ES5.1) | **94 / 100** | **2,50 – 2,99 triệu VNĐ** | **1 máy đủ build & chốt 12 mẫu Lite** (Lite Wearable không xuất console log từ máy thật → mọi căn chỉnh hình học `466×466` đều debug qua DevEco Lite Simulator). *Tùy chọn QA tiền phát hành:* thêm **`Watch GT 5`** (`89/100`, `466×466`, 4,50–5,00 triệu) để đo thực tế dây cung tròn dưới nắng & tương thích ngược HOS 5. |
| **Đợt 2 (`v1.1`) — 3. Amazfit Zepp OS 5.0** *(14 model / 15 SKU)* | **`Amazfit Bip 6`** (`390×450` Rect `R=86`, API 4.2, 2 nút, `512 MB` flash) | **95 / 100** | **2,10 – 2,30 triệu VNĐ** | **1 máy đủ chốt sàn API 4.2 / bo góc `R=86` / Foreground `mstConnect` / bệnh tắt màn** (kèm bắt buộc đo `@zos/app` `getPerformance('memory') ≤ 1,5–2 MB` vì máy mua mới 2026 là lô `v2.0 64 MB PSRAM` trong khi user cũ dùng `v1.0 32 MB`). *Tùy chọn QA:* thêm **`Active 2 Round`** (`94/100`, `466×466`, 2,40–2,50 triệu) — tổng 2 máy (~4,7 triệu) vẫn rẻ hơn 1 chiếc Balance 2 (~7,8 triệu)! |
| **Đợt 2 (`v1.1`) — 4. Garmin Connect IQ** *(12 họ phổ biến VN)* | **`Garmin Forerunner 165`** (`390×390` AMOLED, `768 KB`, 5 nút + touch, CIQ 5.0) | **96 / 100** | **3,99 – 4,99 triệu VNĐ** | **1 MÁY DUY NHẤT LÀ ĐỦ!** Thay thế `Forerunner 265` trước đây tại [design-spec-v1.md](design-spec-v1.md#L250-L253) (**tiết kiệm ~4,5–5 triệu VNĐ**) mà kiểm chặt hơn ở mọi trục (màn nhỏ hơn `390px` vs `416px`, bắt sống `BacklightOnTooLongException` AMOLED, đủ cả 5 nút lẫn cảm ứng). |

> **Tổng ngân sách Gói Tối thiểu Chuẩn Vàng (5 đồng hồ — Đợt 1 + Đợt 2):** **10,84 – 12,92 triệu VNĐ** *(trung bình **~11,9 triệu VNĐ**)* — khóa chặt 100% vực gãy phần cứng không thể giả lập cho toàn bộ 38+ model trên cả 4 hãng!

---

## PHẦN 1: CƠ CHẾ MULTI-DEVICE / SINGLE-CODEBASE & 5 "VỰC GÃY (BREAKING CLIFFS)" CỦA TỪNG HÃNG

### 1.1. Xiaomi Vela (9 Model: Band 9, 9 Pro, 10, 10 Pro, 11, Band 8 Pro, Watch S4, Watch S5, Redmi Watch 6)

#### Cơ chế Multi-Device / Single-Codebase thực tế (`AIoT-IDE` / `aiot-toolkit` + `quickapp.config.js`)
- **`src/manifest.json` (đã xác minh `iot.mi.com/vela/quickapp`):** Toàn bộ 9 mẫu (cả Watch lẫn Band) đều khai báo **`"deviceTypeList": ["watch"]`** *(KHÔNG dùng `"band"` trong `manifest.json` — `"band"` chỉ là giá trị trả về runtime của `@system.device.getInfo()`!)*. Để gọi `@system.device.getInfo()` lấy `screenWidth`, `screenHeight`, `screenShape` (`pill-shaped` / `rect` / `circle`) và `deviceType`, **bắt buộc khai báo quyền** `{"permissions": [{"name": "hapjs.permission.DEVICE_INFO"}]}`.
- **Cơ chế `designWidth` vs `DP`:** Trong Vela CSS, đơn vị `px` **không phải pixel vật lý** mà tự co giãn theo tỉ lệ `px_thực = px_CSS × (W_thực / designWidth)` (mặc định `designWidth = 480`). Cần phân biệt rạch ròi:
  - **Bề rộng DP ngang** (`W / DPR`): Band 9 = `96 dp` (`DPR = 2.0`), Band 10 = `106 dp` (`DPR = 2.0`), Band 8/9 Pro = `168 dp` (**`DPR = 2.1`** — lưu ý lệch DPR!), Watch S4 = `233 dp` (`DPR = 2.0`).
  - **`config.designWidth` chuẩn theo pixel bản thiết kế:** **`192`** (Capsule), **`336`** (Band Pro), **`466`** (Watch). Nếu dùng chung `designWidth: 466` cho cả Watch S4 lẫn Band 9 (`192px`), toàn bộ chữ và nút trên Band 9 sẽ bị thu teo chỉ còn **`41,2%`** (`192/466`)!
- **Biên dịch đa thiết bị chính thức (`quickapp.config.js`):** Xiaomi hỗ trợ chính thức **`conditional-compilation-webpack-plugin` + `cross-env`** kết hợp cờ **`--enable-jsc`** (biên dịch JS sang bytecode `.jsc` giảm thời gian khởi chạy & RAM phân tích cú pháp). Trong file `.ux` dùng cú pháp comment có điều kiện `<!-- if true: process.env.TARGET === 'CAPSULE' --> ... <!-- endif -->` (và `// if true: ...` / `// endif` trong `<script>`) để webpack loại bỏ hoàn toàn nhánh thừa lúc build, kết hợp script sinh `manifest.json` theo target và lọc đúng 1 bucket icon PNG (`76px` / `128px` / `144px`) → **1 codebase duy nhất xuất tự động 3 gói `.rpk`** (`capsule.rpk`, `band-pro.rpk`, `watch.rpk`) khớp hoàn toàn với yêu cầu tách gói theo bậc RAM tại [design-spec-v1.md](design-spec-v1.md#L170-L172).

#### 5 Vực gãy (Breaking Cliffs) của Xiaomi Vela
| Vực gãy | Chi tiết kỹ thuật đã xác minh | Model chịu ảnh hưởng & Cách khóa |
| :--- | :--- | :--- |
| **1. RAM / Framebuffer / PNG Decode Cliff** | `Band 9`, `Band 9 Pro`, `Band 10` (và họ Band 11 BES2700iMP) chạy **Bestechnic BES2700iMP (dual-core STAR-MC1 + 2.5D GPU) + `16 MB PSRAM`** dùng chung cho NuttX RTOS + HyperOS + LVGL + QuickJS. Giải mã 1 ảnh PNG `212×520` RGBA ngốn `430,6 KiB` (`blueband-map`). Đặc biệt **`Band 9 Pro` (`336×480` = `161.280 px`) lớn gấp `1,71×` `Band 9` (`192×490` = `94.080 px`) trên CÙNG `16 MB PSRAM`** → decode PNG nặng trong `onInit()` hoặc nạp gói `480px` khiến NuttX OOM Killer reboot ngay khi bấm mở! Trong khi `Watch S4` / `Watch S5` dùng nền BES2700/BES2800 tầng cao với PSRAM rộng hơn nhiều. | **Nặng nhất:** `Band 9 Pro` / `Band 10 Pro` / `Band 8 Pro` (`band-pro.rpk`: Partial Viewport `≤ 220×220` ≈ `190 KiB` RGBA + `Vela Safe-Boot < 50ms`) & `Band 9` (150km endurance LVGL fragmentation → double-buffer `m0.png/m1.png` + Long-Straight Freeze `>800m`). |
| **2. Shape & `designWidth` / `DPR` Cliff** | 4 hình thái màn hình: `pill-shaped` (`192×490` / `212×520`, `capInset = 48–53px`), `rect` thuôn (`336×480`, `W/H = 0.70`, `DPR = 2.1`), `rect` rộng (`432×514`, `W/H = 0.84`), `circle` (`466×466` / `480×480`). | Dùng `@media screen and (shape: pill-shaped|rect|circle)` + tách `designWidth` (`192/336/466`) theo 3 target build. |
| **3. API-Level Cliff (Watch S5 Đặc quyền)** | Xác minh `iot.mi.com/vela/quickapp`: **`@system.bluetooth.ble`** và **`vibrator.start({duration, interval, count})`** **CHỈ hỗ trợ duy nhất `Xiaomi Watch S5`**; 8/9 mẫu còn lại trả `Not supported`! Toàn bộ 9/9 mẫu **không có `<canvas>`**. | Cấm gọi `@system.bluetooth.ble` / `vibrator.start` trong code chung (`WatchSafetyTokenScanGate` chặn cứng ở `capsule` và `bandpro`); dùng tập API giao chung (`@system.interconnect`, `vibrator.vibrate('short'|'long')` + `setTimeout`, `<image>`). |
| **4. BLE V2 / `authKey` / `app_capability` / OEM Cliff** | • **`Band 8 Pro`:** Bị loại khỏi nhánh iOS BLE V2 (`AstroBox-Public#85`), chỉ chạy Android (`xms-wearable`/SPP).<br>• **iOS BLE V2 (`FE95`, `005E/005F`):** Phiên đơn xung đột với Mi Fitness → bắt buộc `Auto-Yield BLE` sau 30s; đọc `authKey` từ `manifest.sqlite` **phải copy kèm `-wal` và `-shm`**; xác minh cục bộ `HKDF("miwear-auth") + HMAC-SHA256` ở Bước 2 `< 1ms`; gửi **`Least-Privilege app_capability`** (cấm `0xFFFFFFFF` kẻo mọc icon `Xiaomi SmartHub`).<br>• **Android ColorOS/CN:** `<queries>` phải đủ cả `com.xiaomi.wearable` & `com.mi.health` + Associated Launch; máy CN cần ASCII fallback vì thiếu dấu tiếng Việt. | Tách hồ sơ `band8pro.json` Android-only; 8 model còn lại dùng chung 100% tầng BLE V2 Clean-Room iOS & `xms-wearable` Android. |
| **5. Build-Artifact Cliff (`.rpk` MASS vs `.canopus` CPC2)** | `AstroBox-NG` (`Core/src/device/xiaomi/components/install.rs:115`) xác nhận gói native `.canopus` dùng **CPC2 staging** thay vì MASS trên dòng Vela 2026+. QuickApp JS vẫn đóng gói `.rpk`, nhưng cần đo thực tế PoC-H1 trên `Band 11` & `Watch S5` xem firmware 2026 có siết cài `.rpk` qua MASS không. *(Lưu ý phân biệt: `Xiaomi Watch 6` là đồng hồ chip kép Snapdragon W5 + BES2800 2 GB RAM, không thuộc 9 mẫu Vela RTOS).* | Đánh dấu kiểm chứng ưu tiên tại PoC-H1 cho `Band 11` & `Watch S5`. |

---

### 1.2. Huawei (12 Model Lite Wearable GT 4–7 Pro & Fit 3–5 Pro + 3 Model Full HarmonyOS Watch 5/6/6 Pro)

#### Cơ chế Multi-Device thực tế (`DevEco Studio` FA Model vs Stage Model)
- **Ưu thế cực lớn về màn hình:** Toàn bộ **12/12 mẫu Lite Wearable** quy về đúng **2 độ phân giải duy nhất**: **`466×466`** (`circle` — 7 mẫu GT 4–7 Pro) và **`408×480`** (`rect` — 5 mẫu Fit 3–5 Pro).
- **Chuẩn `distroFilter` đã xác minh trực tiếp trên `developer.huawei.com`:** `screenWindow` dùng thứ tự **`"width*height"`** — cấu hình chính thức cho dòng Watch Fit là `"screenShape": {"policy": "include", "value": ["rect"]}` và **`"screenWindow": {"policy": "include", "value": ["408*480"]}`** *(đính chính lỗi ghi `"480*408"` tại [research-vn-market-and-responsive-watch-ui.md](research-vn-market-and-responsive-watch-ui.md#L132-L141))*.
- **Đóng gói AppGallery chuẩn (2 Thin Entry HAP trong 1 `.app` App Pack):** Khuyến nghị chính thức của Huawei cho AppGallery khi phân phối đồng thời mặt tròn và mặt chữ nhật là **1 App Pack (`.app`) chứa 2 entry module HAP mỏng** (`entry-round` khóa `circle / 466*466` + `entry-rect` khóa `rect / 408*480`) để AppGallery phát đúng gói theo thiết bị. Cả 2 entry module đều **dùng chung 100% thư mục `shared/` JS ES5.1** và hàm `computeLayout(W, H, shape)` lúc `onInit()`.

#### 5 Vực gãy (Breaking Cliffs) của Huawei
| Vực gãy | Chi tiết kỹ thuật đã xác minh | Model chịu ảnh hưởng & Cách khóa |
| :--- | :--- | :--- |
| **1. OS & Build-Artifact Cliff Tuyệt đối (FA Model Lite JS vs Stage Model ArkTS)** | **Vực gãy sâu nhất toàn dự án:** `LiteWearableMapDemo` và tài liệu Huawei xác nhận **không thể build chung** `liteWearable` (FA Model `config.json`, HML/CSS/JS ES5.1, `wearengine.js` cũ) với `wearable` (Stage Model `module.json5`, ArkTS API 12+, `@kit.WearEngine`) trong cùng 1 project vì xung đột SDK/build plugin. Phía Phone cũng phải rẽ nhánh định danh (`watchPackageName + watchFingerprint` vs `watchPackageNameNext + watchAppId`). | Tách cứng `watches/huawei-lite-js/` (`v1.0`, 12 mẫu) và `watches/huawei-next-arkts/` (`v1.2`, 3 mẫu Watch 5/6/6 Pro), chỉ nối qua lõi biên dịch tĩnh `watches/huawei-shared-core/` (chi tiết bảng dưới). |
| **2. Toolchain & `apiVersion` Cliff (`DevEco 6.x` vs `3.1`, `Error 40/47/30`)** | DevEco Studio bản mới (`6.x`) tự sinh cấu trúc `apiVersion: { compileSdkVersion: "6.x.x.x", target: 60101024, compatible: 60101024 }` khiến toàn bộ đồng hồ GT/Fit Lite từ chối cài với **`Error 40` (Invalid config format)** hoặc **`Error 47` (Invalid `app.apiVersion`)**! Ngoài ra sideload debug lên máy thật thiếu đăng ký UDID trên AppGallery Connect dính **`Error 30`**. | Build Lite Wearable bằng **toolchain ổn định `DevEco Studio 3.1` / legacy Lite SDK**, khóa cứng `apiVersion: { "compatible": 6, "target": 6, "releaseType": "Release" }` *(tương thích ngược an toàn từ GT 4 / Fit 3 HOS 4 lên Fit 5 / GT 7 HOS 5–6; kiểm chứng ở PoC-H2 xem GT 4 có cần hạ `compatible: 5` hay không)*. |
| **3. JerryScript ES5.1, RAM & Safe-Boot Cliff** | `ace_engine_lite` chạy **JerryScript ES5.1** (cấm `let`/`const`/`=>`/`class`, cấm CSS `margin` âm, không thay đổi DOM layout động, **không xem được console log từ máy thật** — chỉ debug trên Lite Simulator). RAM heap thực dụng rất chặt (~vài trăm KB đến 1–2 MB; trần lịch sử ~48 KB/file JS). Tài liệu Huawei cảnh báo cấm vẽ `<canvas>` tần suất cao/ảnh nặng → thực chiến **`Watch Fit 5`** dính **OOM đen màn hình** khi bật bản đồ ảnh và **`Watch Fit 5 Pro`** bị **treo cứng phải giữ nút nguồn** nếu gọi `P2pClient.ping()`/`registerReceiver()` đồng bộ trong `onInit()`. | Áp dụng `Non-Blocking Safe-Boot < 50 ms` (dựng DOM chờ nhẹ, không chặn `onBackPress`, `setTimeout(..., 200)` đăng ký receiver, `boot_timeout = 3s`), **chỉ vẽ Vector `<canvas>` 1 Hz (`0x03`, `< 20 KB` RAM)**, tách đếm ngược 4–5 Hz ra `<text>`, **cấm `sendFile`** lúc dẫn đường (diệt lỗi treo cam `Updating` trên GT 4). |
| **4. Wear Engine iOS Background, Idle Wake & Enterprise Account Cliff** | Trên iOS, Wear Engine đi nhờ ống **Huawei Health** (không giữ nền độc lập → rủi ro iOS Jetsam đóng băng Huawei Health trên iPhone RAM 4–6 GB); cần App-Switch cấp quyền (`WESErrorCode = 9`); bắt buộc tài khoản **Huawei Enterprise Developer** cho thương mại + Wear Engine iOS. Ngoài ra **cấm tuyệt đối gửi `ping`/`sendMessage` nền lúc `IDLE`** (gây lỗi tự bật sáng mặt đồng hồ GT/Fit mỗi 5–10 phút giữa đêm!). | Watchdog 5s/10s + Local Notification nhắc nền + `Strict Zero-Spam Idle Silence Policy` (`0` gói nền khi `IDLE`). |
| **5. Shape Cliff (`466×466` vs `408×480`)** | GT 4–7 Pro tròn (dây cung `y=48` chỉ còn rộng `265 px`); Fit 3–5 Pro chữ nhật `408×480` hỗ trợ Split-View & xoay ngang `480×408`. | 1 hàm `computeLayout(W, H, shape)` + 2 entry HAP mỏng trong 1 `.app`. |

#### Ranh giới Chính xác: Dùng chung vs Bắt buộc Tách khi mở rộng sang `Watch 5 / 6 / 6 Pro` (ArkTS — v1.2)
Vì **ArkTS (API 12+)** ép kiểu tĩnh nghiêm ngặt (cấm `any`, cấm `var`, cấm truy cập `obj[key]` động) trong khi **Lite Wearable** chỉ chạy **JerryScript ES5.1** (cấm `let`/`const`/`=>`/`class`), **KHÔNG import chéo trực tiếp giữa 2 project**, mà đặt 1 thư viện thuần **`watches/huawei-shared-core/` viết bằng ArkTS-Safe Strict TypeScript** (chỉ dùng `number`, `string`, mảng tĩnh `Int32Array`/`number[]`, `interface` tường minh, vòng `for` thuần không dùng `.map/.filter`/spread):

| Tầng | **Dùng chung được (~40% logic lõi + 100% tài nguyên)** | **Bắt buộc Tách 100% (`huawei-lite-js` vs `huawei-next-arkts`)** |
| :--- | :--- | :--- |
| **Core Logic (Biên dịch 2 đích)** | • `uwp_decoder.ts` (giải mã `0x01..0x06`, CRC-8, `trip_id` fencing)<br>• `nav_state_reducer.ts` (Pure RAM Trip FSM, Watchdog 5s/10s, `Detach ≠ End Trip`)<br>• `countdown_interpolator.ts` (nội suy 4–5 Hz)<br>• `safe_area_math.ts` (dây cung tròn & thụt góc)<br>• `haptic_patterns.ts` (bảng 10 mã rung)<br>→ CI chạy `tsc --target ES5 --noHelpers` (+ lint `acorn --ecma5` bảo đảm 0 token ES6) xuất vào `huawei-lite-js/shared/generated/`, và copy thẳng `.ets` sang `huawei-next-arkts/entry/src/main/ets/core/`! | • **Transport Adapter:** `wearengine.js` (FA Model `P2pClient`, Base64 ASCII `< 1024 B`, `watchFingerprint`) vs `@kit.WearEngine` (Stage Model `p2pClient`, binary `ArrayBuffer`, `watchAppId`).<br>• **UI & Renderer:** HML/CSS tĩnh + `<canvas>` 2D vẽ lại `1 Hz` vs ArkUI Declarative (`@Entry/@Component/@State`, GPU `Canvas` 30–60 fps).<br>• **Lifecycle & System API:** `onInit/onShow/onBackPress`, `@system.brightness`, `@system.vibrator('short'|'long')` vs `UIAbility`, `window.setWindowKeepScreenOn`, `@ohos.vibrator`.<br>• **Build & Packaging:** `config.json` (DevEco 3.1 / FA Model) vs `module.json5` (DevEco 5+/6+ / Stage Model). |
| **Assets & Tokens** | **100% dùng chung** `contracts/design-tokens/tokens.json` + 22 SVG → PNG bucket (`build-assets.mjs`). | Vị trí đóng gói (`common/images/` vs `resources/base/media/`). |

---

### 1.3. Amazfit (14 Model / 15 SKU — 100% Zepp OS 5.0 / API 4.2–4.4)

#### Cơ chế Multi-Device / Single-Codebase thực tế (`Zeus CLI`)
- **Single-Codebase sạch nhất trong 4 hãng:** 1 cây mã nguồn duy nhất build bằng `zeus build` ra **1 gói `.zab` duy nhất** cho cả 14 model!
- **`app.json` `targets` & `deviceSource` (đã xác minh trực tiếp trên `docs.zepp.com`):** Chia thành **4 target layout** (`s-390`, `s-432`, `r-466`, `r-480`), mỗi target ánh xạ chính xác mảng `platforms[].deviceSource` và thư mục `/assets/<target>` + `designWidth` riêng (`390`, `432`, `466`, `480`):
  - `s-390` (`designWidth: 390`, `R=86`): `Bip 6` (`9765120, 9765121, 10158337`), `Active 2 Square` (`10223872, 10223873, 10223875`).
  - `s-432` (`designWidth: 432`, `R=106`): `Bip Max` (`11206915`).
  - `r-466` (`designWidth: 466`): `Active 2 Round` (`8913152, 8913153, 8913155, 8913159, 10092800, 10092801, 10092803, 10092807`), `Active 3 Premium` (`10944768*, 10944769, 10944771, 10948867`), `Cheetah 2 Pro` (`11010304*, 11010305, 11010307`), `T-Rex 3 Pro 44mm` (`10682624, 10682625, 10682627`), `T-Rex Dual Solar` *(xác nhận trên Zepp Console)*.
  - `r-480` (`designWidth: 480`): `Active Max` (`10813697, 10813699`), `Balance 2` (`9568512, 9568513, 9568515`), `Balance 2 XT` *(xác nhận trên Zepp Console)*, `Balance 3` (`11141376*, 11141377, 11141379`), `Balance Ultra` (`11075840*, 11075841`), `Cheetah 2 Ultra` (`9961728*, 9961729`), `T-Rex 3 Pro 48mm` (`10551552, 10551553, 10551555`), `T-Rex Ultra 2` (`10879232*, 10879233, 10879235`).
- **`px()` auto-scaling & `getDeviceInfo()`:** `px(x) = ceil(x / designWidth * DEVICE_WIDTH)` kết hợp `getDeviceInfo()` (`width, height, screenShape`) giúp nhóm Round `466×466` và `480×480` (chênh đúng 3%) và nhóm Rect `390×450` vs `432×514` dùng chung trọn vẹn 1 logic UI.

#### 5 Vực gãy (Breaking Cliffs) của Amazfit
| Vực gãy | Chi tiết kỹ thuật đã xác minh | Model chịu ảnh hưởng & Cách khóa |
| :--- | :--- | :--- |
| **1. `mstConnect` bị loại khỏi `AppService` & Bẫy tham số `pauseDropWristScreenOff` *(Đã xác minh từ HTML gốc `docs.zepp.com`)*** | • Bảng API khả dụng trong `AppService` trên cả bản tiếng Anh lẫn tiếng Trung (`docs.zepp.com/zh-cn/docs/guides/framework/device/app-service/`) ghi nguyên văn cho `@zos/ble`: **`除名称以 mst 开头的 API，如 send | 可用`** (*"Trừ các API bắt đầu bằng `mst`, ví dụ `send` → khả dụng"*) → toàn bộ API BLE Master (`mstStartScan`, `mstConnect`, `mstBuildProfile`...) **KHÔNG được dùng trong `AppService` (`bg_service`)**, chỉ chạy trong **Foreground Page**!<br>• Tài liệu `@zos/display` xác nhận `pauseDropWristScreenOff(option)` nhận **object `{ duration: number }`** (mặc định `30000` ms; truyền **`{ duration: 0 }`** để tạm dừng vô thời hạn tới khi gọi `resetDropWristScreenOff()`). Truyền boolean `true` như ghi chú cũ là **sai chữ ký API** → rơi về 30 giây hoặc thất bại âm thầm (chính là gốc rễ lỗi tắt màn trên Bip 6!). | Toàn bộ 14 model — **`Bip 6`** nhạy cảm nhất (ghi nhận bệnh tự tắt màn ở 60% pin, kéo đứt luôn phiên `mstConnect`). Luôn chạy Direct BLE trong **Foreground Page** + đủ 3 lệnh: `setPageBrightTime({ brightTime })` + **`pauseDropWristScreenOff({ duration: 0 })`** + `setWakeUpRelaunch({ relaunch: true })` + True-Black OLED Sleep (`#000000`). |
| **2. Silent Hardware Revision & Storage Cliff (`32 MB` vs `64 MB` PSRAM)** | `Balance 2` & `T-Rex 3 Pro` dùng **`64 MB PSRAM` + `32 GB` eMMC** (đồng hồ RTOS, không phải RAM lớp Wear OS). Nguy hiểm hơn: **cả `Bip 6` (`512 MB` flash) lẫn `Active 2`** đều có **2 lô phần cứng ngầm**: lô `v1.0` (trước 05/2025) chỉ có **`32 MB PSRAM`**, còn lô `v2.0` (từ 05/2025+) nâng lên **`64 MB PSRAM`**. Mini-program JS heap bị OS giới hạn rất chặt (~2–8 MB tùy PSRAM). | Bắt buộc dùng **`@zos/app` `getPerformance('memory')`** trong CI/QA để giữ peak JS heap **`≤ 1,5–2 MB`** (giới hạn `widget.CANVAS ≤ 3` lớp, hủy listener sạch trong `onDestroy`) — đảm bảo không OOM trên người dùng lô `v1.0 32 MB` ngay cả khi máy test mua năm 2026 là lô `v2.0 64 MB`! |
| **3. Shape & Deep Corner-Radius Cliff (`R=86` / `R=106`)** | 11/14 mẫu là Round `466/480` (lệch 3%), nhưng 3 mẫu Rect bo góc rất sâu: `Bip 6` & `Active 2 Square` (`390×450`, `R=86 px` → `cornerInset = 32 px`) và `Bip Max` (`432×514`, `R=106 px` → `cornerInset = 38 px`). | Tính `cornerInset = ceil(0.293 * R) + 6` tự động theo target table; giữ `line-height ≥ 125%` cho `Noto Sans` tiếng Việt. |
| **4. Physical Input Cliff (2 phím vs Crown vs 4–5 phím)** | • 2 phím (không crown): `Bip 6`, `Active 2 (R/S)`, `Active Max`.<br>• 2 phím + Digital Crown (`onDigitalCrown`): `Balance 2`.<br>• 4 phím cứng (UP/DOWN/SELECT/BACK, không crown): `T-Rex 3 Pro`, `T-Rex Ultra 2`, `Active 3 Premium`, `Cheetah 2 Pro/Ultra`.<br>• 5 phím (API 4.4): `Balance 3`, `Balance Ultra`. | Luồng điều khiển lõi **100% sống khỏe trên sàn 2 phím + cảm ứng (`Bip 6` / `Active 2`)**; 4–5 phím cứng & Digital Crown chỉ là lớp phím tắt tăng tốc tùy chọn (`@zos/interaction` `onKey`/`onDigitalCrown` với `return true` chặn thoát nhầm). |
| **5. API-Level (`4.2→4.4`) & iOS Overflow Area Cliff** | Toàn bộ 14 mẫu trải từ **API 4.2 → 4.4** → khóa `minVersion: "4.2"`. Trên **iOS**, khi khóa máy Apple đẩy `ServiceUUID` vào Overflow Area & xoay RPA ~15p/lần (mà `mstPair` hay crash đồng hồ — `@silver-zepp/easy-ble README:148`). | Mở link GATT ở Foreground lúc bấm Bắt đầu + duy trì Notify 1 Hz + Watchdog 5s/10s + Local Notification nhắc mở khóa nếu mất sóng hẳn. |

---

### 1.4. Garmin Connect IQ (12 Họ Thiết bị Phổ biến tại Việt Nam)

#### Cơ chế Multi-Device / Single-Codebase thực tế (`monkey.jungle` + `manifest.xml`)
- **1 codebase → 1 gói `.iq` duy nhất** liệt kê toàn bộ thiết bị hỗ trợ trong `manifest.xml` (`<iq:products>`).
- **`monkey.jungle` Overrides:** Phân nhánh theo hình dáng (`round`, `rectangle`), độ phân giải (`round-390x390`, `rectangle-320x360`), hoặc ID máy cụ thể (`instinct2`, `fr55`) bằng `sourcePath`, `resourcePath` và **`excludeAnnotations`** (VD: `instinct2.excludeAnnotations = highmem;vnfont;vector`, `round.excludeAnnotations = rectlayout`) để trình biên dịch Monkey C loại bỏ hoàn toàn mã và tài nguyên thừa lúc build.
- **Dynamic Layout:** Trong `onLayout(dc)` đọc `dc.getWidth()`, `dc.getHeight()`, `System.getDeviceSettings().screenShape` và `System.getSystemStats().totalMemory` để tự co giãn tọa độ theo `%`; vẽ đường bằng mảng phẳng `Array<Number>` + vòng lặp **`dc.drawLine()`** (Monkey C không có `dc.drawPolyline()`).

#### 5 Vực gãy (Breaking Cliffs) của Garmin Connect IQ
| Vực gãy | Chi tiết kỹ thuật đã xác minh | Model chịu ảnh hưởng & Cách khóa |
| :--- | :--- | :--- |
| **1. RAM Heap (`compiler.json`) & `watchdogCount` (`simulator.json`) Cliff** | • **Ultra-Low (`96–128 KB`):** `Instinct 2/2S/2X` (`98,304 B` = `96 KB`, 1-bit Mono), `Forerunner 55` (`131,072 B` = `128 KB`, 64-color MIP, CIQ 3.4) → **không chứa nổi** `.fnt` VN 134 ký tự + Vector Map; buộc tách nhánh `source-lowmem` (Tier 0 HUD + ASCII).<br>• **Modern AMOLED & Mid/High (`768 KB` = `786,432 B`):** `Forerunner 165/165M`, `Vivoactive 5`, `Venu Sq 2`, `Forerunner 265/265S`, `Forerunner 965`, `Venu 3/3S`, `Fenix 7/7 Pro`, `Epix Gen 2`, `Fenix 8` *(đính chính [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md#L174) từng xếp nhầm FR 165/Venu Sq 2/Vivoactive 5 xuống 256–512 KB!)*.<br>• **CPU Watchdog Cliff (`120,000` vs `240,000` ops):** **`Forerunner 255 / 255 Music` (`simulator.json`) có `watchdogCount = 120,000`** (còn dòng cao cấp đời mới `FR 965`/Fenix mới là `240,000`) → vòng lặp giải mã/vẽ nặng trong 1 lượt `onUpdate()` dễ dính `Watchdog Tripped Error`! *(Lưu ý: `fr255` Non-Music `watchApp` `memoryLimit` cần dump trực tiếp `compiler.json` trong SDK cục bộ xem là `512 KB` hay `768 KB`).* | Tách 2 nhánh `source-standard` (peak RAM mục tiêu **`< 380–420 KB`**, `onUpdate()` `< 80.000` ops — chạy ngọt cả 512 KB lẫn 768 KB & watchdog 120k!) và `source-lowmem` (`≤ 128 KB`, peak `< 75 KB`). |
| **2. AMOLED vs MIP Cliff (`BacklightOnTooLongException` & 64-Color)** | **AMOLED** (`FR 165`, `FR 265`, `FR 965`, `Venu 3`, `Venu Sq 2`, `Vivoactive 5`, `Epix 2`, `Fenix 8 AMOLED`): firmware giới hạn giữ đèn nền ~60 giây chống burn-in và ném **`Attention.BacklightOnTooLongException`** làm crash `IQ!` nếu không bọc `try/catch`! **MIP** (`Fenix 7`, `FR 255`, `FR 55`, `Instinct 2`) không ném lỗi này nhưng bị trần 64 màu (hoặc 1-bit) và màn `176–280 px`. | **Bắt buộc chọn Anchor màn AMOLED (`FR 165`)** để bắt sống lỗi burn-in thật; MIP 64 màu kiểm chuẩn trên CIQ Simulator. |
| **3. Input & Sensor Cliff (5 nút + Touch vs Venu 3 khóa phím giữa vs Thiếu Gyro)** | • **5 nút + Cảm ứng:** `FR 165`, `FR 265`, `FR 965`, `Fenix 7/8`, `Epix 2` *(riêng **`FR 165` KHÔNG có Gyroscope**, chỉ có Accelerometer + Barometer — không ảnh hưởng UWP-NAV vì ZUPT chạy trên Phone, nhưng mọi gọi sensor phải guard `has :gyro`)*.<br>• **5 nút KHÔNG cảm ứng:** `FR 255`, `FR 55`, `Instinct 2/3`.<br>• **2–3 nút + Cảm ứng:** **`Venu 3`** có 3 nút nhưng **phím giữa bị firmware khóa độc quyền (`CIQQA-3734`)**, không bao giờ phát sự kiện `onKey()` cho CIQ app! `Venu Sq 2` & `Vivoactive 5` chỉ có 2 nút. | Anchor phải có **đủ 5 nút + cảm ứng (`FR 165`)** để kiểm chứng đồng thời UX 100% nút cứng (đi mưa / FR 255 / Fenix) VÀ UX 2 nút + vuốt cảm ứng (`Venu 3` / `Venu Sq 2` / `Vivoactive 5`). |
| **4. CIQ API-Level Cliff (`3.x` vs `4.x` vs `5.x / System 7`)** | Toàn bộ dải 2023–2026 (`FR 165`, `FR 255`, `FR 265`, `Venu 3`, `Fenix 7`, `Venu Sq 2`, `Vivoactive 5`) đã lên CIQ `4.2–5.x`. Nhóm cũ (`FR 55`, `Instinct 2`, `Fenix 6`) dừng ở CIQ `3.3–3.4` → lệch `Graphics.createBufferedBitmap` (4.0+) vs `new Graphics.BufferedBitmap` (3.x). | Khóa `minApiLevel="3.4.0"` (hoặc `3.2.0`), bọc `has :createBufferedBitmap` + `monkey.jungle` annotations. |
| **5. BLE / iOS `ConnectIQ.xcframework` Cliff** | iOS SDK mở `CBCentralManager` trực tiếp nhưng **không xử lý `willRestoreState`** (phải tự lưu `IQDevice` xuống disk và re-register khi launch nền) và **không nhận `NSData`** trong `sendMessage` → dùng `Array<Number>` phẳng cho cả iOS & Android + `isTransient: true` + `SEND_TIMEOUT_MS = 400ms` chống `BLE_QUEUE_FULL (-101)`. | Dùng chung 100% toàn dải Garmin; bắt buộc test thực tế trên iPhone iOS 17/18 + Android. |

---

## PHẦN 2: CHẤM ĐIỂM ĐỊNH LƯỢNG (PORTING LEVERAGE SCORE / 100) & CHỐT 4 ANCHOR MODEL

**5 Tiêu chí Định lượng (Tổng = 100 điểm):**
- **C1 (25đ):** Độ chặt ràng buộc phần cứng / RAM / màn hình *(chạy mượt ở đây → port sang model khác gần như không crash/OOM/vỡ layout)*.
- **C2 (25đ):** Tương thích ngược & tiến SDK/OS + ổn định iOS & Android *(đúng sàn API, tránh lỡ dùng API đặc quyền 1 model)*.
- **C3 (20đ):** Tỉ lệ dùng chung mã nguồn (`% shared code`) khi port sang phần còn lại của hãng.
- **C4 (15đ):** Độ phổ biến / thị phần thực tế tại Việt Nam & tính đại diện lỗi thực chiến đã ghi nhận.
- **C5 (15đ):** Giá thành & độ dễ mua máy chính hãng tại Việt Nam.

### 2.1. Xiaomi Vela (9 Model)
| Ứng viên | C1 (/25) | C2 (/25) | C3 (/20) | C4 (/15) | C5 (/15) | **TỔNG** | Quyết định |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`Xiaomi Smart Band 9`** (`192×490`, `16 MB PSRAM`, ~850–990k) | **24** | **23** | **17** | **15** | **15** | **94** | **ANCHOR #1 (Chính)** |
| **`Xiaomi Smart Band 9 Pro`** (`336×480`, `16 MB PSRAM`, `DPR 2.1`, ~1,40–1,65tr) | **24** | **23** | **18** | **13** | **14** | **92** | **MÁY #2 BẮT BUỘC (Vực gãy OOM 1,71×)** |
| `Xiaomi Smart Band 10` (`212×520`, `16 MB PSRAM`, ~1,09–1,19tr) | 22 | 23 | 17 | 13 | 14 | **89** | Loại *(màn rộng hơn Band 9 10%, dễ sót tràn chữ `192px`)* |
| `Xiaomi Smart Band 10 Pro` (`336×480`, `M2552B1`, ~2,19tr) | 21 | 23 | 18 | 11 | 11 | **84** | Loại *(đắt hơn Band 9 Pro ~700k, FW mới che bớt lỗi OOM)* |
| `Xiaomi Watch S4` (`466×466`, PSRAM lớn, ~3,30–4,60tr) | 13 | 21 | 17 | 10 | 9 | **70** | Loại *(quá thoáng RAM & màn hình → port ngược về Band 9/9 Pro chắc chắn vỡ/OOM!)* |

- **Lý do chốt cặp `Band 9` (Anchor #1) + `Band 9 Pro` (Bench #2 bắt buộc):** `Band 9` khóa chặt sàn **chiều ngang `192 px` + đầu bán nguyệt `capInset = 48px` + thị phần #1 VN + giá ~900k**, còn `Band 9 Pro` khóa chặt **vực gãy OOM không thể giả lập trên AIoT-IDE** (`161.280 px` = `1,71×` Band 9 trên cùng `16 MB PSRAM` + `DPR = 2.1` + tỷ lệ thuôn `0.70`). Mua cả 2 máy chỉ **~2,4 triệu VNĐ** — rẻ hơn 1 chiếc Watch S4 hơn 1 triệu nhưng triệt tiêu 100% rủi ro OOM/layout trên cả 9 model!

### 2.2. Huawei Lite Wearable (12 Model)
| Ứng viên | C1 (/25) | C2 (/25) | C3 (/20) | C4 (/15) | C5 (/15) | **TỔNG** | Quyết định |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`Huawei Watch Fit 5`** (`408×480`, HOS 5/6 Lite, ~2,50–2,99tr) | **23** | **23** | **19** | **14** | **15** | **94** | **ANCHOR #1 (Chính)** |
| `Huawei Watch Fit 4` (`408×480`, HOS 5.1 Lite, ~2,50–3,00tr) | 21 | 22 | 19 | 13 | 15 | **90** | Loại *(giá ngang Fit 5 nhưng không test được runtime HOS 6 siết chặt của Fit 5/GT 7)* |
| **`Huawei Watch GT 5`** (`466×466`, HOS 5.0 Lite, ~4,50–5,00tr) | **22** | **23** | **19** | **14** | **11** | **89** | **Tùy chọn QA #2 (Mặt tròn + HOS 5 ngược)** |
| `Huawei Watch GT 4` (`466×466`, HOS 4→5, ngừng KD rộng) | 22 | 20 | 19 | 12 | 7 | **80** | Loại *(đã ngừng kinh doanh mới ở chuỗi lớn VN)* |

- **Lý do chốt `Huawei Watch Fit 5` (94/100):** Đánh trúng trực diện 2 lỗi sống còn nhất trên Lite Wearable (**OOM đen màn hình Fit 5** & **treo cứng khởi chạy Fit 5 Pro**), xác minh đúng chuẩn `screenWindow: ["408*480"]`, kiểm tra xoay ngang `480×408` + Split-View, và tại VN giá bán chính hãng **2,50 – 2,99 triệu VNĐ** (ngang Fit 4, rẻ hơn GT 5 ~2 triệu). Vì đồng hồ Lite không xuất console log, mọi căn chỉnh `466×466` đều kiểm trên **DevEco Lite Simulator**, nên **1 máy `Fit 5` đủ phát triển cho cả 12 mẫu Lite** (chỉ mua thêm `GT 5` ở pha QA tiền phát hành nếu muốn đo nắng 12h + tương thích ngược `compatible: 6` trên HOS 5).

### 2.3. Amazfit Zepp OS 5.0 (14 Model / 15 SKU)
| Ứng viên | C1 (/25) | C2 (/25) | C3 (/20) | C4 (/15) | C5 (/15) | **TỔNG** | Quyết định |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`Amazfit Bip 6`** (`390×450`, `R=86`, API 4.2, 2 nút, 512MB, ~2,10–2,30tr) | **23** | **24** | **19** | **14** | **15** | **95** | **ANCHOR #1 (Chính)** |
| **`Amazfit Active 2 (Round)`** (`466×466`, API 4.2, 2 nút, ~2,40–2,50tr) | **22** | **24** | **20** | **14** | **14** | **94** | **Tùy chọn QA #2 (Mặt tròn đại diện 11/14 mẫu)** |
| `Amazfit Active 2 (Square)` (`390×450`, `R=86`, API 4.2, ~2,99–3,99tr) | 23 | 24 | 19 | 12 | 12 | **90** | Loại *(cùng màn & API với Bip 6 nhưng đắt hơn ~1–1,5tr)* |
| `Amazfit Balance 2` (`480×480`, 64MB PSRAM, 32GB, crown, ~7,30–8,30tr) | 16 | 24 | 19 | 12 | 7 | **78** | Loại *(có crown đặc quyền, màn thoáng 480px, đắt gấp 3,5× Bip 6)* |
| `Amazfit T-Rex 3 Pro` (`466/480`, 64MB PSRAM, 32GB, 4 nút, ~9,99–13,99tr) | 16 | 24 | 18 | 10 | 4 | **72** | Loại *(4 nút đặc quyền dễ làm dev viết phụ thuộc hỏng trên Bip 6/Active 2, giá quá cao)* |

- **Lý do chốt `Amazfit Bip 6` (95/100):** Đứng đúng sàn của 4 trục thật (`512 MB` flash, API `4.2`, 2 nút không crown, bo góc sâu `R=86 px` + nhạy cảm nhất với 3 lệnh `@zos/display` giữ sống Foreground Page cho `mstConnect`), giá thấp nhất toàn dải (**2,10–2,30 triệu VNĐ**). *Lưu ý QA bắt buộc:* Nếu máy mua mới 2026 là lô `v2.0 (64 MB PSRAM)`, phải khóa ngân sách JS heap bằng `@zos/app` `getPerformance('memory') ≤ 1,5–2 MB` để bảo vệ 100% người dùng lô `v1.0 (32 MB)`. Thêm `Active 2 Round` (~2,45tr) ở pha QA cho tổng cặp ~4,7tr (vẫn rẻ hơn 1 chiếc Balance 2 ~3 triệu!).

### 2.4. Garmin Connect IQ
| Ứng viên | C1 (/25) | C2 (/25) | C3 (/20) | C4 (/15) | C5 (/15) | **TỔNG** | Quyết định |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`Garmin Forerunner 165`** (`390×390` AMOLED, 768KB, 5 nút+touch, ~3,99–4,99tr) | **23** | **24** | **19** | **15** | **15** | **96** | **ANCHOR #1 (DUY NHẤT — ĐỦ!)** |
| `Garmin Forerunner 265` (`416×416` AMOLED, 768KB, 5 nút+touch, ~9,10–9,50tr) | 21 | 24 | 19 | 15 | 9 | **88** | Loại *(đắt gấp đôi ~9,3tr, màn thoáng hơn `416px`, không mở thêm vùng test SDK nào)* |
| `Garmin Venu 3` (`454×454` AMOLED, 768KB, 3 nút [giữa khóa]+touch, ~9,8–10,2tr) | 16 | 23 | 18 | 13 | 7 | **77** | Loại *(màn quá lớn `454px` + mất phím giữa `CIQQA-3734`, không test được 5 nút)* |
| `Garmin Fenix 7` (`260×260` MIP 64 màu, 768KB, 5 nút+touch, ~15–18tr mới) | 18 | 22 | 18 | 12 | 6 | **76** | Loại *(MIP **không bao giờ ném `BacklightOnTooLongException`** → cực nguy hiểm khi port lên AMOLED!)* |

- **Lý do chốt `Garmin Forerunner 165` (96/100 — 1 máy duy nhất là đủ):** Màn AMOLED nhỏ nhất dải hiện đại (`390×390`), bắt sống `BacklightOnTooLongException` trên phần cứng thật, đủ cả **5 phím cứng + cảm ứng** (test song song luồng đi mưa / FR 255 / Fenix lẫn luồng cảm ứng Venu 3 / Venu Sq 2), giá chỉ **3,99–4,99 triệu VNĐ** (tiết kiệm 4,5–13 triệu). Ghi chú: `FR 165` thiếu Gyroscope (không ảnh hưởng UWP-NAV vì ZUPT chạy trên Phone; chỉ cần guard `has :gyro`).

---

## PHẦN 3: MA TRẬN CÔNG SỨC PORTING ĐẦY ĐỦ (ANCHOR → TOÀN BỘ 38+ MODEL + GARMIN VN)

**Phân loại 3 Mức độ Porting:**
- **Mức A (`0 dòng code`):** Chỉ thêm file `profiles/<vendor>/<model>.json`, bổ sung `deviceSource` (`app.json`) hoặc `<iq:product>` (`manifest.xml`), chạy Golden Trace + Simulator check. *(~0,5 – 2 giờ / model)*
- **Mức B (`Chỉ chỉnh Layout Token / CSS / Resource Jungle / Input Map`):** Giữ nguyên 100% logic giao thức/FSM; chỉ thêm token kích thước, `@media` CSS, `monkey.jungle` resource hoặc ánh xạ thêm phím cứng/crown. *(~0,5 – 1,5 ngày / model)*
- **Mức C (`Phải tách Nhánh / Build / Adapter riêng do Vực gãy RAM / OS / Protocol`):** Cần target build tách biệt, cắt tính năng xuống Tier 0, hoặc tách project SDK/adapter độc lập. *(~2 – 10 ngày tùy vực gãy)*

### 3.1. Xiaomi Vela (9 Model — Anchor: `Smart Band 9` + Bench #2: `Smart Band 9 Pro`)
| # | Model đích | Độ phân giải / Hình dáng | Gói `.rpk` | Mức Port | Ước lượng | `% Shared Code` | Danh sách Bẫy hay chết nhất (Top Traps) |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 1 | **`Smart Band 9`** *(Anchor)* | `192×490` Capsule | `capsule.rpk` | **Baseline** | — | 100% | Hẹp `192px`, `capInset=48px`, LVGL phân mảnh 150km, xung đột Mi Fitness, FW CN thiếu dấu VN. |
| 2 | **`Smart Band 10`** | `212×520` Capsule | `capsule.rpk` | **Mức A** | `1–2 giờ` | **~99%** | `capInset` tăng `48→53px`; 1 ảnh full `212×520` ăn `430,6 KiB` nên phải khóa Partial Viewport `176×200`. |
| 3 | **`Smart Band 11`** | `212×520` Capsule | `capsule.rpk` | **Mức A → C?** | `2 giờ` *(+1 ngày nếu CPC2)* | **~98%** | **Bẫy 2026:** Kiểm tra PoC-H1 xem FW Band 11 có giữ cài `.rpk` MASS hay siết sang **`.canopus` CPC2**; bỏ qua bản Band 11 Active TFT `172×320`. |
| 4 | **`Smart Band 9 Pro`** *(Bench #2)* | `336×480` Rect `0.70` | `band-pro.rpk` | **Mức B → C (Build riêng)** | `1–1,5 ngày` | **~92%** | **BẪY CHẾT #1:** Cùng `16 MB PSRAM` nuôi `1,71×` số pixel → OOM reboot lúc `onInit()` nếu không áp `Vela Safe-Boot < 50ms` + khóa Partial Viewport `≤ 220×220` + `designWidth: 336` + chú ý **`DPR = 2.1`**. |
| 5 | **`Smart Band 10 Pro`** (`M2552B1`) | `336×480` Rect `0.70` | `band-pro.rpk` | **Mức A** *(từ 9 Pro)* | `1–2 giờ` | **~99%** | Đã chứng minh chạy ổn BLE V2 iOS (`freeband`, FW `3.201.026`); kiểm tra `model_id` & độ sáng HBM 1500 nits. |
| 6 | **`Smart Band 8 Pro`** | `336×480` Rect `0.70` | `band-pro.rpk` | **Mức C (Transport)** | `0,5–1 ngày` | **~90%** | **CHỈ ANDROID!** Bị loại khỏi nhánh iOS BLE V2 (`AstroBox-Public#85`); phải chặn mềm trên UI iOS & đi riêng qua `xms-wearable` Android / SPP. |
| 7 | **`Redmi Watch 6`** | `432×514` Rect `0.84` | `watch.rpk` | **Mức B (Build `watch`)** | `0,5–1 ngày` | **~92%** | Dùng `designWidth: 432` (hoặc scale từ `466`) + `@media (shape: rect)` Split-View; không nhầm sang bản `Redmi Watch 6 Active/Lite` màn nhỏ/không chạy Vela chuẩn. |
| 8 | **`Xiaomi Watch S4`** (47/41mm) | `466×466` Round | `watch.rpk` | **Mức B (Build `watch`)** | `0,5–1 ngày` | **~92%** | `designWidth: 466`, `@media (shape: circle)` + dây cung an toàn `W_safe(y)`; cấm gọi `vibrator.start` (trả `Not supported` trên S4!). |
| 9 | **`Xiaomi Watch S5`** (46/41mm) | `480×480` / `466×466` Round | `watch.rpk` | **Mức A / B** *(+PoC CPC2)* | `2–4 giờ` | **~96%** | Chênh 3% (`480` vs `466`) tự scale theo `designWidth`; **tùy chọn** kích hoạt `vibrator.start` đa xung qua cờ compile/runtime guard (`has` check) mà không làm vỡ 8 mẫu kia; xác minh `.rpk` MASS vs `.canopus` CPC2 ở PoC-H1. |

### 3.2. Huawei (15 Model = 12 Lite Wearable `v1.0` + 3 Full HarmonyOS `v1.2` — Anchor: `Watch Fit 5`)
| # | Model đích | Độ phân giải / OS | Nhánh Code | Mức Port | Ước lượng | `% Shared Code` | Danh sách Bẫy hay chết nhất (Top Traps) |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 1 | **`WATCH FIT 5`** *(Anchor)* | `408×480` Rect (HOS 5/6 Lite) | `huawei-lite-js` | **Baseline** | — | 100% | `screenWindow: "408*480"` (không phải `"480*408"`), `apiVersion` Error 40/47 (dùng DevEco 3.1 + `compatible: 6`), OOM đen màn nếu vẽ raster, `Non-Blocking Safe-Boot < 50ms`, cấm ping nền khi `IDLE`. |
| 2 | **`WATCH FIT 5 Pro`** | `408×480` Rect (1.92", 3000 nits) | `huawei-lite-js` | **Mức A** | `0,5–1 giờ` | **100%** | **BẪY CHẾT:** Treo cứng phải giữ nút nguồn nếu gọi `P2pClient.ping()`/`registerReceiver()` đồng bộ trong `onInit()` → đã khóa sạch từ Anchor Fit 5! |
| 3 | **`WATCH FIT 4`** | `408×480` Rect (HOS 5.1 Lite) | `huawei-lite-js` | **Mức A** | `0,5–1 giờ` | **100%** | Cùng độ phân giải & `entry-rect` HAP; kiểm chứng `compatible: 6` cài sạch không báo Error 47. |
| 4 | **`WATCH FIT 4 Pro`** | `408×480` Rect | `huawei-lite-js` | **Mức A** | `0,5–1 giờ` | **100%** | Giống Fit 4; xác nhận nút xoay Haptic không xung đột `onBackPress`. |
| 5 | **`WATCH FIT 3`** | `408×480` Rect (HOS 4/5 Lite) | `huawei-lite-js` | **Mức A** | `1–2 giờ` | **~99%** | Kiểm chứng ngược `compatible: 6` (hoặc hạ `5` nếu Fit 3 FW cũ từ chối Error 47) & trần file JS `< 48 KB`/file. |
| 6 | **`WATCH GT 5`** *(QA #2 tùy chọn)* | `466×466` Round (HOS 5.0 Lite) | `huawei-lite-js` (`entry-round`) | **Mức B** | `0,5–1 ngày` | **~96%** | Dùng chung 100% `shared/` ES5; chỉ cần `entry-round` HAP (`circle`, `"466*466"`) + kiểm tra dây cung đỉnh `y=48` (`maxWidth=265px`) trên Lite Simulator & đo thực tế dưới nắng. |
| 7 | **`WATCH GT 5 Pro`** | `466×466` Round (46/42mm) | `huawei-lite-js` | **Mức A** *(từ GT 5)* | `0,5 giờ` | **100%** | Giống hệt GT 5 về màn hình & Wear Engine. |
| 8 | **`WATCH GT 6`** | `466×466` Round (46/41mm) | `huawei-lite-js` | **Mức A** *(từ GT 5)* | `0,5 giờ` | **100%** | Cùng `466*466` (`entry-round`); kiểm tra UDID debug Error 30 khi test máy thật. |
| 9 | **`WATCH GT 6 Pro`** | `466×466` Round (46mm) | `huawei-lite-js` | **Mức A** *(từ GT 5)* | `0,5 giờ` | **100%** | Giống GT 6. |
| 10 | **`WATCH GT 7`** | `466×466` Round (3000 nits, HOS 6.1) | `huawei-lite-js` | **Mức A** *(từ GT 5)* | `1 giờ` | **100%** | Xác minh giữ `Non-Blocking Safe-Boot` trên HOS 6.1 Lite. |
| 11 | **`WATCH GT 7 Pro`** | `466×466` Round (46mm) | `huawei-lite-js` | **Mức A** *(từ GT 5)* | `0,5 giờ` | **100%** | Giống GT 7. |
| 12 | **`WATCH GT 4`** | `466×466` Round (HOS 4→5 Lite) | `huawei-lite-js` | **Mức A / B** | `2–3 giờ` | **~99%** | **Bẫy GT 4:** Treo màn cam `Updating` nếu đẩy `sendFile` / cập nhật chậm qua BLE (đã cấm tuyệt đối `sendFile` khi dẫn đường!); kiểm chứng tương thích ngược `apiVersion.compatible`. |
| 13–15 | **`WATCH 5`, `WATCH 6`, `WATCH 6 Pro`** *(v1.2)* | `466×466` Round (Full HarmonyOS NEXT) | `huawei-next-arkts` | **Mức C (Tách Project ArkTS)** | `7–10 ngày` *(cả 3 mẫu cùng 1 build!)* | **~40% logic lõi** (`huawei-shared-core/`) + **100% tokens/SVG** | **VỰC GÃY TUYỆT ĐỐI:** Tách project Stage Model `module.json5` (DevEco 5+/6+), viết lại UI bằng ArkUI Declarative + `@kit.WearEngine`; phía Phone thêm phân nhánh `isNextGenDevice` (`RTS-AL00` → `watchPackageNameNext + watchAppId`). Sau khi xong `Watch 5`, port sang `Watch 6 / 6 Pro` chỉ là **Mức A (`1 giờ`)**! |

### 3.3. Amazfit Zepp OS 5.0 (14 Model / 15 SKU — Anchor: `Amazfit Bip 6`)
| # | Model đích | Độ phân giải / `R` / Phím / API | Target `app.json` | Mức Port | Ước lượng | `% Shared Code` | Danh sách Bẫy hay chết nhất (Top Traps) |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 1 | **`Bip 6`** *(Anchor)* | `390×450`, `R=86`, 2 nút, API 4.2 | `s-390` | **Baseline** | — | 100% | `mstConnect` bị loại khỏi `AppService` → buộc Foreground Page + `pauseDropWristScreenOff({ duration: 0 })` (KHÔNG truyền `true`!), bo góc `R=86` (`cornerInset=32px`), lô `v1.0 32MB` vs `v2.0 64MB PSRAM` (giữ heap `≤ 1,5–2 MB`). |
| 2 | **`Active 2 (Square)`** | `390×450`, `R=86`, 2 nút, API 4.2 | `s-390` | **Mức A** | `0,5 giờ` | **100%** | Trùng khớp 100% thông số màn/API/phím với Bip 6; thêm `deviceSource` `10223872..75`. |
| 3 | **`Bip Max`** | `432×514`, `R=106`, API 4.4 | `s-432` | **Mức B** | `2–3 giờ` | **~98%** | Bo góc siêu sâu **`R=106 px` (`cornerInset = 38 px`)** — dễ cắt badge đỉnh/đáy nếu dùng chung token `R=86`! Thêm target `s-432` (`deviceSource: 11206915`), giữ `minVersion: "4.2"`. |
| 4 | **`Active 2 (Round)`** *(QA #2 tùy chọn)* | `466×466`, 2 nút, API 4.2 | `r-466` | **Mức B** | `0,5 ngày` | **~95%** | Chuyển khuôn Round (`screenShape === 1`), bật hàm dây cung `W_safe(y)` trong `roundLayout`; lưu ý cũng có lô `32 MB` vs `64 MB` PSRAM. |
| 5 | **`Active Max`** | `480×480`, 2 nút, API 4.2 | `r-480` | **Mức A** *(từ Active 2 R)* | `0,5 giờ` | **~99%** | Chênh 3% (`480` vs `466`), `px()` tự scale pixel-perfect (`deviceSource: 10813697, 10813699`). |
| 6 | **`Balance 2`** | `480×480`, 2 nút + **Crown**, API 4.2 | `r-480` | **Mức B (Input)** | `2–3 giờ` | **~98%** | Thêm lắng nghe tùy chọn `@zos/interaction` `onDigitalCrown` cho Zoom bản đồ / cuộn bước rẽ (`deviceSource: 9568512..15`); không làm phụ thuộc bắt buộc. |
| 7 | **`Balance 2 XT`** | `480×480`, API 4.2+ | `r-480` | **Mức A** | `1 giờ` | **~99%** | Cần xác nhận chính xác `deviceSource` trên Zepp Developer Console. |
| 8 | **`Balance 3`** | `480×480`, 5 nút, API 4.4 | `r-480` | **Mức A / B** | `1–2 giờ` | **~99%** | Thêm `deviceSource` `11141376..79`; ánh xạ nút UP/DOWN dùng chung handler với dòng 4 nút. |
| 9 | **`Balance Ultra`** | `480×480`, 5 nút, API 4.4 | `r-480` | **Mức A** | `0,5 giờ` | **~99%** | Thêm `deviceSource` `11075840, 11075841`. |
| 10 | **`Cheetah 2 Pro`** | `466×466`, 4 nút, API 4.3 | `r-466` | **Mức A** *(sau map 4 nút)* | `0,5 giờ` | **~99%** | Thêm `deviceSource` `11010304..07`; dùng chung map 4 phím cứng với T-Rex 3 Pro. |
| 11 | **`Cheetah 2 Ultra`** | `480×480`, 4 nút, API 4.3 | `r-480` | **Mức A** | `0,5 giờ` | **~99%** | Thêm `deviceSource` `9961728, 9961729`. |
| 12 | **`T-Rex 3 Pro`** (44mm & 48mm) | `466×466` / `480×480`, **4 nút cứng**, API 4.2 | `r-466` + `r-480` | **Mức B (Input)** | `3–4 giờ` | **~97%** | Viết 1 lớp `key_map.js` dùng chung cho toàn bộ nhóm 4–5 nút (`UP/DOWN` = Zoom/Đổi chế độ, `SELECT` = Ghim camera, `BACK` long-press = Detach), trả `return true` trong `onKey` chặn thoát nhầm khi đeo găng tay! |
| 13 | **`T-Rex Ultra 2`** | `480×480`, 4 nút cứng, API 4.2 | `r-480` | **Mức A** *(từ T-Rex 3 Pro)* | `0,5 giờ` | **100%** | Thêm `deviceSource` `10879232..35`. |
| 14 | **`T-Rex Dual Solar`** | `466×466`, API 4.2+ | `r-466` | **Mức A** | `1 giờ` | **~99%** | Cần xác nhận `deviceSource` trên Zepp Console & kiểm tra độ tương phản nền sáng/tối. |

### 3.4. Garmin Connect IQ (12 Họ Phổ biến tại VN — Anchor: `Forerunner 165`)
| # | Model / Họ đích | Màn hình / RAM `watchApp` / Input | Nhánh `monkey.jungle` | Mức Port | Ước lượng | `% Shared Code` | Danh sách Bẫy hay chết nhất (Top Traps) |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 1 | **`Forerunner 165 / 165M`** *(Anchor)* | `390×390` AMOLED, `768 KB`, 5 nút+touch, CIQ 5.0 | `standard-round` | **Baseline** | — | 100% | `BacklightOnTooLongException` (~60s), `BLE_QUEUE_FULL (-101)`, iOS `willRestoreState` không tự chạy, không có `NSData` trên iOS, thiếu `dc.drawPolyline()`, **không có Gyroscope** (guard `has :gyro`). |
| 2 | **`Vivoactive 5`** | `390×390` AMOLED, `768 KB`, **2 nút+touch** | `standard-round` | **Mức A / B** | `2 giờ` | **~99%** | Cùng `390×390`! Kiểm chứng 100% thao tác không phụ thuộc nút UP/DOWN/MENU cứng (dùng vuốt/chạm trên Simulator). |
| 3 | **`Forerunner 265 / 265S`** | `416×416` / `360×360` AMOLED, `768 KB`, 5 nút+touch | `standard-round` | **Mức A** | `1 giờ` | **100%** | Thêm `<iq:product>`; kiểm tra co giãn `%` trên `265S` (`360px` nhỏ hơn Anchor `390px` 8%). |
| 4 | **`Forerunner 965`** | `454×454` AMOLED, `768 KB`, 5 nút+touch, watchdog 240k | `standard-round` | **Mức A** | `0,5 giờ` | **100%** | Scale tuyến tính từ `390→454`; kiểm tra font bucket `.fnt` lớn hơn cho sắc nét. |
| 5 | **`Venu 3 / 3S`** | `454×454` / `416×416` AMOLED, `768 KB`, **3 nút (giữa khóa)**+touch | `standard-round` | **Mức B (Input)** | `2–3 giờ` | **~98%** | **Bẫy `CIQQA-3734`:** Phím giữa bị firmware chiếm độc quyền, không phát `onKey()` → cấm gán hành động cho phím giữa, dùng 2 phím trên/dưới + chạm/vuốt! |
| 6 | **`Epix Gen 2 / Fenix 8 AMOLED`** | `416×416` / `454×454` AMOLED, `768 KB`, 5 nút+touch | `standard-round` | **Mức A** | `1 giờ` | **100%** | Cùng 5 nút + cảm ứng + AMOLED như Anchor `FR 165`. |
| 7 | **`Venu Sq 2 / Sq 2 Music`** | `320×360` **Rect** AMOLED, `768 KB`, 2 nút+touch | `standard-rect` | **Mức B** | `0,5–1 ngày` | **~94%** | Khuôn `SCREEN_SHAPE_RECTANGLE` (`320×360`), dùng nhánh Split-View Rect + 2 nút + cảm ứng qua `monkey.jungle` `rectangle.excludeAnnotations = roundlayout`. |
| 8 | **`Fenix 7 / 7S / 7X / 7 Pro`** | `240/260/280` **MIP 64 màu**, `768 KB`, 5 nút+touch | `standard-mip` | **Mức B** | `0,5 ngày` | **~95%** | Bảng màu rút gọn 64-color MIP (cấm gradient mờ, dùng màu tương phản mạnh `#FFFFFF/#000000/#FF0000/#00FF00/#FFFF00`) + bucket font `.fnt` nhỏ hơn cho `240–280px`. |
| 9 | **`Forerunner 255 / 255S / 255M`** | `260/218` MIP 64 màu, **5 nút KHÔNG cảm ứng**, **`watchdog 120k`** | `standard-mip` | **Mức B** | `0,5 ngày` | **~95%** | **2 bẫy quan trọng:** (a) Không cảm ứng → mọi thao tác phải chạy 100% bằng 5 phím cứng; (b) `watchdogCount = 120,000` (giữ `onUpdate() < 80k` ops) & xác minh `compiler.json` `memoryLimit` bản Non-Music (`512` vs `768 KB`) + kiểm chữ trên `255S` (`218×218`). |
| 10 | **`Fenix 6 Pro / 6X Pro`** | `260/280` MIP 64 màu, **CIQ 3.x**, 5 nút KHÔNG cảm ứng | `legacy-ciq3` | **Mức B** | `0,5–1 ngày` | **~93%** | API CIQ 3.x không có `Graphics.createBufferedBitmap` → bọc `has :createBufferedBitmap` fallback `new Graphics.BufferedBitmap` hoặc vẽ thẳng lên `dc`. |
| 11 | **`Forerunner 55`** | `208×208` MIP 64 màu, **`128 KB`**, CIQ 3.4, 5 nút | `lowmem` | **Mức C (`source-lowmem`)** | `1,5–2 ngày` | **~65%** | **Vực gãy RAM `128 KB`:** Loại bỏ hoàn toàn `.fnt` VN & Vector Map qua `monkey.jungle` `excludeAnnotations = highmem;vnfont;vector`; chỉ giữ Tier 0 HUD + `CAP_VN_UTF8_NATIVE = 0` (ASCII). |
| 12 | **`Instinct 2 / 2S / 2X / 3 Mono`** | `176×176` **1-bit Mono MIP**, **`96 KB`**, 5 nút | `lowmem-mono` | **Mức C (`source-lowmem`)** | `1–1,5 ngày` *(từ FR 55)* | **~60%** | **Vực gãy cực đại (`96 KB` + 1-bit Đen/Trắng + mắt phụ `subscreen`):** Chỉ vẽ đơn sắc đen/trắng, trừ vùng vòng tròn mắt phụ góc trên phải (`WatchUi.getSubscreen()`), peak RAM `< 75 KB`. |

---

## PHẦN 4: KIẾN TRÚC CODEBASE CHUẨN HÓA (`shared/` vs `targets/`) TƯƠNG THÍCH 100% VỚI 6-LANE WORKTREE & 4 ISOLATION GATES

Để code **1 lần → tự động build ra 38+ model trên CI** mà **KHÔNG vi phạm ranh giới 6-Lane Worktree (`AG-0..AG-5`) và 4 Isolation Gates** tại [design-spec-v1.md](design-spec-v1.md#L170-L178), chuẩn hóa cây thư mục `watches/` như sau:

```text
watches/
├── WATCH_ARTIFACTS_SHA256.txt              # Hash niêm phong toàn bộ .rpk / .hap / .zab / .iq
│
├── xiaomi-vela/                            # [v1.0 • Lane AG-5 • Module M12] — 1 Codebase → 3 gói .rpk!
│   ├── quickapp.config.js                  # conditional-compilation-webpack-plugin + --enable-jsc
│   ├── scripts/build-target.mjs            # --target=capsule|bandpro|watch → sinh manifest.json + lọc asset
│   ├── shared/                             # ~92-98% code dùng chung cả 9 mẫu Xiaomi
│   │   ├── core/{uwp_decoder.js, nav_fsm.js, countdown.js, watchdog.js, haptic_emu.js}
│   │   ├── transport/interconnect_client.js # Safe-Boot <50ms, double-buffer m0/m1.png, trip_id fencing
│   │   ├── layout/{safe_area.js, root_rotation.js, styles.base.css}
│   │   └── pages/{wait, nav, radar, media, call_banner}.ux  # Cú pháp <!-- if true: process.env.TARGET === ... -->
│   └── targets/                            # Chỉ chứa template manifest + token kích thước + 1 bucket icon PNG
│       ├── capsule/   {manifest.tmpl.json (designWidth:192), tokens.json, assets-76px/}  → dist/capsule.rpk
│       ├── bandpro/   {manifest.tmpl.json (designWidth:336), tokens.json, assets-128px/} → dist/band-pro.rpk
│       └── watch/     {manifest.tmpl.json (designWidth:466), tokens.json, assets-144px/} → dist/watch.rpk
│
├── huawei-shared-core/                     # [v1.0+v1.2 • Pure ArkTS-Safe Strict TS • NO SDK imports!]
│   ├── src/{uwp_decoder.ts, nav_fsm.ts, countdown.ts, safe_area.ts, haptic_patterns.ts}
│   └── scripts/emit-dual.mjs               # (1) tsc --target ES5 --noHelpers → huawei-lite-js/shared/generated/
│                                           # (2) sync .ets → huawei-next-arkts/entry/src/main/ets/core/
│
├── huawei-lite-js/                         # [v1.0 • Lane AG-5 • Module M13 • DevEco Studio 3.1 / FA Model]
│   ├── shared/                             # 100% dùng chung cho cả 12 mẫu GT 4–7 Pro & Fit 3–5 Pro
│   │   ├── generated/                      # Output ES5.1 thuần từ huawei-shared-core (0 token ES6!)
│   │   ├── transport/wearengine_adapter.js # wearengine.js Base64 <1024B, Safe-Boot setTimeout(200)
│   │   ├── renderer/vector_canvas_1hz.js   # Vector Int8 1Hz (<20KB RAM) + sin/cos LUT ES5
│   │   └── ui/layout_engine.js             # computeLayout(W, H, shape) chạy 1 lần trong onInit()
│   └── targets/                            # 2 Thin Entry HAP modules đóng gói thành 1 App Pack (.app)
│       ├── entry-rect/  config.json (rect, "408*480", compatible:6) + thin pages → Fit 3–5 Pro
│       └── entry-round/ config.json (circle, "466*466", compatible:6) + thin pages → GT 4–7 Pro
│
├── huawei-next-arkts/                      # [v1.2 • Module M14 • DevEco 5+/6+ Stage Model • Tách cứng M13!]
│   └── entry/src/main/{module.json5, ets/core/ (sync từ huawei-shared-core), ets/wear_engine/, ets/pages/}
│
├── amazfit-zeppos/                         # [v1.1 • Module M14 • Zeus CLI → 1 gói .zab duy nhất cho 14 mẫu!]
│   ├── app.json                            # 4 targets (s-390, s-432, r-466, r-480) + đủ deviceSource + minVersion 4.2
│   ├── shared/
│   │   ├── core/{uwp_decoder.js, nav_fsm.js, countdown.js, heap_guard.js (@zos/app getPerformance)}
│   │   ├── ble/direct_ble_master.js        # @silver-zepp/easy-ble (MIT), chạy 100% trong Foreground Page!
│   │   ├── power/display_keepalive.js      # setPageBrightTime + pauseDropWristScreenOff({duration:0}) + setWakeUpRelaunch
│   │   ├── input/key_crown_router.js       # Sàn 2 nút + mở rộng 4–5 nút (T-Rex/Balance 3) + Crown (Balance 2)
│   │   └── renderer/{vector_canvas.js (≤3 layers), safe_area.js, root_rotation.js}
│   ├── page/{nav_foreground.js, radar.js, media.js}
│   └── assets/{s-390/, s-432/, r-466/, r-480/}  # Chỉ chứa icon bucket & cornerRadiusPx token
│
└── garmin-monkeyc/                         # [v1.1 • Module M14 • Monkey C SDK → 1 gói .iq duy nhất!]
    ├── manifest.xml                        # <iq:products> (12+ họ), minApiLevel="3.4.0"
    ├── monkey.jungle                       # Phân nhánh excludeAnnotations: standard-round / standard-rect / standard-mip / lowmem
    ├── source-shared/                      # UWP Array<Number> decoder, Pure RAM FSM, Watchdog, Backlight try/catch
    ├── source-standard/                    # Vector Route Radar (dc.drawLine phẳng, <80k ops), Bitmap VN Font loader
    ├── source-lowmem/                      # Tier 0 HUD siêu nhẹ (<75 KB RAM) cho Instinct 2 (96KB) & FR 55 (128KB)
    └── resources/{base/, round/, rect/, mip64/, fonts-vn-small/, fonts-vn-large/}
```

### Đồng bộ 100% với 6-Lane Worktree & 4 Isolation Gates ([design-spec-v1.md](design-spec-v1.md#L240-L274))
1. **Tương thích `AG-5` (`lane/watches-v1`) & `modules.json`:**
   - Write Scope của `AG-5`: `watches/xiaomi-vela/**`, `watches/huawei-shared-core/**`, `watches/huawei-lite-js/**`, `shared_status/LANE_WATCHES.md` (hoặc tách `AG-5A` Xiaomi & `AG-5B` Huawei với 0 xung đột file!).
   - Đồ thị DAG trong `modules.json` giữ sạch không vòng: `M12 (xiaomi-vela) → M01 (contracts)`; `M13 (huawei-lite-js) → huawei-shared-core → M01`; `M14 (huawei-next-arkts, amazfit, garmin) → huawei-shared-core (chỉ riêng ArkTS) + M01`; **`M13` và `M14` tuyệt đối không import lẫn nhau** → thỏa mãn nguyên vẹn `CrossVendorIsolationGate`.
2. **Bổ sung 4 Luật Tĩnh mới cho `WatchSafetyTokenScanGate`:**
   - *Xiaomi Vela:* Bắt buộc `deviceTypeList` chỉ chứa `"watch"` (cấm `"band"` trong `manifest.json`), bắt buộc có `hapjs.permission.DEVICE_INFO`, cấm dùng chung `designWidth: 466` cho `capsule`/`bandpro`.
   - *Huawei Lite JS:* Cấm `screenWindow` chứa `"480*408"` (bắt buộc `"408*480"`), cấm `compileSdkVersion` / `60101024` của DevEco 6.x trong `config.json`, khóa `apiVersion.compatible <= 6` (hoặc ngưỡng chốt PoC-H2).
   - *Amazfit Zepp OS:* **HARD FAIL** nếu phát hiện `mstConnect`/`mstStartScan` trong thư mục `app-service/`, hoặc phát hiện **`pauseDropWristScreenOff(true)`** (bắt buộc truyền object `{ duration: ... }`), hoặc `minVersion > "4.2"`.
   - *Garmin Monkey C:* Bắt buộc `try/catch (e instanceof Attention.BacklightOnTooLongException)` quanh `Attention.backlight`, cấm `dc.drawPolyline`, cấm gọi `.gyro` không có `has :gyro`, cấm ánh xạ cứng phím giữa Venu 3.
3. **CI Matrix Build Tự động (1 lệnh / GitHub Actions):**
   - `xiaomi-vela`: Ma trận 3 jobs (`capsule`, `bandpro`, `watch`) chạy `build-target.mjs --enable-jsc` → kiểm kích thước `.rpk` & cập nhật `WATCH_ARTIFACTS_SHA256.txt`.
   - `huawei-lite-js`: Chạy `emit-dual.mjs` → quét ES5-only (`acorn --ecma5`) → build 2 entry HAP (`entry-rect`, `entry-round`) bằng runner SDK Lite cố định → đóng `.app`.
   - `amazfit-zeppos`: `zeus build` → xuất 1 `.zab` + kiểm tra JSON schema đủ `deviceSource` cho toàn bộ 14 mẫu.
   - `garmin-monkeyc`: `monkeyc -e` (export `.iq`) + chạy smoke test trên 4 profile (`fr165`, `venusq2`, `fr255`, `instinct2`) kiểm peak RAM & `watchdogCount`.

---

## PHẦN 5: DANH SÁCH & DỰ TOÁN MUA SẮM PHẦN CỨNG GOLDEN BENCH (VNĐ)

*(Đã đồng bộ vào [design-spec-v1.md](design-spec-v1.md#L250-L253) v1.2 — tiết kiệm **~7 triệu VNĐ** so với danh sách ban đầu mà vẫn khóa chặt 100% vực gãy thực tế!)*

### 5.1. Đợt 1 — Phát hành `v1.0` (Xiaomi Vela 9 Model + Huawei Lite 12 Model)
| Hạng mục | Thiết bị | Mức độ | Vai trò kiểm chứng không thể thay thế | Giá VN tham khảo (CellphoneS / TGDD / Chính hãng) |
| :--- | :--- | :---: | :--- | :---: |
| **Xiaomi #1 (Anchor)** | **`Xiaomi Smart Band 9`** *(bản Global)* | **Bắt buộc** | Màn hẹp nhất `192×490`, Capsule `capInset=48px`, `16 MB PSRAM`, BLE V2 iOS + 4h Endurance Soak Test. | **850.000 – 990.000 đ** |
| **Xiaomi #2 (Vực gãy OOM)** | **`Xiaomi Smart Band 9 Pro`** | **Bắt buộc** | Khóa vực gãy OOM không giả lập được (`336×480` = `1,71×` pixel trên cùng `16 MB PSRAM` + `DPR 2.1` + Rect `0.70`). | **1.400.000 – 1.650.000 đ** |
| **Huawei #1 (Anchor)** | **`Huawei Watch Fit 5`** *(Tiêu chuẩn)* | **Bắt buộc** | Runtime HOS 5/6 Lite gắt nhất, khóa treo khởi chạy & OOM `<canvas>`, `"408*480"`, Wear Engine iOS + Android. | **2.500.000 – 2.990.000 đ** |
| **TỔNG ĐỢT 1 — GÓI TỐI THIỂU (3 đồng hồ)** | **Đủ code & release `v1.0` (21 model)** | — | **100% vực gãy chí mạng được khóa trên máy thật** | **4.750.000 – 5.630.000 đ** *(~5,2 tr)* |
| *Tùy chọn QA Đợt 1* | *`Huawei Watch GT 5` (46mm)* | *Khuyến nghị QA* | Đo thực tế mặt tròn `466×466` dưới nắng 12h + tương thích ngược HOS 5.0 (`compatible: 6`). | *4.500.000 – 5.000.000 đ* |
| *Tùy chọn QA Đợt 1* | *`Xiaomi Smart Band 10/11` (xách tay CN)* | *Khuyến nghị PoC* | Test font tiếng Việt FW nội địa CN + kiểm `.rpk` MASS vs `.canopus` CPC2 (hoặc mượn cộng đồng lúc chạy PoC-H1). | *1.100.000 – 1.400.000 đ* |

### 5.2. Đợt 2 — Phát hành `v1.1` (Amazfit 14 Model + Garmin Connect IQ)
| Hạng mục | Thiết bị | Mức độ | Vai trò kiểm chứng không thể thay thế | Giá VN tham khảo (CellphoneS / TGDD / An Tiến) |
| :--- | :--- | :---: | :--- | :---: |
| **Amazfit #1 (Anchor)** | **`Amazfit Bip 6`** | **Bắt buộc** | Sàn `512 MB` flash, API 4.2, 2 nút, bo góc sâu `R=86 px`, khóa bệnh tắt màn & Foreground `mstConnect` ↔ iPhone khóa 45p. | **2.100.000 – 2.300.000 đ** |
| **Garmin #1 (Anchor)** | **`Garmin Forerunner 165`** *(bản Tiêu chuẩn — không cần Music)* | **Bắt buộc** | Màn AMOLED chặt nhất `390×390`, bắt sống `BacklightOnTooLongException`, đủ 5 nút + touch, `ConnectIQ.xcframework` iOS nền. *(Tiết kiệm ~4,8tr so với FR 265!)* | **3.990.000 – 4.990.000 đ** |
| **TỔNG ĐỢT 2 — GÓI TỐI THIỂU (2 đồng hồ)** | **Đủ code & release `v1.1` (Amazfit + Garmin)** | — | **Khóa 100% giao thức BLE & AMOLED thực máy** | **6.090.000 – 7.290.000 đ** *(~6,7 tr)* |
| *Tùy chọn QA Đợt 2* | *`Amazfit Active 2 (Round)` (Silicone)* | *Khuyến nghị QA* | Kiểm chứng vật lý mặt tròn `466×466` đại diện 11/14 mẫu Amazfit; tổng cặp `Bip 6 + Active 2 R` chỉ ~4,7tr! | *2.400.000 – 2.500.000 đ* |

### 5.3. Tổng hợp Ngân sách Golden Bench (2 Đợt + Lưu ý Điện thoại Test)
- **Gói Tối thiểu Chuẩn Vàng (5 đồng hồ — Đợt 1 + Đợt 2):** **10.840.000 – 12.920.000 VNĐ** *(trung bình **~11,9 triệu VNĐ**)* — đủ khóa toàn bộ vực gãy không thể giả lập trên cả 4 hãng!
- **Gói Mở rộng QA Tiền phát hành (7–8 đồng hồ — thêm `GT 5`, `Active 2 Round`, ± 1 Band CN):** **18.840.000 – 21.820.000 VNĐ** *(trung bình **~20,3 triệu VNĐ**)*.
- **Lưu ý Điện thoại đi kèm Bench (ưu tiên tận dụng máy sẵn có hoặc mua máy cũ):**
  1. **1 iPhone iOS 17/18 RAM 4–6 GB** *(VD: iPhone 12/13/14 cũ ~6–9tr)* — **chọn máy RAM 4–6 GB thay vì 16 Pro Max 8 GB** để tái hiện sớm lỗi iOS Jetsam giết nền `Huawei Health` và kiểm tra BLE V2 / `CBPeripheralManager` Overflow Area / `ConnectIQ.xcframework`.
  2. **1 Android GMS phổ biến (Samsung OneUI / Xiaomi Global)** — test Google Play Billing, `xms-wearable`, `NotificationListener` (Zalo/GMaps).
  3. **1 Android ROM Nội địa CN / ColorOS / OriginOS** *(VD: Oppo/Vivo/Xiaomi CN cũ ~3–4tr)* — test `com.mi.health`, Associated Launch ColorOS và nhánh Non-GMS Direct APK / AppGallery.

---

## PHẦN 6: DANH MỤC ĐỒNG BỘ ĐÍNH CHÍNH VÀO 3 TÀI LIỆU NỀN & CÁC CỔNG KIỂM CHỨNG CÒN MỞ

### 6.1. Năm Phát hiện Kỹ thuật Đã Đồng bộ Hoàn tất vào 3 Tài liệu Nền (`design-spec-v1.md` v1.2 — 18/12/2026)
1. **Huawei Lite Wearable `screenWindow` (`✅ Đã đồng bộ`):** Sửa `"480*408"` → **`"408*480"`** tại [research-vn-market-and-responsive-watch-ui.md](research-vn-market-and-responsive-watch-ui.md#L132-L141) và bổ sung quy định dùng **DevEco Studio 3.1 + `compatible: 6`** (2 entry HAP mỏng trong 1 `.app`).
2. **Zepp OS `AppService` & `pauseDropWristScreenOff` (`✅ Đã đồng bộ`):** Cập nhật lại tại [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md#L113-L119) và [design-spec-v1.md](design-spec-v1.md#L39): (a) Direct BLE `mstConnect` chạy 100% trong **Foreground Page** (vì `docs.zepp.com` loại trừ `mst*` khỏi `AppService`); (b) sửa chữ ký **`pauseDropWristScreenOff(true)` → `pauseDropWristScreenOff({ duration: 0 })`** + `resetDropWristScreenOff()`.
3. **Garmin RAM & Golden Bench (`✅ Đã đồng bộ`):** Sửa bậc heap `Forerunner 165 / Venu Sq 2 / Vivoactive 5` từ `256–512 KB` → **`768 KB` (`786,432 B`)** tại [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md#L173-L175); thay **`Garmin FR 265` → `Garmin Forerunner 165`** và cập nhật cặp Anchor `Band 9 + Band 9 Pro + Fit 5` tại [design-spec-v1.md](design-spec-v1.md#L250-L253).
4. **Cấu trúc `watches/` Single-Codebase (`✅ Đã đồng bộ`):** Hợp nhất `watches/xiaomi-vela-{capsule,bandpro,watch}/` thành **`watches/xiaomi-vela/{shared,targets}/`** và bổ sung **`watches/huawei-shared-core/`** tại [design-spec-v1.md](design-spec-v1.md#L170-L178).
5. **Bổ sung 4 Luật Tĩnh mới (`✅ Đã đồng bộ`):** Đưa đủ 4 nhóm luật tĩnh mới cho 4 hãng vào `WatchSafetyTokenScanGate` tại [design-spec-v1.md](design-spec-v1.md#L241-L245).

### 6.2. Năm Điểm Cần Xác minh Thực máy / SDK Cục bộ tại Gate 0 (PoC-H1..H4)
1. **PoC-H1 (Xiaomi 2026):** Kiểm tra trên máy thật `Band 11` / `Watch S5` xem firmware 2026 giữ cài `.rpk` qua MASS hay siết sang `.canopus` CPC2.
2. **PoC-H2 (Huawei Lite):** Xác minh với tài khoản Enterprise Developer xem `apiVersion.compatible: 6` có cài mượt trên cả `GT 4 / Fit 3` (HOS 4/5) lẫn `Fit 5 / GT 7` (HOS 5/6) không (hay cần hạ `5`), và kiểm tra duyệt AppGallery với 1 `.app` chứa 2 entry HAP.
3. **PoC-H3 (Amazfit `Bip 6`):** Đo pin thực tế 45 phút giữ sống Foreground Page (`mstConnect` + True-Black OLED `#000000` + `pauseDropWristScreenOff({ duration: 0 })`) và xác minh mốc pin 60% + nhận diện lô `32 MB` vs `64 MB` PSRAM qua `@zos/app` `getPerformance('memory')`; tra mã `deviceSource` cho `Balance 2 XT` và `T-Rex Dual Solar` trên Zepp Console.
4. **PoC-H4 (Garmin SDK cục bộ):** Cài Garmin SDK Manager và dump trực tiếp `compiler.json` + `simulator.json` của 12 họ thiết bị đích (đặc biệt xác nhận `fr255` Non-Music `watchApp` là `512 KB` hay `768 KB`) để sinh tự động `profiles/garmin/*.json`.
