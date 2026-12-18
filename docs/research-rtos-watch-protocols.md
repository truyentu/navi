# NGHIÊN CỨU CHUYÊN SÂU: GIAO THỨC, TRẦN PHẦN CỨNG, PHÁP LÝ & KIẾN TRÚC UNIFIED WIRE PROTOCOL CHO 4 HỆ SINH THÁI ĐỒNG HỒ RTOS (iOS & ANDROID)

**Phạm vi:** 4 hệ sinh thái đồng hồ & vòng đeo tay RTOS (**Xiaomi Vela**, **Amazfit Zepp OS**, **Huawei Lite Wearable & Full HarmonyOS**, **Garmin Connect IQ**) chạy song hành với ứng dụng điện thoại **iOS & Android** tại Việt Nam • **Tài liệu nền tham chiếu:** [gmap.md](../gmap.md) và [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md) • **Ngày kiểm chứng trực tiếp mã nguồn / SDK / iTunes Lookup API:** 17/12/2026.

---

## TÓM TẮT ĐIỀU HÀNH (EXECUTIVE SUMMARY)

Quá trình mổ xẻ trực tiếp **19 repository GitHub/Codeberg, gói npm, tài liệu SDK chính hãng và iTunes Lookup API** đã làm lộ diện **7 thực tế kỹ thuật then chốt** quyết định sống còn của kiến trúc đa hãng:

1. **Xiaomi Vela KHÔNG có `<canvas>`** (chỉ có `<image>`, `<div>`, `<text>`, `<progress>`, `<chart>`), còn **`@system.bluetooth.ble` và `vibrator.start(duration, interval, count)` CHỈ hỗ trợ duy nhất Xiaomi Watch S5**. Tuy nhiên, việc hỗ trợ **iPhone** là hoàn toàn khả thi bằng giao thức **Direct BLE V2 (`0xFE95`, `005E/005F`)** kết hợp đọc `authKey` cục bộ từ thư mục `Mi Fitness` qua `UIDocumentPicker` (không jailbreak, không đăng nhập Xiaomi Account) — đã có tiền lệ live hợp pháp trên Apple App Store (`AstroBox - Wearable Toolkit`, `id6785374105`, v2.2.7) và tham chiếu sạch bản quyền **Apache-2.0 (`LordierClaw/blueband-map`)** & **MIT (`cobanov/freeband`)**.
2. **Amazfit (100% model mục tiêu đã lên Zepp OS 5.0 / API 4.2–4.4):** **Direct BLE đảo vai** (Watch làm Central `@zos/ble` `mstConnect` ↔ Phone làm GATT Server `CBPeripheralManager`/`BluetoothGattServer`) là trục chính vượt trội (`< 150 ms`, 100% offline, không bị Zepp App chết nền trên iOS) so với `AppSideService` bridge — nhưng phải xử lý bẫy **Apple Overflow Area & RPA** (không auto-reconnect ngầm khi iPhone khóa màn hình) và tránh gọi `mstPair` (hay crash đồng hồ).
3. **Huawei (GT 4–7 / Fit 3–5 Lite Wearable vs Watch 5/6 Full HarmonyOS 5 NEXT):** Trần cứng `sendMessage` là **`1 KB (1024 B)`** tuần tự 1-in-flight (`1–2 msg/s`) → mọi gói Telemetry (`≤ 64 B`) và Vector Polyline (`200–600 B`) đều lọt gọn trong `sendMessage` (né được `sendFile` chậm và lỗi UTF-16 trên `wearengine.js`). Bắt buộc **tách 2 project Watch App độc lập** (Lite Wearable JS ES5.1 xung đột build với Full Wearable ArkTS), chỉ vẽ lại `<canvas>` Lite ở nhịp **1 Hz** (tránh OOM), và đăng ký **tài khoản Huawei Enterprise Developer** cho thương mại + Wear Engine iOS.
4. **Garmin Connect IQ:** Trên iOS, `ConnectIQ.xcframework` tự mở `CBCentralManager` nối trực tiếp đồng hồ (không proxy runtime qua Garmin Connect Mobile), nhưng SDK **không xử lý `willRestoreState`** (app phải tự lưu `IQDevice` và đăng ký lại khi launch) và **không hỗ trợ `NSData`** trong `sendMessage`. Trên Monkey C **KHÔNG tồn tại hàm `dc.drawPolyline()`** — bắt buộc dùng mảng phẳng `Array<Number>` + vòng lặp **`dc.drawLine()`**, bọc `try/catch` cho `Attention.backlight(true)` trên AMOLED (giới hạn ~60s `BacklightOnTooLongException`), và nhúng bitmap font tiếng Việt `.fnt+.png` (134 ký tự có dấu) trên máy RAM ≥ 256 KB.
5. **Bẫy pháp lý mã nguồn mở (License Compliance):** `AstroBox-NG` (**AGPL-3.0 + Section 7**), `Gadgetbridge` (**AGPL-3.0-or-later**), `starpath` (**GPL-3.0**) và toàn bộ repo `NONE` (*All Rights Reserved*: `NavigationIQ`, `WatchNav`, `MiBandGMaps`, `Nark`, `huawei-wear-engine-helper`, `LiteWearableMapDemo`) **TUYỆT ĐỐI CẤM copy/port code** vào sản phẩm thương mại đóng nguồn trên App Store; chỉ đọc dữ kiện giao thức theo chuẩn **Clean-Room** và ưu tiên tham chiếu các nguồn sạch **Apache-2.0 / MIT** (`blueband-map`, `freeband`, `easy-ble`, `Explore-In-HMOS`, `huaweicodelabs/WearEngine`).
6. **Giao thức thống nhất `UWP-NAV v1`:** Hợp nhất cả 4 hãng vào 1 chuẩn nhị phân Little-Endian duy nhất gồm **6 loại gói tin (`0x01`–`0x06`)**: `DeviceCapabilities Handshake` (`24 B`, kèm kiểm tra tương thích `watch_app_ver`) + `NavTelemetry 1 Hz` (`≤ 64 B`, MCU tự nội suy đếm ngược 4–5 Hz) + `VectorPolylineFrame Int8` (`200–600 B`, thay thế ảnh bitmap 20–50 KB trên Amazfit/Huawei/Garmin) + `MicroBitmapChunk` (`1,2–2,5 KB` PNG Partial Viewport double-buffer cho Xiaomi Vela) + `WatchEvent` (`14 B`, tách `Detach ≠ End Trip`, điều khiển nhạc & tắt chuông) + **`CallAlert` (`0x06`, ưu tiên P0 `< 200 ms`, lặp rung nội bộ cho Zalo/Messenger/Telegram thay thế CallBridge)**, vận hành qua **Hàng đợi Ưu tiên 3 Tầng Latest-Only Single-In-Flight**, **Watchdog 2 ngưỡng (5s/10s)** và **Self-Healing Auto-Reconnect**.
7. **Phân tầng hiển thị 3 Form Factor (Round / Rect / Capsule):** Quy toàn bộ >30 model đồng hồ về đúng 3 khuôn hình học (`Safe-Area`) với 3 tầng năng lực (`Tier 0 HUD` 100% máy → `Tier 1 Vector Canvas` → `Tier 2 Micro-Bitmap` có chọn lọc) và bộ mã rung 2 chế độ (*Hardware Sequence* vs *`setTimeout` Emulation*).

---

## PHẦN 1: MỔ XẺ CHUYÊN SÂU 4 HỆ SINH THÁI ĐỒNG HỒ RTOS (ĐÃ XÁC MINH MÃ NGUỒN)

### 1.1. Xiaomi Vela (`.rpk` — Smart Band 9/9 Pro/10/10 Pro/11, Redmi Watch 6, Watch S4/S5 & Ngoại lệ Band 8 Pro)

#### 1. Kết quả rà soát 8 repository thực tế
- **`AstralSightStudios/AstroBox-NG`** (396★, pushed `2026-12-16`, **AGPL-3.0 + Điều khoản bổ sung chữ ký/ghi công Section 7**, bản tiếng Trung làm chuẩn) + các module công khai `Core`, `Pb`, `Bluetooth`, `Account`:
  - **Đang live trên Apple App Store** (`AstroBox - Wearable Toolkit`, `id6785374105`, `bundleId: com.astralsight.astrobox`, v`2.2.7`, phát hành `2026-07-10`, cập nhật `2026-12-05`, xác minh trực tiếp qua `itunes.apple.com/lookup?id=6785374105`).
  - Xác minh trực tiếp mã Rust: `Core/src/constants.rs:1-3` (`fe95`, `005f` TX, `005e` RX); `Core/src/device/xiaomi/config.rs:10-11,53` (`chunk_size_spp = 666`, `chunk_size_ble = 244`, `MassConfig.max_batch_parts = 32`); `Core/src/device/xiaomi/components/thirdparty_app.rs:35-128` (`ThirdpartyAppSystem::send_phone_message`, `launch_app`, `handle_basic_info` tự trả `Status::Connected`); `Pb/protos/xiaomi/wear_thirdparty_app.proto:9-145` (`WearPacket.Type.THIRDPARTY_APP = 20`, field `22`).
  - **Phát hiện rủi ro định dạng mới:** `Core/src/device/xiaomi/components/install.rs:115` ghi rõ `"native .canopus packages require Canopus CPC2 staging, never MASS installation"` → cần theo dõi phân nhánh `.rpk` (MASS) vs `.canopus` (CPC2) trên các dòng Xiaomi 2026+.
- **`cobanov/freeband`** (33★, pushed `2026-11-16`, **MIT**): Swift thuần iOS, đo kiểm thực máy trên **iPhone + Smart Band 10 Pro (`M2552B1`, FW `3.201.026`)** và **Watch S1 Active (BLE V1)**. `findings.md`, `KeyStore.swift:39-142`, `docs/STAY-CONNECTED.md`, `docs/MIFITNESS-2026-11-13.md`, `ios/AppStore/listing.json` chứng minh đầy đủ quy trình BLE V2, đọc `authKey` offline từ thư mục `Mi Fitness` trên iPhone không jailbreak, và giữ phiên nền `bluetooth-central` + State Restoration trên iOS.
- **`LordierClaw/blueband-map`** (**Apache-2.0**, phát hiện từ `freeband/findings.md:26`): Dự án iOS Swift + Xiaomi Band 10 Vela `.rpk` xây riêng cho dẫn đường xe máy Việt Nam (**Vietmap Route v4**). Cung cấp đặc tả clean-room (`docs/protocol/third-party-app.md`, `docs/research/2026-10-10-subsecond-map-streaming.md`) và các số đo phần cứng Band 10 cực giá trị:
  - Trần envelope app `≤ 1024 B` (`940 B` planner, `512 B` reply từ Band).
  - 1 ảnh `212×520` giải mã RGBA tốn **`430,6 KiB` RAM** (`128×128` = `64 KiB`).
  - Truyền PNG liên tục dễ kẹt ACK (`4/18, 7/18, 3/18`) ngay cả với stop-and-wait (`ADR 0014-0016`) → phải giữ chunk `≤ 940 B`, xóa file cũ bằng `@system.file.delete`, retry giữ nguyên ID không xóa buffer, ưu tiên gói control trước chunk ảnh.
- **`Freeyourgadget/Gadgetbridge`** (2.093★ Codeberg, updated `2026-12-17`, **AGPL-3.0-or-later**): Đầy đủ Coordinator từ `MiBand8Pro` đến `MiBand11`, `RedmiWatch6`, `XiaomiWatchS4`, `XiaomiWatchS5`; `XiaomiRpkService.java:55-273` xác nhận chu trình `CMD_RPK_LIST(0)` → `CMD_RPK_INSTALL(1)` → `XiaomiDataUploadService.TYPE_RPK` → `CMD_RPK_INSTALLED(2)` và luồng tin nhắn `CMD_RPK_LAUNCH(4)` → `CMD_RPK_LAUNCHED(6)` → `CMD_RPK_MESSAGE(8)` → `CMD_RPK_SESSION_END(7)`.
- **`Nurdiansyah-Pratama/Navigation-For-Smartwatch` (WatchNav)** (0★, **NONE**): Watch S4 (`466×466`), dùng `@system.fetch` + `@system.request` qua HTTP local (`:18765`) tải ảnh JPEG `280×184` (`MapRenderer.java:33-34`) đổ vào `<image>` — xác nhận thực tế Vela không có `<canvas>`.
- **`andyching168/MiBandGMaps`** (0★, **NONE**): Band 9 (`192×490`), dùng `@system.interconnect` (`conn.onmessage`), `@system.brightness.setKeepScreenOn(true)` và hạ độ sáng còn `128/255` tiết kiệm pin.
- **`keep-patience/MiNavigateRing-Band11`** (0★, **MIT**): Target Band 11 NFC (`212×520`, mới kiểm chứng thực máy trên Band 9 NFC `FW 3.1.32`). `docs/sdk-provenance.md` xác minh SDK chính thức Android `xms-wearable-lib_1.4_release.aar` (không kèm file LICENSE trong gói ZIP Xiaomi); `README.md:56,62` xác nhận **`launchWearApp` không tự bật màn hình khi vòng đeo tay đang tắt**.
- **`oryonatan/xiaomi-band-development`** (37★, **MIT**): Tài liệu mở trang debug ẩn `com.xiaomi.xms.wearable.ui.debug.ThirdAppDebugFragment` của Mi Fitness quốc tế (`com.xiaomi.wearable`) bằng `app_process` qua ADB (`docs/deployment-real-device.md`).

#### 2. Cơ chế BLE V2, Mật mã Xác thực, `authKey` & Sideload `.rpk` trên iOS
1. **Kết nối & Đóng khung BLE V2 (`FE95` / `005E` / `005F`):**
   - Khi đồng hồ đã pair với iPhone qua Mi Fitness, nó **không quảng bá BLE** (`local_name` rỗng). App iOS gọi `CBCentralManager.retrieveConnectedPeripherals(withServices: [CBUUID(string: "FE95")])` để bám trực tiếp vào peripheral đã kết nối ở mức hệ điều hành (`freeband/findings.md:91, 238`).
   - Đăng ký Notify `005E` (CCCD `2902`), ghi `005F` bằng `.withoutResponse` theo `maximumWriteValueLength(for: .withoutResponse)` (iPhone đàm phán tới `512 B`; `AstroBox` chia chunk `244 B`).
   - Tầng Layer 1 dùng khung **SPP v2**: `a5 a5 | type(4b) | seq(u8) | len(u16 LE) | crc16_arc(u16 LE) | payload`. Bắt đầu bằng `START_SESSION_REQUEST` (`opcode=1, seq=0`, TLV `v01.00.00, max_frame=0xFC00, txWindow=32, timeout=10000ms`), chờ `START_SESSION_RESPONSE` (`opcode=2`).
2. **Xác thực & Mật mã (Xác minh chính xác từ `XiaomiAuthService.java:206-301, 376-402` & `freeband/findings.md:110-161`):**
   - **Bước 1 (Phone → Watch, kênh 1 plaintext):** `Command{type=1, subtype=26, appVerify{phoneNonce(16B)}}`.
   - **Bước 2 (Watch → Phone):** `subtype=26, deviceVerify{watchNonce(16B), hmac(32B)}`.
   - **Dẫn xuất khóa HKDF-SHA256 (RFC 5869):**
     - `salt = phoneNonce(16) || watchNonce(16)` (**32 bytes**)
     - `IKM = authKey(16)`
     - **`info = "miwear-auth"`** *(lưu ý: là `info`, KHÔNG phải `salt`!)*
     - `L = 64B` → `decKey[0..15]`, `encKey[16..31]`, `decNonce[32..35]`, `encNonce[36..39]`.
   - Kiểm tra `HMAC-SHA256(decKey, watchNonce || phoneNonce) == deviceVerify.hmac`.
   - **Bước 3 (Phone → Watch):** gửi `Command{1, 27}` chứa `encryptedNonces = HMAC-SHA256(encKey, phoneNonce || watchNonce)` và `encryptedDeviceInfo = AES-CCM(encKey, nonce12 = encNonce(4)||0u32||0u32 LE, tag 4B)` bọc `CompanionDevice{device_type = IOS(1), phoneName, app_capability = MINIMAL_THIRDPARTY_BITS}` — **cờ `device_type = 1 (IOS)` là điều kiện bắt buộc để đồng hồ giữ luồng BLE V2 thay vì chuyển Classic SPP**; đồng thời áp dụng nguyên tắc **`Least-Privilege app_capability`** (**TUYỆT ĐỐI KHÔNG gửi bừa `0xFFFFFFFF`** như một số mẫu mở, vì bitmask toàn `1` kích hoạt firmware Mi Band tự mọc ra icon **`Xiaomi SmartHub` / HyperConnect** lạ gây hoang mang cho người dùng — đo chốt chính xác bộ bit tối thiểu chỉ đủ cho `ThirdpartyApp + MASS` trong PoC #2!).
   - **Sau Bước 4 (`subtype=27` OK):** toàn bộ gói kênh Protobuf (channel 1, opcode 2) mã hóa **AES-128-CTR với `IV = encKey` (gửi) / `decKey` (nhận) trực tiếp**, bộ đếm reset về 0 cho từng gói. *(Lưu ý lập trình iOS: Apple CryptoKit không có AES-CTR và AES-CCM → dùng `CommonCrypto kCCModeCTR` cho AES-CTR và cài ~80 dòng AES-CCM trên AES-ECB hoặc dùng RustCrypto).*
3. **Lấy `authKey` chuẩn xác & Xác minh Cục bộ Bước 2 (Triệt tiêu lỗi *"Đồng hồ từ chối auth key trong log"*):**
   - **Đường chính iOS (Zero-Cloud — `freeband/KeyStore.swift:39-142`):** User pair đồng hồ với Mi Fitness 1 lần → trong app của ta mở `UIDocumentPickerViewController` chọn thư mục **`On My iPhone → Mi Fitness`** → **BẮT BUỘC copy đồng bộ cả 3 file `manifest.sqlite` + `manifest.sqlite-wal` + `manifest.sqlite-shm`** ra thư mục tạm (nếu bỏ sót `-wal`, SQLite sẽ đọc ra khóa cũ trước lần pair lại khiến đồng hồ từ chối!) → truy vấn `SELECT key, inline_data, filename FROM manifest WHERE key LIKE 'registerList%'` (định dạng `YYKVStorage`, đọc cả `inline_data` lẫn `data/<filename>`) → giải mã binary plist (`NSKeyedArchiver` `$objects`) trích cặp `(mac/did, encryptKey)` → lưu vào iOS Keychain.
   - **Parser log & Kỹ thuật Kiểm chứng `HMAC-SHA256` cục bộ ở Bước 2 (`< 1 ms`, KHÔNG spam lỗi lên đồng hồ):**
     - Khi đọc file log Mi Fitness (trên Android cần sideload `.rpk`) hoặc `manifest.sqlite` có nhiều bản ghi lịch sử: sắp xếp **ưu tiên bản ghi mới nhất + khớp chính xác địa chỉ MAC / `did`** (tuyệt đối không lấy bừa match đầu tiên); chủ động phát hiện chuỗi khóa đã bị Mi Fitness bản mới che mờ (`***`/rỗng).
     - Tận dụng cấu trúc mật mã BLE V2: Bước 1 (`phoneNonce`) gửi plaintext chưa cần `authKey`, Bước 2 đồng hồ trả `watchNonce + hmac(32B)`. App điện thoại **thử cục bộ toàn bộ các ứng viên `authKey` bằng `HKDF-SHA256 + HMAC-SHA256(decKey, watchNonce || phoneNonce)` trong `< 1 ms` NGAY TRƯỚC khi gửi Bước 3** → tự động chọn đúng khóa sống và phân tách chính xác 3 nguyên nhân lỗi: *(a) Khóa cũ/sai MAC*, *(b) File log đã bị Mi Fitness ẩn khóa*, hoặc *(c) Mi Fitness đang giữ khóa phiên `005E/005F`*.
   - **Không dùng** luồng đăng nhập `api.account.xiaomi.com` (`sid=miothealth`) vì hay vỡ bởi Captcha/2FA (`huami-token#84`) và đụng thẳng Apple Guideline 5.2.1 / 4.8.
4. **Lý do thực sự khiến `Smart Band 8 Pro` bị giới hạn *"Chỉ Android"*:**
   - Kiểm tra toàn bộ `devices/xiaomi/watches/` trên Gadgetbridge (`MiBand8Pro`, `MiBand9`, `MiBand10`, `XiaomiWatchS4`, `XiaomiWatchS5`, `RedmiWatch6`) cho thấy **tất cả đều trả `ConnectionType.BT_CLASSIC`** vì Gadgetbridge ưu tiên SPP trên Android — nên `BT_CLASSIC` không phải điểm khác biệt duy nhất.
   - Nguyên nhân thật gồm 3 yếu tố: (a) Band 8 Pro đã EOL/ngừng OTA tính năng và bị loại khỏi nhánh hỗ trợ iOS BLE V2 của AstroBox 2.0 (`AstroBox-Public#85`, 28/08/2025); (b) Thế hệ Vela 1.x / Band 8 chưa có bằng chứng mở đầy đủ kênh BLE V2 `005E/005F` + `ThirdpartyApp` trên iOS; (c) Android có 3 lối thoát độc quyền mà iOS bị chặn tuyệt đối: Bluetooth Classic SPP (`0x1101`), trang debug ẩn `ThirdAppDebugFragment` (`oryonatan`), và SDK `xms-wearable-lib_1.4_release.aar`.
5. **Sideload `.rpk`, Quy trình Chống lỗi `RPK_PREPARE_TIMEOUT` & Kênh nhận dữ liệu sau khi cài:**
   - **Pre-Flight Check & Chống lỗi `RPK_PREPARE_TIMEOUT` (bài học từ feedback thực tế trên iOS & Android):** Lỗi `RPK_PREPARE_TIMEOUT` thường xuất phát từ 4 nguyên nhân: (a) Mi Fitness đang giữ độc quyền phiên BLE V2 `005E/005F`; (b) màn hình đồng hồ đang tắt/khóa; (c) bộ nhớ trống `< 5 MB`; hoặc (d) tồn đọng phiên cài đặt dở dang. Quy trình chuẩn bắt buộc:
     1. Kiểm tra trước dung lượng trống (chặn mềm nếu `< 5 MB`) và mức pin (`≥ 15%`) để hiển thị trực tiếp trên **Device Dashboard** của Phone App.
     2. Gọi `type=20, subtype=0` (`GET_INSTALLED_LIST`) để xả phiên treo cũ & reset cửa sổ SPP v2.
     3. Gọi `subtype=1` (`PREPARE_INSTALL_APP` với `package_name, version_code, package_size`) kèm **auto-retry tối đa 3 lần theo backoff (`1s → 2s → 4s`)**; chờ `prepare_status=0` → đẩy file `.rpk` qua `MASS` (`type=22, MassDataType=TYPE_RPK`, window ACK tối đa 32 part) → nhận `REPORT_INSTALL_RESULT (subtype=2, code=0)`.
     4. **Tuyệt đối không hiển thị mã lỗi thô (`RPK_PREPARE_TIMEOUT`)** ra giao diện: ánh xạ sang hộp thoại hướng dẫn khôi phục 3 bước bằng tiếng Việt (*1. Vuốt đóng hẳn ứng dụng Mi Fitness → 2. Chạm bật sáng màn hình vòng đeo tay → 3. Bấm Thử lại*).
   - **Kênh truyền dẫn đường trên iOS (chính):** Direct BLE V2 `ThirdpartyApp` (`type=20`): khi `.rpk` gọi `interconnect.instance()`, đồng hồ hỏi `REQUEST_PHONE_APP_STATUS (subtype=6)` kèm `BasicInfo{package_name, fingerprint}` → app iOS trả `SYNC_PHONE_APP_STATUS (subtype=7, CONNECTED=1)` → bắn gói dẫn đường qua `SEND_PHONE_MESSAGE (subtype=8)` và nhận nút bấm từ đồng hồ qua `SEND_WEAR_MESSAGE (subtype=9)`. *(Đã kiểm chứng tương thích tốt cả trên **`Xiaomi Smart Band 10 Pro` (`M2552B1`, `336×480`)** — đưa vào danh mục hỗ trợ chính thức v1.0 cho cả iOS & Android).*
   - **Kênh truyền dẫn đường trên Android (chính) & Fix lỗi Oppo ColorOS / Máy CN (`com.mi.health` vs `com.xiaomi.wearable`):** Dùng **Xiaomi Wearable SDK chính hãng (`xms-wearable-lib_1.4_release.aar`)** (`MessageApi.sendMessage` + `NodeApi.launchWearApp`) qua Mi Fitness (cần khớp 100% `package` và chữ ký chứng chỉ `private.pem`/`certificate.pem` giữa APK và `.rpk`, xác minh tại `iot.mi.com/vela/quickapp/en/features/network/interconnect.html`) → **không tranh chấp phiên BLE với Mi Fitness!**. Trên `AndroidManifest.xml` **bắt buộc khai báo `<queries>` cho CẢ `com.xiaomi.wearable` (Global) lẫn `com.mi.health` (CN)** và kiểm tra quyền **Associated Launch (Khởi chạy liên kết trên ColorOS Oppo Find X8/X9, OriginOS, HyperOS) + `BLUETOOTH_CONNECT`/`SCAN`** (giải quyết dứt điểm tình trạng Mi Fitness báo `✅ Đã kết nối` nhưng app lại báo `Chưa kết nối`!). Khi ở bước cài `.rpk` qua BLE V2, hướng dẫn 1 chạm *Buộc dừng tạm Mi Fitness* nếu phiên `005E/005F` đang bị chiếm.
   - **Tách 3 Gói `.rpk` Theo Bậc RAM & Luật `Vela Safe-Boot < 50 ms` (Diệt lỗi cài xong bấm vào là khởi động lại đồng hồ như `Xiaomi Smart Band 9 Pro`):**
     - Không bao giờ đẩy gói tài nguyên `480px` của Watch S4/RW6 sang Smart Band Pro! Đóng gói tách 3 bản nhẹ khóa theo `DeviceProfile.model_id`: **`capsule.rpk`** (Band 9/10/11), **`band-pro.rpk`** (`Band 8 Pro / Band 9 Pro / Band 10 Pro` `336×480`, trần Partial Viewport `≤ 220×220` ≈ `190 KiB` RGBA), và **`watch.rpk`** (Watch S4/S5/RW6 `432–480px`).
     - **`Vela Safe-Boot`:** Tuyệt đối **không cấp phát/giải mã bất kỳ ảnh PNG bản đồ hay gọi API kén model (`@system.bluetooth.ble`, `vibrator.start`) nào trong `onInit()`/`onShow()`**; khởi động bằng màn chờ nhẹ `< 50 ms`, hoàn tất `0x01 Handshake` rồi mới nạp `<image>` khi có chunk `0x04` hợp lệ đầu tiên.
   - **Loại bỏ 2 kênh yếu:** `@system.fetch` HTTP tunnel (WatchNav — trễ & dễ gãy mạng) và `@system.bluetooth.ble` (xác minh trực tiếp trên `iot.mi.com/vela/quickapp/en/features/system/bluetooth.html`: **CHỈ Xiaomi Watch S5 hỗ trợ**, mọi mẫu Band 8 Pro/9/10, Watch S4, Redmi Watch 6 đều **`Not supported`** và **`Background Running Restrictions: Prohibited`**!).
   - **Cài `.rpk` 100% Cục bộ (Offline Bundled) + Nút `"Gỡ ứng dụng khỏi đồng hồ"` 1 chạm:** Toàn bộ 3 gói `.rpk` (`capsule.rpk`, `band-pro.rpk`, `watch.rpk`) đóng gói sẵn trong app bundle (không bao giờ tải `.rpk` từ server qua API đòi *"đăng nhập lại"* → vừa miễn nhiễm hết token, vừa đúng luật Apple `2.5.2`). Cung cấp sẵn nút minh bạch **`Gỡ ứng dụng khỏi đồng hồ`** (`UNINSTALL_APP` trên kênh `ThirdpartyApp type=20`, xác minh mã subtype chuẩn ở PoC #2) ngay trong Device Dashboard để người dùng gỡ sạch trong 3 giây (tạo niềm tin tuyệt đối).
   - **Xung đột phiên duy nhất trên iOS (`freeband/findings.md:214-215`) & Luật `Auto-Yield BLE to Mi Fitness`:** Kênh `005E/005F` chỉ cho **1 phiên BLE V2 hoạt động tại 1 thời điểm**. Để `Mi Fitness` luôn đồng bộ bước chân/giấc ngủ bình thường (không bị kẹt như phản hồi thực tế), app iOS **tự động tắt Notify `005E` & nhả phiên BLE V2 sau `30 giây` kể từ khi kết thúc chuyến đi** (kèm nút 1 chạm *"Trả kết nối cho Mi Fitness"* ngay trên Device Dashboard) — tuyệt đối không ôm giữ phiên BLE V2 khi ở trạng thái `IDLE`!

#### 3. Giới hạn đồ họa, Haptic, Tiếng Việt & Rủi ro Apple App Store Review (Xiaomi Vela)
- **KHÔNG CÓ `<canvas>` (Xác minh trực tiếp cả bản EN & ZH tại `iot.mi.com/vela/quickapp/{en,zh}/components/`):** Chỉ gồm Container (`div, list, list-item, scroll, stack, swiper`), Basic (`text, span, a, image, image-animator, progress, marquee, chart, qrcode, barcode`) và Form (`input, picker, switch, slider`).
- **Haptic (`iot.mi.com/vela/quickapp/en/features/system/vibrator.html`):** `vibrator.vibrate({mode: 'short'|'long'})` hỗ trợ mọi thiết bị; **`vibrator.start({duration, interval, count})` CHỈ hỗ trợ Xiaomi Watch S5** → Band 9/10/11, Watch S4, Redmi Watch 6 bắt buộc phải giả lập nhịp rung bằng chuỗi `setTimeout`.
- **Tiếng Việt UTF-8:** Phiên bản quốc tế (Global firmware) dùng hệ font **MiSans** hiển thị đầy đủ tiếng Việt UTF-8; tuy nhiên **bản nội địa Trung Quốc (CN firmware)** thường thiếu/lệch nét dấu tiếng Việt ở font hệ thống → bắt buộc có công tắc **ASCII Fallback (Bỏ dấu)** trong Cài đặt cho máy xách tay nội địa CN.
- **Rủi ro Apple App Store Review:** Tiền lệ sống là **`AstroBox - Wearable Toolkit` (`id6785374105`)** đang live hợp pháp trên App Store. Để vượt review an toàn:
  1. *Guideline 2.5.2 (Executable Code):* Nhúng cứng **duy nhất 1 file `.rpk` companion** ký nội bộ trong app bundle (không mở kho tải app bên thứ ba, không tải mã thực thi từ server), gọi rõ là *"Đồng bộ mô-đun hiển thị phụ kiện / Sync Watch Display Companion"*.
  2. *Guideline 5.2.1 & 4.8:* Không có màn hình đăng nhập Xiaomi Account; dùng `UIDocumentPicker` chọn thư mục `Mi Fitness` cục bộ (giống `freeband`); ghi rõ miễn trừ *"Không liên kết với Xiaomi"* và cấp **Demo Mode không cần phần cứng** cho Apple Reviewer.
  3. *Guideline 2.5.4 (Background):* Khai báo chính đáng `location` + `bluetooth-central` kèm video quay thực tế ngoài trời cho Reviewer.

---

### 1.2. Amazfit (Zepp OS 3.5 – 5.0)

#### 1. Phủ thiết bị mục tiêu (Xác minh trực tiếp từ `docs.zepp.com/.../device-list/`)
100% các mẫu Amazfit mục tiêu đều đã lên **Zepp OS 5.0 (API Level 4.2 – 4.4)** (cũ nhất như T-Rex 3 cũng đã API 4.0 / Zepp OS 4.5):
- **Round `480×480`:** Balance 3 (`4.4`, 5 phím), Balance Ultra (`4.4`, 5 phím), Cheetah 2 Ultra (`4.3`, 4 phím), T-Rex Ultra 2 (`4.2`, 4 phím), Active Max (`4.2`, 2 phím), T-Rex 3 Pro 48mm (`4.2`, 4 phím), Balance 2 (`4.2`, 2 phím).
- **Round `466×466`:** Cheetah 2 Pro (`4.3`, 4 phím), Active 3 Premium (`4.2`, 4 phím), T-Rex 3 Pro 44mm (`4.2`, 4 phím), Active 2 Round (`4.2`, 2 phím).
- **Rect/Square:** Bip Max (`432×514`, radius `106`, API `4.4`), Active 2 Square & Bip 6 (`390×450`, radius `86`, API `4.2`).
- *(Ghi chú: `Balance 2 XT` và `T-Rex Dual Solar` là biến thể SKU trong cùng họ API 4.2+, cần xác nhận `deviceSource` ID trên Zepp Developer Console khi phát hành).*

#### 2. Bằng chứng mã nguồn (`Nark`, `starpath`, `@silver-zepp/easy-ble`)
- **`Barath702/Nark`** (5★, **NONE**): Kiến trúc 3 chặng Android `NavDataServer.kt` (`127.0.0.1:3000/getlatestmaps`) ← Zepp `AppSideService` (`watch/app-side/index.js:4-86` polling `fetch()` mỗi `1000ms`) → `MessageBuilder` (`watch/shared/message.js:19-23`: `MESSAGE_SIZE=3600`, `MESSAGE_HEADER=16`, `HM_MESSAGE_PROTO_HEADER=66` → payload thực **`3.518 bytes`/gói**, hỗ trợ `BIN`/`JSON`/`TEXT`).
- **`LiberiFatali/starpath`** (4★, **GPL-3.0**): Chỉ là Android `NotificationListenerService` (test thực tế trên Active 2 tại Việt Nam), **không chạy được trên iOS**, xác nhận quy tắc **"One-app rule"** (không chạy song song Zepp App và Gadgetbridge).
- **`@silver-zepp/easy-ble`** (`v1.7.8-e`, **MIT**, xác minh trực tiếp `dist/ble-master.js`): Bọc `@zos/ble` Master API (`mstStartScan`, `mstConnect`, `mstBuildProfile`, `mstWriteCharacteristic`, `mstWriteCharacteristicWithoutResponse`, `mstOnCharaNotification`). `QueueManager` dùng `SHORT_DELAY = 50ms`, `#queue_check_interval = 100ms`, `#queue_timeout = 5000ms`. **Không có API `mstSetMtu`** (MTU do stack BLE tự thương lượng; giao thức phải hỗ trợ phân mảnh nếu rơi về ATT 20B). **Cảnh báo trực tiếp ở `README.md:148`:** `pair()` (`mstPair`) không ổn định và có thể gây crash đồng hồ!

#### 3. So sánh đối đầu: Direct BLE Đảo vai (`mstConnect` ↔ Phone GATT Server) vs Zepp Side Service Bridge

| Tiêu chí | **Phương án A: Direct BLE Đảo vai** (`Watch Central mstConnect` ↔ `Phone CBPeripheralManager / BluetoothGattServer`) | **Phương án B: Zepp Side Service Bridge** (`Phone Local HTTP/Cloud` ↔ `Zepp AppSideService` ↔ `Watch MessageBuilder`) |
| :--- | :--- | :--- |
| **Cách vận hành** | Đồng hồ làm **BLE Central** (`@zos/ble` `mstConnect`), app iOS (`CBPeripheralManager`) / Android (`BluetoothGattServer`) của ta mở 1 Custom GATT Service (`TX Notify` + `RX Write`). | Watch giao tiếp qua kênh BLE bond sẵn của **Zepp App** (`AppSideService`). Vì app dẫn đường bên thứ ba không có SDK IPC vào Zepp App nên phải đi vòng qua **HTTP `127.0.0.1`** hoặc **Cloud Relay**. |
| **Khi iPhone KHÓA MÀN HÌNH (đang nối sẵn)** | **VƯỢT TRỘI:** App dẫn đường của ta được iOS giữ sống nhờ `UIBackgroundModes: location + bluetooth-peripheral`. Một liên kết GATT đã thiết lập từ lúc Foreground sẽ tiếp tục đẩy `updateValue(_:for:onSubscribedCentrals:)` ổn định ở **1 Hz, độ trễ `< 100–150 ms`, 100% Offline trong hầm**, **0% phụ thuộc Zepp App**! | **RẤT DỄ ĐỨT TRÊN iOS:** iOS chủ động đóng băng tiến trình nền **Zepp App** (và JS `AppSideService`) khi idle/thiếu RAM; `fetch("http://127.0.0.1")` giữa 2 app nền iOS gặp rào cản ATS cleartext & socket suspension; nếu dùng Cloud Relay thì mất mạng/vào hầm là tắt ngúm + tốn chi phí server. |
| **Auto-Reconnect khi iPhone ĐANG KHÓA** | **ĐIỂM YẾU CỐ HỮU TRÊN iOS (Overflow Area & RPA):** Khi app iOS ở nền/khóa màn hình, Apple **xóa `LocalName`** và đẩy toàn bộ `ServiceUUID` vào **Apple Overflow Area** độc quyền (Amazfit không thể quét thấy để tự nối lại nếu rớt kết nối lúc khóa máy!), đồng thời iOS xoay địa chỉ MAC (RPA) ~15 phút/lần nếu không bond (mà `mstPair` hay crash). *(Trên Android, `BluetoothGattServer` quảng bá bình thường trong FGS nền → auto-reconnect 100%).* | **Tốt hơn khi mất sóng ngắn:** Vì Zepp App đã bond OS-level với đồng hồ, Watch gửi `request()` có thể đánh thức tạm Zepp App — nhưng vẫn không đảm bảo nối sang app dẫn đường độc lập trên iOS. |
| **Vòng đời Watch ngủ màn hình** | **Đã xác minh từ HTML gốc `docs.zepp.com/zh-cn/docs/guides/framework/device/app-service/`:** Bảng API `AppService` mục `@zos/ble` ghi rõ `除名称以 mst 开头的 API，如 send | 可用` → **toàn bộ API `mst*` (`mstConnect`, `mstStartScan`...) KHÔNG chạy được trong `AppService`!** Vì vậy Direct BLE **bắt buộc sống trong Foreground Page**, giữ sống bằng đủ 3 lệnh `setPageBrightTime({ brightTime })` + **`pauseDropWristScreenOff({ duration: 0 })`** + `setWakeUpRelaunch({ relaunch: true })` kết hợp lớp phủ True-Black OLED Sleep (`#000000`). | `AppService` + `MessageBuilder` (`send`) được thiết kế chuẩn cho chạy nền trên Watch (`Nark/watch/app-service/index.js`). |
| **Độ trễ & Trần gói** | **`50–150 ms`**. MTU đàm phán thực tế iOS/Android thường `185–247 B` (nhưng giao thức vẫn phải hỗ trợ phân mảnh nếu rơi về `20 B` của ATT MTU 23). | **`250–800 ms`** (2 hop + polling), nhưng `MessageBuilder` tự chia mảnh tới **`3.518 B`/message**. |

**Kiến nghị Best-Suite cho Amazfit:**
- Dùng **Phương án A (Direct BLE Đảo vai)** làm **trục chính** cho cả iOS & Android vì đảm bảo `< 150 ms`, **100% Offline**, không lệ thuộc Zepp App bị iOS giết nền.
- **Khóa chặt bẫy Overflow Area trên iOS bằng 3 lớp:** (1) Khởi tạo kết nối GATT lúc user bấm *"Bắt đầu đi"* (iPhone đang Foreground) + duy trì liên kết sống bằng Notify 1 Hz (liên kết đang mở không bị xoay RPA và không cần scan Overflow Area); (2) Watchdog 5s/10s rung cảnh báo + phát Local Notification/âm thanh nhắc mở màn hình iPhone để nối lại nếu bị mất sóng hẳn; (3) **Nhánh Android** có thể tùy chọn thêm kênh `AppSideService` cục bộ `127.0.0.1` nếu thiết bị gặp nhiễu BLE, hoặc giữ đồng nhất Direct BLE cho gọn codebase.
- **Năng lực Watch Zepp OS 4.2–5.0:** Có `widget.CANVAS` (API 3.0+, tối đa **3 lớp**, hỗ trợ `drawLine`, `strokePoly`, `drawPoly`, `drawText`, `drawImage`), `Vibrator.start(Array<Action>, repeat)` (API 3.6+, **tùy biến mã rung phần cứng hoàn chỉnh**), `@zos/display` (`setPageBrightTime({ brightTime })` + **`pauseDropWristScreenOff({ duration: 0 })`** [bắt buộc truyền object `{ duration: 0 }`, KHÔNG truyền boolean `true`, giải phóng bằng `resetDropWristScreenOff()` khi thoát] + `setWakeUpRelaunch({ relaunch: true })` — **xuất sắc nhất trong 4 hãng**, gọi đủ cả 3 trong Foreground Page để vừa giữ `mstConnect` vừa triệt tiêu lỗi Bip 6 đang chạy map tự tắt màn ở 60% pin!), giám sát RAM JS heap qua `@zos/app` `getPerformance('memory') ≤ 1,5–2 MB` (an toàn cho cả lô phần cứng cũ `v1.0 32 MB PSRAM` lẫn `v2.0 64 MB PSRAM` của Bip 6 / Active 2), và font hệ thống **Noto Sans** hỗ trợ đủ dấu tiếng Việt (cần nới `line-height ≥ 125%` theo hướng dẫn *Multilingual Typography* của `docs.zepp.com` để không cắt dấu kép `ế, ộ, ử`).

---

### 1.3. Huawei (GT 4–7 / Fit 3–5 Lite Wearable & Watch 5/6 Full HarmonyOS)

#### 1. Bằng chứng mã nguồn từ 4 repository & Tài liệu SDK chính hãng
- **`Explore-In-HMOS/sportwatch-wear-engine-lite-wearable-to-mobile`** (15★, **MIT**; riêng `wearengine.js` v`5.0.2.306` bên trong mang header **Apache-2.0**, Huawei 2021):
  - Xác nhận mã ES5.1 (`var`, IIFE) trên Lite Wearable: `P2pClient` (`setPeerPkgName`, `setPeerFingerPrint`, `ping` mã lỗi `200..208`), cờ toàn cục `var isTransferring = false` (dòng 49 — **cấm gửi file đồng thời!**), và `Builder.setBufferPlayload` (`wearengine.js:451-453`: `String.fromCharCode.apply(null, new Uint16Array(data))` — lưu ý **bẫy UTF-16 & giới hạn call stack** của JerryScript nếu đẩy `ArrayBuffer` lớn trực tiếp!).
- **`huaweicodelabs/WearEngine`** (14★, **Apache-2.0**): Mẫu Android chuẩn `HiWear.getP2pClient`, `getDeviceClient`, `getAuthClient`.
- **`megaacheyounes/huawei-wear-engine-helper`** (6★, **NONE**):
  - `WearEngineHelper.kt:895-902`: `MAX_MESSAGE_SIZE = 1024` (1 KB), `MAX_LARGE_MESSAGE_SIZE = 4096` (4 KB qua file tạm), kèm cảnh báo dòng 287–288: *"Important: Wait for the previous message to complete before sending another one. Sending multiple messages concurrently may cause data corruption."* *(Lưu ý: dòng 902 tác giả viết nhầm `1024 * 100 * 100` = 10 MB dù comment ghi 100 MB!).*
  - `WearEngineHelper.kt:197-232`: Tiết lộ cách phân nhánh thiết bị **HarmonyOS 5 NEXT (Watch 5/6)**: `isNextGenDevice()` lọc từ khóa `"rts"` (`RTS-AL00` = Watch 5!), `"soc"`, `"rates"` → đổi từ `(watchPackageName, watchFingerprint)` sang `(watchPackageNameNext, watchAppId)`.
- **`Rei2020GitHub/LiteWearableMapDemo`** (2★, **NONE**):
  - Test trên cả **HUAWEI WATCH 5 (`RTS-AL00`, HarmonyOS 5.1.0)** và **Lite Wearable (`ATM-B29`)**.
  - `README_en.md:20-26` ghi rõ 4 thực tế khắc nghiệt của Lite Wearable: (1) Không thể sửa layout động sau khi dựng, CSS cực kỳ hạn chế (cấm `margin` âm); (2) **Không lấy được log/debug trên đồng hồ thật** (chỉ debug được trên Lite Wearable Simulator); (3) **Bắt buộc tách riêng 2 project** cho `liteWearable` và `wearable` vì 2 bộ Wear Engine SDK cài chung sẽ lỗi build; (4) Dùng 9 ảnh tĩnh PNG `454×454` thay vì vẽ bản đồ nặng trên Canvas.

#### 2. Trần Payload/Tần suất, Chạy nền iOS, Tài khoản & Giới hạn JerryScript Canvas
1. **Trần `sendMessage` & `sendFile` (iOS & Android Wear Engine SDK):**
   - **`sendMessage`:** Trần cứng **1 KB (`1024 bytes`)** trên cả Android lẫn iOS Wear Engine SDK (`WESP2PMessage`). Tần suất an toàn thực tế: **`1–2 msg/s` tuần tự 1-in-flight** (chờ callback `MSG_ERROR_SEND_SUCCESS = 207` / `WESErrorCodeSuccess = 0`).
   - **`sendFile` (`WESP2PMessage.initWithFilePath`):** Tài liệu Huawei ghi nhận tối đa **100 MB** cho hướng Android Phone→Full Wearable và **4 MB** cho hướng Wearable→Phone / Lite / hướng dẫn chia chunk iOS. Trên thực tế Lite Wearable lưu vào `internal://app/` qua BLE (~5–15 KB/s) rất chậm và dễ gây treo màn hình chữ cam **`Updating`** (như phản hồi thực tế trên **WATCH GT 4**) nếu BLE đứt hoặc Huawei Health ngủ nền → **cả gói Telemetry (`≤ 64 B`), Vector Polyline (`200–600 B`) và `CallAlert` (`≤ 56 B`) của chúng ta đều chạy 100% qua `sendMessage` (< 1 KB), TUYỆT ĐỐI KHÔNG dùng `sendFile` lúc dẫn đường** (và bổ sung mục hướng dẫn xử lý nhanh màn hình treo `Updating` khi cài `.hap` qua AppGallery trong Diagnostics Wizard)!
   - **Chi tiết quan trọng cho iOS SDK (`WESIdentityInfo`):** Vì app iOS không có SHA-256 keystore như Android, tài liệu Huawei iOS SDK cho phép nhập chuỗi tùy ý cho fingerprint của `srcInfo` (app iOS), nhưng `destInfo` vẫn phải khớp chính xác `(watchPackageName, watchFingerprint)` (Lite) hoặc `(watchPackageNameNext, watchAppId)` (Watch 5/6).
2. **Chạy nền iOS & Phụ thuộc Huawei Health (Điểm yếu lớn nhất của Huawei):**
   - Quy trình cấp quyền bắt buộc **App-Switch**: khi nhận `WESErrorCode = 9` (`ERROR_CODE_USER_UNAUTHORIZED_IN_WEAR_ENGINE`), app gọi `authWithClientId` nhảy sang **Huawei Health** rồi quay lại qua custom URL scheme.
   - Mọi dữ liệu P2P trên iOS đều **đi nhờ đường ống của Huawei Health**. Tài liệu Privacy & Security của Huawei xác nhận Wear Engine SDK không tự duy trì tiến trình nền độc lập. Khi iPhone khóa máy: dù app dẫn đường của ta sống nhờ `UIBackgroundModes: location`, **nếu iOS suspend/jetsam Huawei Health do thiếu RAM**, kênh `sendMessage` sẽ đứt/timeout → bắt buộc có Watchdog 5s/10s rung trên đồng hồ + Local Notification nhắc người dùng giữ Huawei Health ở nền + Diagnostics Wizard kiểm tra mã lỗi `WESErrorCode` (`2`=chưa cài Health, `3`=chưa đăng nhập, `4`=chưa pair, `7/9`=chưa cấp quyền).
3. **Điều kiện Tài khoản Huawei Developer (Individual vs Enterprise):**
   - **Individual (Cá nhân):** Tài liệu `developer.huawei.com` xác nhận tài khoản Cá nhân **chỉ được xin quyền thông tin thiết bị cơ bản và thông báo tin nhắn đơn giản** — bị giới hạn nhiều scope Wear Engine nâng cao/SN thiết bị và rất khó mở rộng phát hành thương mại đồng hồ trên AppGallery.
   - **Enterprise (Doanh nghiệp — cần GPKD/pháp nhân):** **Bắt buộc** cho sản phẩm thương mại muốn xin trọn bộ quyền Wear Engine P2P (Android + iOS SDK), chứng nhận bảo mật dữ liệu trên AppGallery Connect và phát hành chính thức cả **Lite Wearable (GT 4–7 / Fit 3–5)** lẫn **HarmonyOS NEXT Wearable (Watch 5/6)**.
4. **Giới hạn JerryScript ES5.1 & `<canvas>` (Lite Wearable GT/Fit) vs Full HarmonyOS (Watch 5/6):**
   - **Lite Wearable (`ace_engine_lite` + JerryScript ES5.1) & Luật `Non-Blocking Safe-Boot < 50 ms` (Diệt lỗi treo cứng đồng hồ trên `WATCH FIT 5 Pro` phải giữ nút nguồn tắt nóng!):** RAM khả dụng cho JS app chỉ khoảng **vài trăm KB đến ~1–2 MB**; kích thước file JS bị siết chặt (tài liệu Huawei cảnh báo trần lịch sử ~48 KB/file JS trên các bản cũ); tránh tạo object rác (`.map/.filter`) trong vòng lặp 1 Hz. Tuyệt đối **không chạy tác vụ nặng hoặc gọi `P2pClient.ping()`/`registerReceiver()` đồng bộ trong `onInit()`**: dựng ngay DOM màn chờ nhẹ `< 50 ms` (luôn cho phép bấm phím cứng Back/Crown `onBackPress`), đẩy `registerReceiver()` vào `setTimeout(..., 200)` trong `try/catch` kèm kiểm tra `typeof api === 'function'`, và cài `boot_timeout = 3s` tự thoát khỏi màn Splash nếu Huawei Health chưa phản hồi.
   - **`<canvas>` 2D (`CanvasRenderingContext2D`) & Khóa chống OOM Đen Màn hình trên `WATCH FIT 5`:** Có hỗ trợ `beginPath`, `moveTo`, `lineTo`, `arc`, `stroke`, `fill`, `fillText`, **NHƯNG tài liệu chính thức `developer.huawei.com` cảnh báo rõ `<canvas>` KHÔNG phù hợp để vẽ lại liên tục (animation tần suất cao) và ảnh raster nặng gây OOM đen màn hình ngay trên Lite Wearable (đã xác nhận qua lỗi thực tế Huawei Fit 5 phải tắt *"bản đồ độc lập"*)**! → **Giải pháp:** **Tuyệt đối không mở chế độ ảnh raster nặng trên Huawei Lite Wearable**; dùng `0x03 VectorPolylineFrame` (`200–600 B`, `< 20 KB` RAM), tự tính xoay `(x', y')` bằng bảng `sin/cos` trong JS ES5, chỉ vẽ lại `<canvas>` ở nhịp **1 Hz**, tách riêng số mét đếm ngược (4–5 Hz) ra thẻ `<text>` và bảo vệ bằng `Anti-Black-Screen Watch Guard`!
   - **Haptic, Keep-Screen-On & Tiếng Việt:** `@system.vibrator` chỉ có `'short'|'long'` (giả lập mẫu rung bằng `setTimeout`); `@system.brightness.setKeepScreenOn({keepScreenOn: true})` có hỗ trợ; hệ thống HarmonyOS trên GT 4–7 / Fit 3–5 hỗ trợ đầy đủ **UTF-8 tiếng Việt**.
   - **Full HarmonyOS 5 NEXT (Watch 5, Watch 6, Watch 6 Pro):** Dùng **ArkTS Stage Model (API 12+)** và kit **`@kit.WearEngine`**, phần cứng mạnh (GPU/RAM lớn, Canvas mượt, haptic đa dạng), nhưng bắt buộc duy trì **project Watch App thứ 2 bằng ArkTS** tách biệt hoàn toàn với bản JS ES5.1 của GT/Fit.

---

### 1.4. Garmin (Connect IQ — Venu, Vivoactive, Forerunner, Fenix, Epix, Instinct)

#### 1. Bằng chứng mã nguồn từ 3 repository
- **`garmin/connectiq-companion-app-sdk-ios`** (83★, pushed `2026-01-15`, **Proprietary — Garmin SDK License Agreement**):
  - `ConnectIQ.h:127-140, 170-178`: **`ConnectIQ.xcframework` tự mở `CBCentralManager` trực tiếp kết nối BLE tới đồng hồ Garmin** (GCM chỉ dùng 1 lần qua URL Scheme / Universal Link tại `showConnectIQDeviceSelection` để cấp `IQDevice`!). **Không proxy runtime qua GCM trên iOS!**
  - **Bẫy kỹ thuật sống còn (`ConnectIQ.h:130-132`):** Dù hỗ trợ `stateRestorationIdentifier` (`CBCentralManagerOptionRestoreIdentifierKey`), Garmin ghi rõ SDK **không tự xử lý `willRestoreState`** → app iOS của ta bắt buộc tự lưu `IQDevice` xuống disk và gọi lại `registerForDeviceEvents:` + `registerForAppMessages:` mỗi khi app khởi chạy/tái sinh trong nền!
  - **Bẫy kiểu dữ liệu (`ConnectIQ.h:294-321`):** `sendMessage:toApp:progress:completion:isTransient:` **CHỈ nhận `NSString`, `NSNumber`, `NSNull`, `NSArray`, `NSDictionary` — KHÔNG nhận `NSData`!** Và `sendImage:` bị ghi chú `// TODO *** Holding off on documenting this until this method actually works.`
- **`garmin/connectiq-android-sdk`** (81★, pushed `2026-04-13`, sample repo **Apache-2.0**, binary `ciq-companion-app-sdk` AAR tuân theo **Garmin SDK License Agreement**):
  - Khác với iOS, Android proxy qua **Garmin Connect Mobile** (`IConnectIQService` AIDL). `MessageFactory.kt:62` có hỗ trợ `byteArrayOf(...)`, nhưng để dùng chung 1 parser Monkey C cho cả iOS & Android, payload dây của Garmin **nên đóng gói dưới dạng `Array<Number>` phẳng hoặc `String` (Base64/Hex)**!
- **`dangphuc2470/NavigationIQ`** (4★, pushed `2026-11-25`, **NONE — All Rights Reserved**, dev Việt Nam):
  - `GarminManager.kt:317-367, 434-452`: Triển khai mẫu mực **Single-In-Flight + Drop-Oldest (`latestPendingInfo`) + Force-Unlock Timeout (`SEND_TIMEOUT_MS = 400L`)** và tạm ngưng đẩy HUD khi đang mở tab bản đồ (`isMapMode`, dòng 345–348), tự động restart kết nối sau 10 lỗi liên tiếp (dòng 442–445).
  - `ColorNavigationIQView.mc:1640-1760`: Triển khai **Vector Route Radar** bằng mảng phẳng `Array<Number>` (`vecPathPoints [dx0, dy0, ...]`, `vecAlleySegments [x1, y1, x2, y2, ...]`) + vòng lặp **`dc.drawLine()`** kèm phai màu theo bán kính trên AMOLED.
  - `monkey.jungle:7-34`: Phân nhánh resource build tách 1-bit monochrome MIP / ultra-low-memory (`instinct2` 96 KB, `instinct3`, `instincte`, `descentg1`) dùng `source-lowmem` (0 RAM cho font), các dòng màu/AMOLED dùng `source-fonts`.
  - `generate_fonts.py:11-14, 71-73`: Tự dựng **bitmap font `.fnt` + `.png` (512×512)** phủ đủ ASCII + **134 ký tự tiếng Việt có dấu** vì nhiều dòng đồng hồ Garmin thiếu dấu tiếng Việt trong font hệ thống!

#### 2. Kiểm chứng `Communications.transmit()`, Heap RAM, Đồ họa, Backlight & Adaptive Layout
- **`Communications.transmit()` & `BLE_QUEUE_FULL (-101)`:** Hàng đợi BLE Connect IQ rất nông; bắn liên tiếp không chờ callback (`IQSendMessageCompletion` / `ConnectionListener.onComplete`) sẽ lập tức trả `BLE_QUEUE_FULL (-101)` hoặc `IQSendMessageResult_Failure_DeviceIsBusy / Timeout / InsufficientMemory` (`IQConstants.h:20-65`). Trần kích thước gói lý thuyết ~10–16 KB nhưng giải mã MonkeyBrains `Serializer` tốn **2–4× RAM** trên heap → **ngưỡng production an toàn:** Telemetry `≤ 128 B` ở **1 Hz** (strict 1-in-flight, đặt `isTransient: true` trên iOS để không dồn hàng đợi cũ), Vector Polyline `≤ 500–800 B` mỗi 3–5s.
- **Bậc Heap RAM Watch App & Watchdog thực tế (`compiler.json` / `simulator.json`):**
  - *Ultra-low (`96–128 KB`):* Instinct 2/2S/2X (`96 KB`, 1-bit Mono), Forerunner 55 (`128 KB`, CIQ 3.4) → chỉ chạy Turn-by-Turn HUD + font hệ thống (`source-lowmem`, peak `< 75 KB`), **không chứa nổi bitmap font tiếng Việt + Vector Map**.
  - *Legacy / Mid (`256–512 KB`, hoặc `watchdogCount = 120,000`):* Fenix 6 Pro (CIQ 3.x), và cần kiểm trực tiếp `compiler.json` của Forerunner 255 Non-Music (`512` vs `768 KB`; riêng `simulator.json` cả `fr255`/`fr255m` có `watchdogCount = 120,000` ops → giữ `onUpdate() < 80,000` ops!).
  - *Modern Standard / High (`768 KB` = `786,432 B` đến `1.024 KB+`):* **Forerunner 165/165M** *(Anchor #1; lưu ý không có Gyroscope → guard `has :gyro`)*, **Vivoactive 5**, **Venu Sq 2**, Venu 3 *(phím giữa bị firmware khóa `CIQQA-3734`)*, Forerunner 265/955/965, Fenix 7/8, Epix 2 → dư dả HUD + bitmap font VN + Vector Polyline + nhánh hẻm + icon camera phạt nguội + `BufferedBitmap` (giữ peak `< 380–420 KB` để chạy thông suốt mọi bậc).
- **Đồ họa (`Toybox.Graphics.Dc`):** **KHÔNG có `dc.drawPolyline()`** (xác minh tài liệu chính thức `developer.garmin.com`). Dùng mảng phẳng `Array<Number>` + vòng lặp **`dc.drawLine()`** để tránh cấp phát `N+1` object mảng con trên heap (và tránh trần cứng **64 đỉnh** của `dc.fillPolygon()`). Giải phóng mảng cũ bằng `= null` ngay khi nhận frame mới.
- **Haptic & Keep-Screen-On/Backlight:**
  - `Attention.vibrate([new Attention.VibeProfile(dutyCycle 0..100, lengthMs)])` (tối đa 8 phần tử/chuỗi) → **tốt nhất cho mã rung xe máy** (`NavigationIQ/CommManager.mc:822-883` chứng minh phân biệt 1 xung dài = trái, 2 xung = phải, 3 xung = quay đầu).
  - **Cảnh báo AMOLED:** `Attention.backlight(true)` trên Garmin bị firmware giới hạn chống burn-in (~60 giây) và sẽ ném **`BacklightOnTooLongException`** nếu giữ sáng liên tục! Bắt buộc bọc `try/catch`, chỉ kích hoạt sáng + rung khi sắp tới ngã rẽ (200m / 50m) hoặc có camera phạt nguội (đồng thời giữ nhịp AOD tiết kiệm pin trên đoạn đường thẳng dài).
- **Adaptive Layout:** Kiểm tra `System.getDeviceSettings().screenShape` (`ROUND`, `RECTANGLE`, `SEMI_ROUND`, `SEMI_OCTAGON`) + `dc.getWidth()/getHeight()` + `System.getSystemStats().totalMemory` + cấu hình biên dịch phân nhánh trong `monkey.jungle`.

---

## PHẦN 2: BẢNG SO SÁNH TRẦN PHẦN CỨNG & GIAO TIẾP THỰC TẾ (4 HÃNG — iOS & ANDROID)

| Tiêu chí kỹ thuật | **1. Xiaomi Vela (`.rpk`)** *(Band 9/9 Pro/10/10 Pro/11, Watch S4/S5, RW 6)* | **2. Amazfit (Zepp OS 4.2–5.0)** *(Active 2/3, Balance 2/3, Bip 6/Max, Cheetah 2, T-Rex 3 Pro/Ultra 2)* | **3. Huawei Lite (GT 4–7, Fit 3–5) & Full HarmonyOS (Watch 5/6)** | **4. Garmin (Connect IQ)** *(Venu, Vivoactive, FR, Fenix, Epix, Instinct)* |
| :--- | :--- | :--- | :--- | :--- |
| **OS / Ngôn ngữ Watch** | Xiaomi Vela (NuttX RTOS) / JS QuickApp (`.rpk`; chú ý `.canopus` mới) | Zepp OS 5.0 (API 4.2–4.4) / JS (ES6) | **Lite:** LiteOS + JerryScript ES5.1 (`ace_engine_lite`)<br>**Watch 5/6:** HarmonyOS 5 NEXT / ArkTS Stage Model | Connect IQ / Monkey C (`.prg` / `.iq`) |
| **Kênh truyền Phone↔Watch** | **iOS:** Direct BLE V2 (`0xFE95`, `005E/005F`, SPP v2 + AES-CTR)<br>**Android:** `xms-wearable` SDK (qua Mi Fitness) hoặc BLE V2/SPP | **Trục chính (iOS & Android):** Direct BLE đảo vai (`Watch mstConnect` ↔ Phone GATT Server)<br>**Phụ:** Zepp `AppSideService` (`MessageBuilder`) | **Wear Engine SDK** (Android & iOS) trung chuyển qua **Huawei Health** (`@system.wearengine` / `@kit.WearEngine`) | **iOS:** Direct BLE (`ConnectIQ.xcframework` `CBCentralManager` nội bộ)<br>**Android:** Proxy AIDL qua Garmin Connect Mobile |
| **MTU & Trần 1 gói tin** | BLE MTU iOS tới **512 B** (chunk BLE `244 B`, SPP `666 B`); envelope app an toàn **`≤ 940–1024 B`** (`blueband-map`) | **Direct BLE:** MTU thương lượng 185–247 B (fallback ATT **20 B** nếu MTU=23)<br>**Side Service:** **`3.518 B`** (`MESSAGE_SIZE 3600`) | **`sendMessage`:** trần cứng **`1 KB (1024 B)`**<br>**`sendFile`:** **`4 MB`** (Watch→Phone / Lite / iOS chunk) đến **`100 MB`** (Android→Full) | Lý thuyết ~10–16 KB; **an toàn production `≤ 128 B` (HUD) / `≤ 500–800 B` (Vector)** do overhead Serializer `2–4×` RAM. **iOS không hỗ trợ `NSData`!** |
| **Tần suất an toàn (Max msg/s)** | **1–2 msg/s** (giữ cửa sổ ACK hữu hạn; ưu tiên control trước chunk ảnh; không xung đột Mi Fitness) | **Direct BLE:** **1–5 msg/s** (`< 150 ms` latency)<br>**Side Service:** ~1 msg/s (`250–800 ms`) | **`1–2 msg/s` tuần tự 1-in-flight** (cấm gửi đồng thời kẻo hỏng dữ liệu — `isTransferring`) | **`1 msg/s` strict 1-in-flight** (`SEND_TIMEOUT_MS ~400ms`, `isTransient: true` trên iOS; bắn dồn dính `BLE_QUEUE_FULL -101`) |
| **RAM / Heap & Dung lượng App** | Rất chặt (`16 MB PSRAM` trên Band 9/9 Pro/10; 1 ảnh 212×520 RGBA = `430,6 KiB`, Band 9 Pro `336×480` = `1,71×` pixel Band 9); tránh rò rỉ file storage | `32 MB` (`v1.0` Bip 6/Active 2) đến `64 MB PSRAM` (`v2.0` / Balance 2 / T-Rex 3 Pro); dùng `@zos/app` `getPerformance('memory')` giữ JS heap `≤ 1,5–2 MB` | **Lite:** ~vài trăm KB – 1–2 MB JS heap; file JS lịch sử ~48 KB, HAP nên `< 1–2 MB`<br>**Watch 5/6:** RAM lớn (đa nhân) | **Phân bậc chặt:** Low `96–128 KB` (Instinct 2 `96 KB`, FR 55 `128 KB`) • Modern Standard/High **`768 KB` (`786,432 B` — gồm cả FR 165, Venu Sq 2, Vivoactive 5, Venu 3, FR 265/965, Fenix 7/8)**; lưu ý `FR 255` `watchdogCount = 120k` |
| **Canvas / Đồ họa Vector** | **KHÔNG CÓ `<canvas>`!** Chỉ có `<image>`, `<div>`, CSS `transform`, `<text>`. Dùng HUD + icon PNG (Capsule) hoặc Micro-Bitmap (Round/Rect) | **XUẤT SẮC:** `widget.CANVAS` (API 3.0+, tối đa **3 layers**, `drawLine`, `strokePoly`, `drawPoly`, `drawText`, `drawImage`) | **Lite:** Có `<canvas>` 2D nhưng Huawei cảnh báo **cấm vẽ animation liên tục kẻo OOM** → chỉ vẽ lại `1 Hz`<br>**Watch 5/6:** ArkTS `Canvas` GPU mượt | **KHÔNG có `dc.drawPolyline()`**; dùng mảng phẳng `Array<Number>` + **`dc.drawLine()`** (`fillPolygon` tối đa 64 đỉnh) |
| **Custom Haptic Vibration** | **Kém (trừ Watch S5):** `vibrate('short'\|'long')` → phải giả lập bằng `setTimeout`. (`vibrator.start(duration, interval, count)` **CHỈ Watch S5**) | **XUẤT SẮC:** `Vibrator.start(Array<Action>, repeat)` (API 3.6+, 100% máy mục tiêu đều API 4.2–4.4) | **Lite:** Chỉ `vibrate('short'\|'long')` → giả lập bằng `setTimeout`<br>**Watch 5/6:** Tùy biến tốt hơn | **XUẤT SẮC NHẤT:** `Attention.vibrate([VibeProfile(duty 0..100, ms)])` (tối đa 8 xung/chuỗi, chỉnh được cả cường độ & nhịp) |
| **Keep-Screen-On & Wake** | `@system.brightness.setKeepScreenOn(true)` OK; **nhưng `launchWearApp` KHÔNG tự bật màn hình đang tắt!** | **TỐT NHẤT (Foreground Page):** `setPageBrightTime({ brightTime })` + **`pauseDropWristScreenOff({ duration: 0 })`** + `setWakeUpRelaunch({ relaunch: true })` (+ True-Black OLED Sleep) | `@system.brightness.setKeepScreenOn(true)` hỗ trợ trên Lite & Full | **CẨN TRỌNG AMOLED:** `Attention.backlight(true)` ném **`BacklightOnTooLongException` (~60s)** → chỉ wake theo sự kiện ngã rẽ/phạt nguội |
| **Font Tiếng Việt UTF-8** | **Global FW:** MiSans hỗ trợ đủ<br>**CN FW xách tay:** Hay lỗi/thiếu dấu → cần nút **ASCII Fallback** | **TỐT:** Hệ thống dùng **Noto Sans** (hỗ trợ đủ dấu VN; cần tăng `line-height ≥ 125%` tránh cắt dấu kép) | **TỐT:** HarmonyOS trên GT 4–7 / Fit 3–5 / Watch 5–6 hỗ trợ sẵn tiếng Việt UTF-8 toàn hệ thống | **YẾU Ở FONT HỆ THỐNG:** Nhiều máy thiếu dấu VN → **bắt buộc đóng gói bitmap font `.fnt+.png`** (134 ký tự VN) trên máy ≥ 256 KB; máy ≤ 128 KB bỏ dấu ASCII |
| **Độ ổn định nền iOS (Khóa màn hình)** | **CAO (nếu tuân thủ luật 1 phiên):** `bluetooth-central` + `location` + State Restoration (`freeband` đo thực tế Band 10 Pro), nhưng xung đột phiên với Mi Fitness | **CAO khi đang nối / YẾU khi rớt sóng:** Link GATT mở từ Foreground chạy rất ổn (`bluetooth-peripheral` + `location`), nhưng **không thể auto-reconnect ngầm lúc iPhone khóa** (Apple Overflow Area + RPA) | **TRUNG BÌNH – THẤP:** Phụ thuộc sống còn vào **Huawei Health** không bị iOS jetsam/suspend nền; cần Diagnostics Wizard + Watchdog 5s/10s | **CAO NHẤT:** `ConnectIQ.xcframework` chạy trực tiếp `CBCentralManager` + `location` + `bluetooth-central` (với điều kiện tự re-register `IQDevice` khi launch vì SDK bỏ qua `willRestoreState`) |
| **Phân phối Watch App** | **Sideload `.rpk` trực tiếp qua BLE V2** (kho Xiaomi Global đóng kín); cần chiến lược App Store khéo léo | **Chính ngạch** qua Zepp App Store (`.zab`) | **Chính ngạch** qua AppGallery / Huawei Health (`.hap`, cần tài khoản **Enterprise** cho thương mại + Wear Engine iOS) | **Chính ngạch** qua Connect IQ Store (`.iq`) |

---

## PHẦN 3: LICENSE AUDIT & MA TRẬN RỦI RO THƯƠNG MẠI / APP STORE REVIEW

### 3.1. Kiểm toán Bản quyền Mã nguồn (19 Repo & SDK đã kiểm chứng trực tiếp 17/12/2026)

| Hãng | Repo / SDK | Giấy phép (SPDX thực tế) | Quy chế sử dụng cho sản phẩm thương mại đóng mã nguồn (App Store / CH Play) |
| :--- | :--- | :---: | :--- |
| **Xiaomi** | `AstralSightStudios/AstroBox-NG` (+ `Core`, `Pb`, `Bluetooth`, `Account`) | **AGPL-3.0 + Additional Terms** (Section 7 ghi công, bản tiếng Trung) | **CẤM COPY / PORT CODE!** Copyleft siêu lan truyền + xung đột trực tiếp điều khoản Apple App Store (§10 AGPL vs Apple DRM — tiền lệ VLC bị gỡ 2011). Chỉ đọc tham khảo **dữ kiện giao thức (protocol facts)** theo chuẩn Clean-Room. |
| **Xiaomi** | `Freeyourgadget/Gadgetbridge` | **AGPL-3.0-or-later** | **CẤM COPY CODE hoặc file `.proto` nguyên văn!** Tương tự AstroBox: chỉ trích xuất đặc tả giao thức (UUID, frame layout, HKDF/CRC params, field numbers) và **viết lại sạch từ đầu (clean-room)**. |
| **Xiaomi** | `LordierClaw/blueband-map` *(phát hiện mới)* | **Apache-2.0** | **AN TOÀN THƯƠNG MẠI & APP STORE!** Có thể tham khảo kiến trúc/mã Swift & Vela (tuân thủ giữ `NOTICE`/copyright Apache-2.0). |
| **Xiaomi** | `cobanov/freeband`, `keep-patience/MiNavigateRing-Band11`, `oryonatan/xiaomi-band-development` | **MIT** | **AN TOÀN THƯƠNG MẠI & APP STORE!** Giữ thông báo bản quyền MIT khi tái sử dụng (riêng `xms-wearable-lib_1.4_release.aar` của Xiaomi không có file LICENSE mở → cần đối chiếu điều khoản developer Xiaomi trước khi đóng gói vào APK thương mại). |
| **Xiaomi** | `Nurdiansyah-Pratama/Navigation-For-Smartwatch`, `andyching168/MiBandGMaps` | **NONE** *(All Rights Reserved)* | **CẤM COPY CODE!** Chỉ xem ý tưởng/hành vi phần cứng. |
| **Amazfit** | `@silver-zepp/easy-ble` (`v1.7.8-e`) | **MIT** | **AN TOÀN THƯƠNG MẠI!** Dùng trực tiếp trong Watch App Zepp OS. |
| **Amazfit** | `LiberiFatali/starpath` | **GPL-3.0** | **CẤM COPY CODE** vào app đóng nguồn (copyleft mạnh, xung đột App Store). |
| **Amazfit** | `Barath702/Nark` | **NONE** *(All Rights Reserved)* | **CẤM COPY CODE!** Dùng `MessageBuilder` chính chủ từ `@zeppos/zml` / Zepp OS SDK thay vì copy từ Nark. |
| **Huawei** | `Explore-In-HMOS/sportwatch-wear-engine-lite-wearable-to-mobile` (`wearengine.js` v5.0.2.306) | **MIT** *(repo)* / **Apache-2.0** *(file `wearengine.js`)* | **AN TOÀN THƯƠNG MẠI!** Tuy nhiên production nên tải `wearengine.js` & `@kit.WearEngine` mới nhất trực tiếp từ HUAWEI Developer. |
| **Huawei** | `huaweicodelabs/WearEngine` | **Apache-2.0** | **AN TOÀN THƯƠNG MẠI!** |
| **Huawei** | `megaacheyounes/huawei-wear-engine-helper`, `Rei2020GitHub/LiteWearableMapDemo` | **NONE** *(All Rights Reserved)* | **CẤM COPY CODE!** Chỉ học mẫu thiết kế phân nhánh `isNextGenDevice` và viết lại hoàn toàn. |
| **Garmin** | `garmin/connectiq-companion-app-sdk-ios` | **Proprietary** *(Garmin SDK License Agreement)* | **AN TOÀN THƯƠNG MẠI** khi tuân thủ Garmin Connect IQ SDK License Agreement & không sửa đổi `ConnectIQ.xcframework`. |
| **Garmin** | `garmin/connectiq-android-sdk` | **Apache-2.0** *(sample)* / **Proprietary** *(AAR)* | **AN TOÀN THƯƠNG MẠI** (dùng AAR chính thức từ Maven Central). |
| **Garmin** | `dangphuc2470/NavigationIQ` | **NONE** *(All Rights Reserved)* | **CẤM COPY CODE hoặc `.fnt` assets!** Tự viết script sinh bitmap font từ font giấy phép mở (VD: **Be Vietnam Pro / Roboto / Noto Sans — OFL-1.1**) và tự cài đặt thuật toán radar/queue độc lập. |

### 3.2. Chiến lược Clean-Room & Checklist Kiểm duyệt App Store / Store Hãng
1. **Quy tắc Clean-Room cho giao thức Xiaomi BLE V2:** Tuyệt đối không copy 1 dòng Rust/Java/Proto nào từ `AstroBox-NG` hay `Gadgetbridge`. Viết lại tầng BLE V2 (`FE95/005E/005F`, SPP v2, HKDF, AES-CCM/CTR, protobuf schema tối giản chỉ gồm `Account`, `System`, `ThirdpartyApp`, `Mass`) bằng Swift/Kotlin/Rust thuần dựa trên đặc tả kỹ thuật + đối chiếu với dự án **Apache-2.0 (`blueband-map`)** & **MIT (`freeband`)**.
2. **Rủi ro Apple App Store Review (Ưu tiên cao nhất):**
   - **Xiaomi `.rpk`:** Gói duy nhất 1 companion `.rpk` nội bộ trong bundle (KHÔNG tải mã thực thi từ server để tránh Guideline 2.5.2); lấy `authKey` cục bộ qua `UIDocumentPicker` thư mục `Mi Fitness` (KHÔNG nhúng màn hình đăng nhập Xiaomi để tránh Guideline 5.2.1 & 4.8); đặt tên tính năng rõ ràng là *"Sync Watch Display Module"*; bắt buộc có **Demo Mode không cần đồng hồ** + video test GPS chạy ngoài trời cho Reviewer.
   - **Background Modes (`Info.plist`):** Khai báo `location`, `bluetooth-central` (Xiaomi + Garmin), `bluetooth-peripheral` (Amazfit). Cung cấp `PrivacyInfo.xcprivacy` đầy đủ và chuỗi mô tả quyền (`NSLocationAlwaysAndWhenInUseUsageDescription`, `NSBluetoothAlwaysUsageDescription`) nêu rõ tính năng dẫn đường xe máy + đồng hồ phụ kiện.
3. **Rủi ro Store Hãng:**
   - **Huawei:** Đăng ký tài khoản **Huawei Enterprise Developer** ngay từ ngày đầu để xin trọn quyền Wear Engine iOS + Android P2P và duyệt đồng thời 2 nhánh `.hap` (Lite Wearable & HarmonyOS NEXT).
   - **Amazfit / Garmin:** Đảm bảo không nhúng tên thương hiệu bản quyền (*"Google Maps"*) vào tên/icon Watch App trên Zepp Store & Connect IQ Store (đặt tên độc lập, mô tả rõ dùng với app companion của chúng ta).

---

## PHẦN 4: THIẾT KẾ HOÀN CHỈNH UNIFIED BINARY WIRE PROTOCOL v1 (`UWP-NAV`)

Thiết kế đồng bộ 100% với lõi dẫn đường Rust (`Ferrostar v0.61` + `Valhalla-VN` + `SpeedCam R-Tree` + `Doppler/ZUPT`) tại [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md) và tôn trọng trần cứng của cả 4 hãng.

### 4.1. Tầng Ánh xạ Vận chuyển (Transport Binding Adapter)

Mọi gói `UWP-NAV` đều là chuỗi byte nhị phân chuẩn **Little-Endian** có Header thống nhất **4 bytes** (`magic_ver(u8) = 0xA1`, `msg_type(u8)`, `seq(u8)`, `flags(u8)`) + `payload` + **`crc8(u8)` (CRC-8/MAXIM hoặc CRC-8/CCITT)** ở cuối:

| Hãng đồng hồ | Kênh mang `UWP-NAV` | Cơ chế đóng gói & Chống giới hạn nền tảng |
| :--- | :--- | :--- |
| **Amazfit (Direct BLE)** | Custom GATT Service (`TX Notify` Phone→Watch, `RX Write` Watch→Phone) | Truyền **Raw Binary trực tiếp**. Nếu `negotiated_mtu < payload_len + 3` (VD: fallback ATT 20 B), lớp Link-Framing tự chia mảnh 2-byte header `[frame_id(4b) \| frag_idx(4b), frag_total(u8)]`. |
| **Huawei (Lite & Full)** | Wear Engine `P2pClient.sendMessage` (**trần cứng `1024 B`**) | Mọi gói `0x01 / 0x02 / 0x03 / 0x05 / 0x06` đều `≤ 600 B < 1024 B` → gửi thẳng 1 lần qua `sendMessage` (KHÔNG cần `sendFile`!). Trên Lite Wearable tránh `setBufferPlayload` UTF-16 bị vỡ byte lẻ: bọc **Base64** (600 B → 800 ký tự ASCII `< 1024 B`!) an toàn tuyệt đối với `wearengine.js` ES5.1! |
| **Xiaomi Vela (`.rpk`)** | iOS: Direct BLE V2 `ThirdpartyApp` (`subtype 8/9`)<br>Android: `xms-wearable` `MessageApi` | Gói `0x01 / 0x02 / 0x05 / 0x06` gửi 1 frame (`≤ 120 B`). Gói `0x04` (Micro-Bitmap 1,2–2,5 KB) chia chunk tối đa **`680 B` raw → ~`908 B` Base64** (`< 940 B` trần an toàn của `blueband-map`), cửa sổ trượt `window = 4`, retry giữ nguyên `bitmap_id` & `chunk_idx`. |
| **Garmin (Connect IQ)** | iOS: `ConnectIQ.xcframework` Direct BLE<br>Android: `ConnectIQ` AIDL | **Lưu ý iOS KHÔNG hỗ trợ `NSData`!** Đóng gói đồng nhất cho cả iOS & Android bằng **`Array<Number>` phẳng** (mỗi phần tử là số nguyên 32-bit nén 4 byte, hoặc mảng trường có kiểu nguyên thủy `[msgType, seq, speedX10, ...]` + `vecPathPoints` phẳng) để `MonkeyBrains Serializer` tốn ít object heap nhất và tương thích 100% iOS/Android! |

### 4.2. Định nghĩa Chi tiết 6 Loại Gói tin (`UWP-NAV v1`)

#### 1. `0x01` — `DeviceCapabilities` Handshake (Watch → Phone khi kết nối, & Phone → Watch ACK cấu hình) — **`24 Bytes`**
Giúp điện thoại tự động điều chỉnh chế độ đồ họa, nhịp rung, bỏ dấu tiếng Việt, MTU và **tự phát hiện lệch phiên bản ứng dụng đồng hồ** không cần hardcode theo tên model:

```text
Offset | Field             | Type | Description
-------+-------------------+------+----------------------------------------------------------
0..3   | header            | 4B   | [0xA1, 0x01, seq, flags]
4      | vendor_id         | u8   | 1=XiaomiVela, 2=AmazfitZepp, 3=HuaweiLite, 4=HuaweiFull, 5=GarminCIQ
5      | form_factor       | u8   | 0=Round, 1=Rect/Square, 2=Capsule/Pill
6..7   | screen_w          | u16  | Chiều rộng pixel thực (VD: 480, 466, 390, 212, 192)
8..9   | screen_h          | u16  | Chiều cao pixel thực (VD: 480, 450, 520, 490)
10     | corner_radius_px  | u8   | Bán kính bo góc (Rect: 86/106; Round/Capsule: 0)
11..12 | max_app_ram_kb    | u16  | Ngân sách RAM khả dụng cho app (VD: 96, 256, 768, 2048)
13..14 | max_msg_bytes     | u16  | Trần payload 1 gói an toàn (VD: 240, 512, 940, 1024, 3500)
15..16 | cap_flags         | u16  | Bitmask năng lực phần cứng:
       |                   |      |   b0: CAP_VECTOR_CANVAS (Amazfit, Huawei, Garmin Mid/High)
       |                   |      |   b1: CAP_MICRO_BITMAP  (Xiaomi Vela Watch S4/S5/RW6)
       |                   |      |   b2: CAP_HW_HAPTIC_SEQ (Amazfit 3.6+, Garmin, Xiaomi S5)
       |                   |      |   b3: CAP_KEEP_SCREEN_ON (Amazfit, Huawei, Vela; 0=Garmin AMOLED 60s cap)
       |                   |      |   b4: CAP_VN_UTF8_NATIVE (1=có sẵn/đã nạp .fnt VN; 0=ép ASCII bỏ dấu!)
       |                   |      |   b5: CAP_BI_DIR_ACTION  (có nút báo phạt nguội/zoom ngược về phone)
       |                   |      |   b6: CAP_AOD_SAFE_WAKE  (hỗ trợ tắt màn đường thẳng + tự đánh thức 200m)
       |                   |      |   b7: CAP_LANDSCAPE_MOUNT (hỗ trợ xoay ngang 90°/270° gắn mặt nạ/ghi-đông xe máy)
17     | color_depth_bits  | u8   | 1=Mono MIP, 4=16-color MIP, 16=RGB565/AMOLED
18     | max_vector_pts    | u8   | Số điểm polyline tối đa MCU vẽ mượt (VD: 0=Vela/LowMem, 40=Mid, 90=High)
19..22 | watch_app_ver     | u32  | SemVer đóng gói (major<<16 | minor<<8 | patch)
23     | crc8              | u8   | CRC-8 kiểm tra toàn vẹn
```
- **Kiểm tra tương thích `watch_app_ver` vs `min_map_ver` & Chống rớt ngầm về chữ (bài học lỗi Mi Band 9 v2.8):** Ngay khi nhận `0x01`, điện thoại đối chiếu `watch_app_ver` với ngưỡng `profile.min_map_app_ver`. Nếu bản trên đồng hồ quá cũ chưa hỗ trợ Partial Map Viewport hoặc thiếu `CAP_MICRO_BITMAP`, Phone App hiện ngay banner nổi bật **1 chạm *"Đồng hồ đang chạy bản cũ — Bấm cập nhật (15 giây) để bật Bản đồ trực quan"*** thay vì im lặng rớt về chế độ chỉ hiện mũi tên chữ! Tương tự, nếu gói `0x04` thất bại ACK **3 lần liên tiếp**, hiển thị badge chẩn đoán rõ ràng (*"Truyền ảnh bản đồ gián đoạn — tạm chuyển Mũi tên"*) thay vì che giấu lỗi.

#### 2. `0x02` — `NavTelemetry` (Phone → Watch | Nhịp cố định **`1 Hz`** + Event Burst debounce ≥ 350 ms | **`≤ 64 Bytes`**)

```text
Offset | Field             | Type | Size | Mô tả & Tối ưu
-------+-------------------+------+------+-------------------------------------------------------------
0..3   | header            | 4B   |  4B  | [0xA1, 0x02, seq(u8), state_flags(u8)]
       |                   |      |      |   state_flags: b0=nav_active, b1=off_route, b2=in_tunnel,
       |                   |      |      |   b3=arrived, b4=speed_exceeded, b5=wake_screen_now,
       |                   |      |      |   b6=gps_weak, b7=speed_limit_verified (1=xác minh đỏ, 0=tham khảo xám)
4..5   | trip_id           | u16  |  2B  | Session ID tăng dần (1..65535) — CHỐNG gói tồn đọng chuyến cũ hủy chuyến mới!
6..7   | ts_delta_ms       | u16  |  2B  | Khoảng cách ms so với gói trước (phục vụ nội suy 4-5 Hz)
8..9   | speed_kph_x10     | u16  |  2B  | Tốc độ Doppler+ZUPT (0.1 km/h; VD: 455 = 45.5 km/h)
10     | speed_limit_kph   | u8   |  1B  | Tốc độ giới hạn đoạn đường (0 = không có biển)
11     | cam_type          | u8   |  1B  | 0=None, 1=SpeedCam, 2=RedLightCam, 3=NoTurn/LaneCam, 4=PoliceZone
12..13 | cam_dist_m        | u16  |  2B  | Khoảng cách tới camera phạt nguội (m, 0..65535)
14     | maneuver_id       | u8   |  1B  | 0=None, 1=Straight, 2=SlightL, 3=Left, 4=SharpL, 5=SlightR,
       |                   |      |      | 6=Right, 7=SharpR, 8=UTurnL, 9=UTurnR, 10=RoundaboutExit(N),
       |                   |      |      | 11=KeepL, 12=KeepR, 13=Merge, 14=Arrive, 15=WalkLastMile
15     | roundabout_exit   | u8   |  1B  | Lối ra vòng xoay (1..8) hoặc mã làn đường
16..19 | maneuver_dist_m   | u32  |  4B  | Khoảng cách tới ngã rẽ tiếp theo (m) — MCU đếm ngược 4-5 Hz!
20..21 | eta_min           | u16  |  2B  | Thời gian còn lại (phút)
22..23 | total_rem_hm      | u16  |  2B  | Tổng quãng đường còn lại (đơn vị 100m; tối đa 6.553 km)
24..25 | heading_deg       | u16  |  2B  | Góc hướng xe (0..359°) để MCU xoay mũi tên / Vector Canvas
26     | haptic_code       | u8   |  1B  | 0=None, 1=PreTurn200m, 2=TurnLeft, 3=TurnRight, 4=UTurn,
       |                   |      |      | 5=SpeedCamAlert, 6=OverSpeed, 7=OffRoute, 8=Arrived, 9=LinkLost
27     | next_maneuver_id  | u8   |  1B  | Ngã rẽ kế tiếp (cho tình huống rẽ liên hoàn cách nhau <100m!)
28     | zone_flags        | u8   |  1B  | Bitmask biển báo khu vực & Eco: b0=Khu dân cư, b1=Cấm rẽ trái, b2=Cấm rẽ phải,
       |                   |      |      |   b3=Cấm vượt, b4=Cấm đỗ chẵn/lẻ hôm nay, b5=Cấm theo khung giờ,
       |                   |      |      |   b6=eco_hud_mode (1=hiện pill "🍃 Eco • Map bật khi sắp rẽ"), b7=reserved
29     | street_len        | u8   |  1B  | Độ dài tên đường UTF-8 (0..33 bytes; tự chuyển ASCII nếu b4=0)
30..62 | street_utf8       | var  | ≤33B | Tên đường đã cắt gọn an toàn tại ranh giới UTF-8 rune
63     | crc8              | u8   |  1B  | CRC-8 kiểm tra toàn vẹn → TỔNG TỐI ĐA ĐÚNG 64 BYTES!
```

- **Nội suy cục bộ trên MCU (4–5 Hz):** Giữa 2 gói `1 Hz`, timer 250ms trên đồng hồ tính `dist_ui = max(0, maneuver_dist_m - (speed_kph_x10 / 36.0) * dt_s)` (chỉ nội suy khi `speed_kph_x10 >= 30` ≈ 3 km/h và không `in_tunnel`/`off_route`), giúp số mét đếm mượt như 4 Hz mà không tăng tải BLE.

#### 3. `0x03` — `VectorPolylineFrame` (Phone → Watch | Chu kỳ **`3–5s`** hoặc khi xe chạy `> 40m` / vừa rẽ | **`200 – 600 Bytes`**)
Chỉ gửi cho thiết bị bật cờ `CAP_VECTOR_CANVAS = 1` (Amazfit Zepp OS, Huawei GT/Fit/Watch 5–6, Garmin Mid/High RAM):

```text
Offset | Field             | Type   | Mô tả
-------+-------------------+--------+-----------------------------------------------------------
0..3   | header            | 4B     | [0xA1, 0x03, frame_id(u8), flags(u8)] (b0=heading_up_hint)
4..5   | scale_cm_per_unit | u16    | Tỷ lệ lượng tử hóa (VD: 150 cm/unit → bán kính ±190m trong Int8!)
6..7   | origin_dx_m       | i16    | Dịch chuyển gốc tọa độ để MCU bù mịn theo tốc độ giữa 2 frame
8..9   | origin_dy_m       | i16    | (hoặc ego_idx trên polyline chính)
10     | route_pt_count    | u8     | Số điểm tuyến chính sau Douglas-Peucker (10..60 điểm → 20..120 B)
11     | side_seg_count    | u8     | Số đoạn nhánh/hẻm giao cắt lân cận (0..40 đoạn × 4B = 0..160 B)
12     | poi_count         | u8     | Số biểu tượng trên radar (0..6 POI × 3B: [x(i8), y(i8), type(u8)])
13..   | route_pts[]       | i8×2N  | Chuỗi phẳng [x0, y0, x1, y1, ...] ∈ [-127..+127] quanh tâm xe
...    | side_segs[]       | i8×4M  | Chuỗi phẳng [x1, y1, x2, y2, ...] cho đường nhánh/hẻm cắt ngang
...    | pois[]            | 3B×K   | Camera phạt nguội, điểm rẽ, điểm đích
last   | crc8              | u8     | CRC-8 kiểm tra toàn vẹn
```
- **Kiểm chứng dung lượng thực tế:** 45 điểm tuyến chính (`90 B`) + 25 đoạn hẻm giao cắt (`100 B`) + 4 POI (`12 B`) + 14 B header/CRC = **`216 Bytes`** (tối đa phức tạp ngã sáu cũng chỉ **`~480–580 Bytes`**) — **nhỏ hơn 40×–100× so với ảnh bitmap** và **lọt gọn 1 gói `sendMessage` của Huawei (< 1 KB)** cũng như bộ nhớ heap của Garmin Mid-range!

#### 4. `0x04` — `MicroBitmapChunk` (Xiaomi Vela `CAP_MICRO_BITMAP = 1` — Watch S4/S5, Redmi Watch 6, Band 9 Pro/10 Pro/8 Pro **& Mi Band 9/10/11 Partial Map Viewport**)
- **Cơ chế Partial Map Viewport (Mở Bản đồ trực quan cho cả Mi Band 9/10/11 mà chỉ ăn ~1/4 RAM full-screen):**
  - Không render ảnh choán toàn màn hình `212×520` (`430,6 KiB` RAM giải mã). Chỉ render đúng ô cửa sổ bản đồ: **`176×200 px` (Band Dọc)**, **`148×172 px` (Band Ngang dải giữa)**, hoặc **`160×160 – 192×192 px` (Watch S4/S5, Redmi Watch 6)** bằng **PNG nén 4–16 màu nền tối (`1,2 – 2,5 KB`, giải mã chỉ ~`110–140 KiB` RAM)**, ghép chung với mũi tên & chữ native của Vela xung quanh.
- **Luật Tiết lưu Đường thẳng dài (Long-Straight Map Throttling — chống OOM/Reboot trên chuyến đi >150 km):** Khi khoảng cách tới ngã rẽ tiếp theo **`> 800 m`** (ví dụ đi thẳng `3,8 km` hay `8,2 km`), chỉ gửi **1 khung ảnh bản đồ ban đầu** (vẫn hiển thị bản đồ rõ ràng cho người dùng thấy!), sau đó **đóng băng không gửi/decode lại liên tục** (`0 B/s`), chỉ mở cập nhật mỗi `3–5 giây` khi xe vào vùng `< 500 m` trước ngã rẽ hoặc đi qua giao lộ → cắt **85%–90%** số lần ghi Flash & giải mã LVGL trong chuyến đi 3–4 giờ!
- Header 12 B: `[0xA1, 0x04, seq, flags, trip_id(u16), bitmap_id(u8), chunk_idx(u8), chunk_total(u8), width(u8), height(u8), fmt(u8)]` + payload ≤ 680 B + `crc8`.
- Trên Vela `.rpk`: chỉ lưu luân phiên **2 file cố định** (`internal://files/m0.png`, `internal://files/m1.png` — double-buffering!), xóa/ghi đè luân phiên bằng `@system.file.delete`, kiểm tra khớp `trip_id` & `bitmap_id` trước khi gán `src` cho `<image>` để triệt tiêu rò rỉ storage & phân mảnh RAM LVGL (bài học trực tiếp từ `blueband-map` và lỗi Mi Band 9 tự reset 3 lần sau 150 km của app đối thủ).

#### 5. `0x05` — `WatchEvent` (Watch → Phone | **`14 Bytes`**)
Cho phép đồng hồ điều khiển ngược điện thoại có bảo vệ `trip_id`: `[0xA1, 0x05, seq, 0, trip_id(u16), event_type(u8), param1(u16), param2(u16), watch_bat_pct(u8), rssi_neg(u8), crc8]`.
- Mã `event_type`: `1=ReportSpeedCam 1-tap`, `2=ZoomIn`, `3=ZoomOut`, `4=ToggleHeadingUp`, `5=NextStop/Skip`, `6=AckBitmapChunk`, `7=Ping/Heartbeat`, **`8=StopNav` *(CHỈ gửi khi bấm giữ 2s nút Kết thúc)***, **`9=WatchDetached` *(tạm thoát app đồng hồ — KHÔNG hủy chuyến đi!)***, **`10=ResyncTrip` *(mở lại app đồng hồ → bơm lại state trong `<300ms`)***, **`11..15=Media (Play/Pause, Next, Prev, Vol+, Vol-)`**, **`16=ToggleMapHud`**, **`17=MuteCallAlert` *(tắt rung cuộc gọi Zalo/OTT ngay trên đồng hồ)***, **`18=SwitchWatchStyle` *(chuyển Bản đồ / Mũi tên / 3D Lane / Sport Cockpit)***, **`19=MapRenderError` *(báo về Phone khi 5s không nhận được frame bản đồ hoặc giải mã lỗi)*** .
- Mọi `WatchEvent` mang `trip_id != active_trip_id` (như gói `StopNav` tồn đọng từ chuyến trước) bị **vứt bỏ tức thì**!

#### 6. `0x06` — `CallAlert` (Phone → Watch | **Ưu tiên P0 Tuyệt đối, Độ trễ `< 200 ms`** | **`≤ 56 Bytes`** — Thay thế hoàn toàn `CallBridge`)
Giải quyết triệt để nỗi đau thực tế tại Việt Nam: đồng hồ RTOS (và cả Wear OS như Samsung Watch 6) nhận thông báo cuộc gọi **Zalo / Messenger / Telegram / Viber** quá trễ (điện thoại đổ chuông 4–5 hồi đồng hồ mới rung yếu 1 cái):
```text
Offset | Field         | Type | Size | Mô tả
-------+---------------+------+------+--------------------------------------------------------------
0..3   | header        | 4B   |  4B  | [0xA1, 0x06, seq(u8), call_flags(u8)]
       |               |      |      |   call_flags: b0=RINGING_LOOP (1=đồng hồ tự lặp rung 1.5s/lần),
       |               |      |      |   b1=CALL_ENDED_OR_ANSWERED (1=dừng rung ngay), b2=is_video_call
4..5   | call_id       | u16  |  2B  | Mã phiên cuộc gọi (chống gói cũ dừng nhầm cuộc gọi mới)
6      | app_id        | u8   |  1B  | 1=Zalo, 2=Messenger, 3=Telegram, 4=Viber, 5=WhatsApp, 6=PhoneCall
7      | caller_len    | u8   |  1B  | Độ dài tên người gọi (0..47 bytes UTF-8 / ASCII nếu b4=0)
8..54  | caller_utf8   | var  | ≤47B | Tên người gọi đã cắt an toàn ở ranh giới UTF-8 rune
55     | crc8          | u8   |  1B  | CRC-8 kiểm tra toàn vẹn → TỔNG TỐI ĐA 56 BYTES!
```
- **Cơ chế `< 200 ms`, Bộ lọc Cuộc gọi Đến Chuẩn xác (`Strict Incoming-Only Call Classifier`) & Rung lặp cục bộ (`RINGING_LOOP`):**
  - Trên Android, `NotificationListenerService` bỏ qua bộ đệm debounce thông báo nhưng **bắt buộc lọc chặt chiều cuộc gọi đến** để không báo nhầm khi người dùng đang **gọi Zalo đi**: chỉ kích hoạt `0x06` khi thông báo là **`CALL_TYPE_INCOMING` có ĐỒNG THỜI 2 nút `Nghe/Answer` VÀ `Từ chối/Decline`**; chặn tuyệt đối mọi thông báo có `usesChronometer == true` (đang đếm giây), chuỗi `"Đang gọi" / "Đang đổ chuông" / "Calling"`, hoặc đang ở trạng thái `MODE_IN_COMMUNICATION` gọi đi; lập tức bắn `b1 = CALL_ENDED` khi nút `Nghe` biến mất hoặc `onNotificationRemoved` nổ.
  - Đẩy thẳng `0x06` vào **Tầng P0** (chiếm quyền trước mọi chunk bản đồ!). Khi nhận `b0=1`, đồng hồ **tự lặp nhịp rung mạnh mỗi `1,5 giây`** và hiển thị **Banner cuộc gọi gọn 35–40% đỉnh màn hình** (để người lái vẫn nhìn thấy mũi tên rẽ phía dưới) + nút *Tắt rung* (`event_type=17`), timeout an toàn tối đa 45s.
- **Lộ trình mở rộng Wear OS (`v1.2`):** Bổ sung Companion Module nhẹ cho **Wear OS (Samsung Galaxy Watch 4/5/6/7/Ultra)** qua Google Play `DataLayer API` dùng chung `0x06 CallAlert` + `0x02 NavTelemetry`. **Lưu ý UX Wear OS:** Hiển thị dạng **Popup Banner gọn / Native `CallStyle` Notification** (không che full-screen bằng Activity giả cuộc gọi để **giữ nguyên 100% cử chỉ búng tay / lắc cổ tay nhận–từ chối cuộc gọi gốc của Samsung Watch**!).

### 4.3. Watchdog Mất kết nối, Hàng đợi Latest-Only, Smart OLED Sleep/Wake & Luật Bền bỉ Đường dài (>150 km)

1. **Hàng đợi Ưu tiên 3 Tầng phía Điện thoại (Phone TX Scheduler):**
   - **Tầng P0 (Critical — không drop, chiếm quyền tức thì):** **`0x06 CallAlert` (Zalo/OTT Call `< 200 ms`)**, `DeviceCapabilities ACK`, `WatchEvent ACK`, lệnh kết thúc/đến nơi (`arrived`), và gói `NavTelemetry` có `haptic_code != 0` hoặc `maneuver_id` thay đổi (debounce ≥ 350 ms).
   - **Tầng P1 (Latest-Only Slot — 1 slot duy nhất, ghi đè bản cũ):** `NavTelemetry` 1 Hz thường kỳ. Nếu đang có gói bay (`in_flight == true`), mọi fix mới hơn sẽ **ghi đè ngay vào `pendingTelemetry`** — tuyệt đối không xếp hàng FIFO gây trễ dây chuyền!
   - **Tầng P2 (Preemptible Background):** `VectorPolylineFrame` (1 slot Latest-Only) hoặc `MicroBitmapChunk` (tạm dừng ngay khi P0/P1 đến ở ranh giới frame, không bao giờ ngắt giữa chừng 1 BLE packet).
   - **Force-Unlock Timeout theo hãng:** Garmin **`400–600 ms`** (học từ `NavigationIQ/GarminManager.kt:317`), Huawei Wear Engine **`1500 ms`**, Amazfit Direct BLE **`300 ms`**, Xiaomi Vela BLE V2 **`800 ms`**. Nếu quá 5–10 lỗi gửi liên tiếp → tự động reset phiên BLE / phát cảnh báo lên điện thoại.
2. **Watchdog 2 Ngưỡng phía Đồng hồ (Watch RX Watchdog):**
   - **`> 5 giây` không tăng `seq`:** Hiện badge vàng/đỏ nhấp nháy *"Tín hiệu chậm / Đang nối lại..."*, **ngừng nội suy đếm ngược khoảng cách** để tránh báo số mét giả khiến người lái tin nhầm!
   - **`> 10 giây` không nhận gói mới:** Kích hoạt **nhịp rung cảnh báo mất kết nối** (`haptic_code = 9`: 3–4 nhịp ngắn dồn liên tiếp) + chuyển banner sang cảnh báo rõ *"MẤT KẾT NỐI ĐIỆN THOẠI"* (trên điện thoại đồng thời phát âm thanh/Local Notification nhắc kiểm tra iPhone nếu đang ở nền).
3. **Smart AMOLED Sleep & Wrist-Wake Engine (3 Chế độ Pin — Đã xác minh API `@system.brightness` + `@system.sensor` trên Xiaomi Vela & Huawei Lite):**
   - *Vấn đề RTOS:* Gọi `setKeepScreenOn(false)` trên Vela/Huawei Lite khiến OS đóng/ngưng app và `launchWearApp` không tự bật lại màn hình khi tới ngã rẽ; ngược lại giữ sáng 100% suốt chuyến làm Mi Band tụt ~10% pin chỉ trong 1 cuốc đi làm sáng.
   - *Giải pháp 4 chế độ (giữ `setKeepScreenOn(true)` để app sống 100% foreground & nhận BLE liên tục):*
     1. **Luôn sáng (Gắn ghi-đông / Đi phố ngắn):** Tự hạ sáng nhẹ khi đoạn thẳng `> 2 km` chống quá nhiệt.
     2. **`Auto Eco (Tự ẩn Map đoạn thẳng ↔ Tự bật Map khi sắp rẽ)`:** Trên đoạn thẳng `> 800 m`, tự chuyển sang HUD mũi tên/tốc độ siêu tiết kiệm pin + hiển thị pill minh bạch **`🍃 Eco • Map bật khi sắp rẽ`** (`zone_flags.b6 = 1`, chạm vào mở lại bản đồ ngay); tự bung lại bản đồ khi vào `< 500 m` trước ngã rẽ/vòng xuyến!
     3. **Dim Sleep (Tối 75–80%):** Sau `8–10s` đi thẳng không có cảnh báo, hạ `brightness.setValue(30..45)` + ngừng redraw Canvas/Map → tiết kiệm **~60–70%** pin màn hình.
     4. **True-Black OLED Sleep (Đen tuyền như tắt màn thật):** Phủ lớp `#000000` toàn màn hình (AMOLED tắt hoàn toàn đèn LED) + `brightness.setValue(1..5)` + ngừng cập nhật DOM → tiết kiệm **~80–90%** pin màn hình nhưng app không bao giờ bị OS giết!
   - *Đánh thức tức thì (`< 150 ms`) bằng 3 kích hoạt:* (a) **Lắc/Ngửa cổ tay** đọc qua `@system.sensor.subscribeAccelerometer({ interval: 'normal' /* 200ms */ })` kèm bộ lọc chống rung tay lái; (b) **Sự kiện dẫn đường/cảnh báo** khi điện thoại bật cờ `state_flags.b5 = wake_screen_now` (`< 200m` tới ngã rẽ, `< 300m` tới Camera AI, quá tốc độ, Watchdog); (c) **Chạm màn hình / Bấm nút cứng**.
4. **Vòng đời Tách biệt (`Detach ≠ End Trip`) & Điều khiển Nhạc trên Watch:**
   - **Tạm thoát đồng hồ không hủy hành trình:** Vuốt thoát / bấm Back chỉ gửi `WatchDetached` (tạm ngưng gửi map), điện thoại vẫn dẫn đường & phát giọng nói bình thường. Mở lại Watch App gửi `ResyncTrip` → phục hồi toàn bộ bản đồ/tọa độ trong `< 300 ms`.
   - **Trang phụ 2 (`Swiper` — Điều khiển Nhạc & Thao tác nhanh):** Trên **Android** điều khiển mọi app nhạc (Spotify, YouTube Music, Zing MP3...) qua `AudioManager.dispatchMediaKeyEvent` + `adjustStreamVolume` từ gói `0x05 WatchEvent`; trên **iOS** Apple sandbox chỉ cho điều khiển Apple Music (`MPMusicPlayerController`), còn Spotify/YouTube Music người dùng vuốt thoát tạm sang trình nhạc gốc của đồng hồ (AVRCP/AMS) rồi quay lại app bản đồ ngay không mất chuyến!
5. **Bất biến Bền bỉ Đường dài (>150 km / 4 Giờ) & Chống kẹt `ARRIVED`:**
   - **Pure Finite State Machine trên RAM (`IDLE → ROUTING → NAVIGATING → ARRIVED → IDLE`):** Không bao giờ lưu cờ `ARRIVED` / tọa độ đích cũ qua lần khởi động sau; mỗi chuyến tạo `ActiveTripSession` mới (`trip_id++`), flush sạch hàng đợi BLE cũ.
   - **Arrival Hysteresis:** Chỉ kích hoạt `ARRIVED` khi xe đã đi xa điểm xuất phát và vào bán kính đích `< 25 m` liên tục `≥ 3 giây` với tốc độ `< 5 km/h`.
   - **Endurance Soak Test bắt buộc (4 giờ = 14.400 nhịp 1 Hz)** trên máy thật (Mi Band 9/10 + Huawei GT/Fit) xác nhận **0 lần reboot/OOM**, kèm nút **"Dọn phiên & Kết nối lại sạch" 1 chạm** trong Diagnostics Wizard.
6. **Phục hồi Ngắt kết nối Giữa đường (`Self-Healing Auto-Reconnect`) & Trình hướng dẫn Chống giết nền theo từng hãng OEM Android:**
   - **Self-Healing Auto-Reconnect Loop:** Trong suốt thời gian `NAVIGATING` (bên trong Android Foreground Service `connectedDevice|location` và iOS `CLBackgroundActivitySession` + `CBCentralManager` restoration), khi kết nối BLE/WearEngine rớt giữa đường, Phone App tự động chạy vòng lặp nối lại theo **exponential backoff (`1s → 2s → 4s → 8s`, trần `10s`)**, xóa sạch TX slot cũ, thực hiện ngay `0x01 Handshake` + bơm lại trạng thái `0x02`/`0x03`/`0x04` hiện tại. Nếu mất kết nối quá **`20 giây`**, phát cảnh báo âm thanh/giọng nói nhẹ qua loa điện thoại/tai nghe mũ bảo hiểm để người lái biết ngay.
   - **OEM-Aware Android Background Guard (Diagnostics Wizard):** Tự nhận diện hãng điện thoại (`Build.MANUFACTURER` / `ro.miui.ui.version.name` / `ro.vivo.os.name`...) và mở thẳng Deep Intent đúng trang cài đặt của **Xiaomi HyperOS**, **Samsung OneUI**, **Oppo/Realme ColorOS**, **Vivo OriginOS / FuntouchOS**, và **Huawei EMUI/HarmonyOS** để bật *Tự khởi chạy (Autostart) + Không hạn chế pin (Unrestricted) + Khóa đa nhiệm (Lock in Recents)* cho **CẢ ứng dụng dẫn đường lẫn app trung gian của hãng đồng hồ** (Mi Fitness / Huawei Health / Zepp / Garmin Connect).
7. **Lưới An toàn Chống Đen Màn hình Bản đồ phía Đồng hồ (`Anti-Black-Screen Watch Guard` — bài học lỗi Amazfit Balance đen 75% sau cập nhật):**
   - Nếu đồng hồ đang ở chế độ Bản đồ (`0x03 Vector` hoặc `0x04 MicroBitmap`) mà **`> 5 giây` liên tiếp không nhận được frame hợp lệ** hoặc giải mã thất bại, Watch App **TUYỆT ĐỐI KHÔNG để vùng bản đồ đen trống 75% màn hình**: tự động phóng đại **Mũi tên lớn toàn màn hình** + hiển thị pill trạng thái gọn (*"Đang tải lại bản đồ..."* / *"Cập nhật app đồng hồ"*) và gửi `0x05 WatchEvent (event_type = 19: MapRenderError)` về Phone để ghi telemetry & bật gợi ý cập nhật 1 chạm.
8. **Ma trận Tùy chỉnh Rung Chi tiết (`Haptic Settings Matrix` — bài học tài xế Xanh SM/Grab chạy 8–10h/ngày bị tê cổ tay vì rung quá nhiều):**
   - Phone App lọc trực tiếp `haptic_code` (gán `0` nếu loại sự kiện bị tắt hoặc nằm trong thời gian **Cooldown `≥ 15 giây`** cho cùng 1 điểm quá tốc độ/camera) và đồng bộ mức cường độ xuống Watch qua `0x01 ACK`:
     - **Công tắc tổng:** `Tắt rung hoàn toàn` (Im lặng / chỉ xem màn hình).
     - **3 Chế độ cài sẵn:** `Đầy đủ` • **`Tài xế (Chỉ rung Camera phạt nguội & Rẽ < 50m)`** • `Chỉ Phạt nguội`.
     - **Bật/tắt độc lập 4 kênh:** `Rẽ` / `Camera phạt nguội` / `Quá tốc độ` / `Cuộc gọi Zalo` + chọn **Cường độ (`Nhẹ / Vừa / Mạnh`)**.
9. **Chính sách Im lặng Tuyệt đối Khi Nhàn rỗi (`Strict Zero-Spam Idle Watch Silence Policy` — diệt lỗi đồng hồ Huawei GT/Fit tự sáng đè màn hình mỗi 5–10 phút giữa đêm lúc đang ngủ!):**
   - **Khi `state == IDLE`** (không dẫn đường, không bật Free-Ride GSpeed, không có cuộc gọi Zalo `0x06`): **TUYỆT ĐỐI `0` gói `sendMessage` / `ping` / `launchWearApp` gửi xuống đồng hồ từ tiến trình nền!** (Kết hợp `Auto-Yield BLE` trên Xiaomi sau 30s).
   - Lệnh `ping()` kiểm tra kết nối **chỉ được phép chạy khi người dùng đang chủ động mở màn hình `Device Dashboard` ở Foreground** — cấm mọi timer ping nền 5 phút!
   - Tùy chọn tự bật Free-Ride khi ra đường mặc định **TẮT (Opt-In)**; nếu bật bắt buộc đòi hỏi đồng thời **Doppler speed `> 15 km/h` liên tục `≥ 10 giây`** VÀ **ActivityRecognition `IN_VEHICLE` / `ON_BICYCLE`** + khung giờ im lặng ban đêm (chống GPS indoor drift đánh thức đồng hồ trong phòng ngủ).

---

## PHẦN 5: KIẾN TRÚC PHÂN TẦNG HIỂN THỊ 3 FORM FACTOR (ROUND / RECT / CAPSULE) DÙNG CHUNG 4 HÃNG

### 5.1. Ánh xạ Toàn bộ Thiết bị Mục tiêu & Vùng An toàn (Safe-Area Geometry)

| Form Factor | Thiết bị Mục tiêu (từ danh sách & Garmin) | Quy tắc Hình học & Vùng An toàn (Safe-Area) | Kiến trúc Bố cục Tối ưu cho Xe máy Việt Nam |
| :--- | :--- | :--- | :--- |
| **1. ROUND** *(Mặt tròn `416–480 px`)* | • **Huawei:** WATCH GT 4, GT 5/5 Pro, GT 6/6 Pro, GT 7/7 Pro, WATCH 5, WATCH 6/6 Pro (`466×466`)<br>• **Amazfit:** Balance 2/2 XT/3/Ultra, Active 2 Round/3 Premium/Max, Cheetah 2 Pro/Ultra, T-Rex 3 Pro/Ultra 2/Dual Solar (`466–480 px`)<br>• **Xiaomi:** Watch S4 (`466×466`), Watch S5 (`480×480`)<br>• **Garmin:** Venu 2/3, FR 165/255/265/955/965, Fenix 6/7/8, Epix 2, Vivoactive 5 | Vùng nội tiếp an toàn rộng $0.707 D$ (lề trên/dưới cong mạnh); chữ ở dòng trên/dưới phải thu hẹp chiều rộng còn `55–65% D`. | **2 Chế độ vuốt/chạm:**<br>*(A) Chế độ HUD Xe máy (Mặc định tốc độ > 25 km/h):* Trên cùng: Giờ + Pin + Cờ tốc độ/Phạt nguội (vòng tròn đỏ); Giữa: **Mũi tên lớn + Số mét cực to (`64–72 px`)**; Dưới (1–2 dòng chữ lớn có khoảng đệm cong): Tên đường (`ellipsis`) + Tốc độ thực / Giới hạn.<br>*(B) Chế độ Vector Radar (hoặc Micro-Bitmap trên S4/S5):* Xe đặt ở **`72%` chiều cao** (Heading-Up tối ưu tầm nhìn phía trước), 2 vòng cự ly `50m/100m`, thanh HUD gọn `24%` trên đỉnh. |
| **2. RECT / SQUARE** *(Mặt vuông/chữ nhật bo góc)* | • **Huawei:** WATCH FIT 3, FIT 4/4 Pro, FIT 5/5 Pro (`408×480`)<br>• **Amazfit:** Bip 6, Active 2 Square (`390×450`, `R=86`), Bip Max (`432×514`, `R=106`)<br>• **Xiaomi:** Redmi Watch 6 (`432×514`), **Smart Band 9 Pro & Band 10 Pro (`336×480`, iOS & Android)**, Band 8 Pro (`336×480`, Android)<br>• **Garmin:** Venu Sq / Sq 2 (`320×360`) | Chừa padding góc $\ge 0.29 R$ (`~26–32 px` tại 4 góc bo `R=86..106`); chiều dọc rộng rãi hơn Round → lợi thế lớn để ghép HUD + Map cùng 1 màn hình! | **Split-View 1 Màn hình + Hỗ trợ xoay ngang 90°/270°:**<br>• **30% trên:** Thanh Turn-by-Turn nền màu theo mức độ khẩn (Xanh dương bình thường → Vàng `<150m` → Cam/Đỏ `<50m` hoặc Phạt nguội) gồm Mũi tên + Khoảng cách + Tên đường 1 dòng.<br>• **55% giữa:** Vector Route Radar Int8 (Amazfit/Huawei/Garmin) hoặc Micro-Bitmap (Redmi Watch 6 / Band 9 Pro / Band 10 Pro / Band 8 Pro).<br>• **15% đáy:** Thanh Speedometer (`54 / 60 km/h`) + ETA + thanh 3 nút chuyển nhanh `[Map | Mũi tên | Bước rẽ]`. |
| **3. CAPSULE / PILL** *(Vòng đeo tay hẹp dài)* | • **Xiaomi:** Smart Band 9 (`192×490`), Smart Band 10 (`212×520`), Smart Band 11 (`212×520`) | Chiều ngang rất hẹp (`192–212 px`), 2 đầu trên/dưới bo bán nguyệt (`top/bottom inset ≥ 48–56 px`). | **2 Chế độ chuyển 1 chạm (Dọc & Ngang gắn xe):**<br>*(A) Bản đồ trực quan (Mặc định):* Mũi tên + Khoảng cách trên cùng + **ô Partial Map Viewport (`176×200` dọc / `148×172` ngang, PNG 1,2–2,5 KB)** có đóng băng `>800m` chống OOM + Tên đường & Tốc độ.<br>*(B) Mũi tên lớn Glance-First (Siêu tiết kiệm pin):* Mũi tên khổng lồ `140–154 px` + Khoảng cách `60–68 px` + Tên đường + Tốc độ/ETA. |

### 5.2. Kiến trúc 3 Tầng Hiển thị & Bộ Mã Rung Chuẩn Xe máy Việt Nam
1. **3 Tầng Khả năng (Capability-Driven Renderer — do `DeviceCapabilities` quyết định tự động):**
   - **Tier 0 (Universal — 100% thiết bị):** `NavTelemetry` 1 Hz + Nội suy đếm ngược 4–5 Hz + Haptic Engine + Watchdog 5s/10s + SpeedCam Alert Banner + Smart OLED Sleep/Wake + `Detach ≠ End Trip`.
   - **Tier 1 (Vector Canvas — Amazfit Zepp OS 4.2–5.0, Huawei GT/Fit & Watch 5/6, Garmin Mid/High RAM):** Nhận thêm `VectorPolylineFrame` (`0x03`, 200–600 B), vẽ trực tiếp trên MCU bằng `widget.CANVAS` (Amazfit) / `<canvas>` vẽ lại 1 Hz (Huawei Lite) / ArkTS `Canvas` (Huawei Watch 5/6) / `dc.drawLine()` mảng phẳng (Garmin).
   - **Tier 2 (Partial Micro-Bitmap — Xiaomi Vela Watch S4/S5, Redmi Watch 6, Band 9 Pro, Band 10 Pro, Band 8 Pro & Mi Band 9/10/11):** Nhận `MicroBitmapChunk` (`0x04`, 1,2–2,5 KB PNG Partial Viewport) qua double-buffer `m0/m1.png` + Long-Straight Throttling (`>800m`).
2. **Bảng Mã Rung Tương thích Kép (Hardware Sequence vs `setTimeout` Emulation):**

| `haptic_code` | Sự kiện Giao thông VN | Phần cứng đa xung *(Garmin `VibeProfile` / Amazfit `Vibrator.start` / Xiaomi Watch S5)* | Giả lập `setTimeout` *(Huawei Lite / Xiaomi Band 9–11, S4, RW6)* |
| :---: | :--- | :--- | :--- |
| `1` | Chuẩn bị rẽ (còn 200m) | 1 xung nhẹ (`50%`, `120 ms`) | `vibrate('short')` |
| `2` | **Rẽ TRÁI** (`50m`) | **2 xung ngắn dứt khoát** (`100%`, `150ms` – nghỉ `90ms` – `150ms`) | `short` → `250ms` → `short` |
| `3` | **Rẽ PHẢI** (`50m`) | **1 xung dài mạnh** (`100%`, `450 ms`) | `vibrate('long')` |
| `4` | **Quay đầu (U-Turn)** | **3 xung dồn** (`100%`, `150ms` × 3, nghỉ `80ms`) | `short` → `220ms` → `short` → `220ms` → `short` |
| `5` | **Camera Phạt nguội (`<300m`)** | **2 xung mạnh kéo dài** (`100%`, `280ms` – nghỉ `120ms` – `280ms`) | `long` → `450ms` → `short` |
| `9` | **Watchdog Mất kết nối (>10s)** | **4 xung cực ngắn khẩn cấp** (`90%`, `80ms` × 4) | `short` × 3 cách `200ms` |
| `10` | **Cuộc gọi Zalo / OTT (`0x06 CallAlert`)** | **Lặp rung mạnh cục bộ mỗi 1,5s** (`100%`, `350ms`–`150ms`–`350ms`, lặp tới khi nghe/tắt) | `long` → `250ms` → `long` (lặp `setInterval` mỗi 1,5s, max 45s) |

---

## PHẦN 6: CÁC ĐIỂM CÒN MỞ & ƯU TIÊN POC PHẦN CỨNG (HARDWARE-IN-THE-LOOP GAPS)

Những điểm sau **không thể kiểm chứng 100% chỉ qua mã nguồn/tài liệu** và cần kiểm thử trực tiếp trên phần cứng thật theo thứ tự ưu tiên:

1. **PoC #1 (Amazfit iOS — Sống còn trên Anchor `Bip 6`):** Vì `docs.zepp.com` loại trừ `mst*` khỏi `AppService`, đo thực nghiệm vòng đời **`@zos/ble` `mstConnect` chạy trong Foreground Page + `pauseDropWristScreenOff({ duration: 0 })` + True-Black OLED Sleep (`#000000`)**, nối tới **`CBPeripheralManager` trên iPhone khóa màn hình trong túi quần 45 phút**: (a) tiêu hao pin thực tế & có còn tự tắt màn ở mốc 60% pin không; (b) MTU đàm phán & đo `@zos/app` `getPerformance('memory') ≤ 1,5–2 MB` (phân biệt lô `32 MB` vs `64 MB` PSRAM); (c) thời gian nối lại khi iPhone mở khóa sau khi vượt ngoài tầm BLE 15m.
2. **PoC #2 (Xiaomi Vela iOS — Sống còn trên cặp Anchor `Band 9` + `Band 9 Pro`):**
   - Kiểm chứng thực máy **Smart Band 11 & Watch S5 (2026)** có giữ nguyên BLE V2 `0xFE95/005E/005F` + `.rpk` MASS install không, hay đã chuyển một phần sang **`.canopus` CPC2** (`AstroBox-NG-Module-Core/src/device/xiaomi/components/install.rs:115`).
   - Dump GATT trực tiếp trên iPhone của **Smart Band 8 Pro** để chốt dứt điểm khả năng hỗ trợ iOS hay giữ "Chỉ Android".
   - Kiểm chứng `UIDocumentPicker` đọc `manifest.sqlite` (+ `-wal`/`-shm`) từ thư mục `Mi Fitness` trên các bản **Mi Fitness iOS mới nhất (2026)**, **đo chốt bitmask `app_capability` tối thiểu không làm mọc icon `Xiaomi SmartHub`**, xác minh chính xác mã subtype lệnh **`UNINSTALL_APP` (`type=20`)** và test hiển thị dấu tiếng Việt trên firmware **CN vs Global**.
3. **PoC #3 (Huawei Wear Engine iOS — Sống còn trên Anchor `Watch Fit 5`):**
   - Đo tỷ lệ sống sót của **Huawei Health chạy nền trên iOS** khi iPhone khóa màn hình 30–60 phút trên iPhone RAM 4–6 GB.
   - Đo rò rỉ bộ nhớ JerryScript ES5.1 trên **WATCH FIT 5 (và tùy chọn GT 5)** khi vẽ 45 đoạn polyline trên `<canvas>` ở nhịp 1 Hz liên tục 60 phút + xác minh ngưỡng `apiVersion.compatible: 6` (DevEco Studio 3.1) cài mượt từ GT 4/Fit 3 đến Fit 5/GT 7 & đóng gói 2 entry HAP (`"408*480"` + `"466*466"`) trong 1 `.app`.
   - Xác nhận thời gian & thủ tục duyệt **Huawei Enterprise Developer** tại Việt Nam cho Wear Engine iOS SDK.
4. **PoC #4 (Garmin Connect IQ iOS & AMOLED — trên Anchor `Forerunner 165`):**
   - Đo thực nghiệm trên **Forerunner 165** hành vi khôi phục kết nối nền của `ConnectIQ.xcframework` sau khi tự re-register `IQDevice` trong `didFinishLaunchingWithOptions:`.
   - Đo chính xác ngưỡng `BacklightOnTooLongException` và pin tiêu hao khi chạy Vector Route Radar (`dc.drawLine` phẳng) + bitmap font tiếng Việt `.fnt` trong 60 phút + dump trực tiếp `compiler.json`/`simulator.json` từ SDK cục bộ cho 12 họ thiết bị đích (xác nhận `fr255` Non-Music `512` vs `768 KB`).
5. **Xác nhận `deviceSource` Zepp Console:** Kiểm tra trực tiếp mã `deviceSource` của 2 SKU `Balance 2 XT` và `T-Rex Dual Solar` trên Zepp Developer Console.
