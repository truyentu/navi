# MASTER DESIGN SPEC v1 — ỨNG DỤNG DẪN ĐƯỜNG, CẢNH BÁO PHẠT NGUỘI & ĐỒNG HỒ RTOS VIỆT NAM

**Trạng thái:** Bản nháp Chốt Kiến trúc để Duyệt (`Ready for User Approval`) • **Phiên bản:** `1.2` • **Ngày lập:** 18/12/2026  
**Phạm vi địa lý:** Việt Nam (Xe máy, Ô tô & Đi bộ) • **Nền tảng Điện thoại:** **iOS & Android** (bắt buộc từ ngày đầu) • **Triết lý sản phẩm:** **Full Tính năng ngay từ đầu**, kiểm soát rủi ro bằng **Kiến trúc Quản trị 6 Lớp (học chuẩn `generic_robot_control`)**, **Mô hình 6-Lane Parallel Worktree (5–6 Antigravity song song)**, **Chiến lược 4 Anchor Model Chuẩn Vàng** và **Gate PoC phần cứng/dữ liệu nghiêm ngặt**.

**Tài liệu nghiên cứu nền tảng đã xác minh:**
1. Lõi Bản đồ, Định tuyến Xe máy VN, GNSS độ trễ thấp & FinOps: [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md)
2. Giao thức 4 hệ sinh thái RTOS, License Audit & `UWP-NAV v1`: [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md)
3. Thị trường VN, Bộ 6 Trụ cột Tính năng, Khảo sát 38 Model & Responsive Watch UI: [research-vn-market-and-responsive-watch-ui.md](research-vn-market-and-responsive-watch-ui.md)
4. Chiến lược 4 Anchor Model (1 Mẫu Neo / Hãng), Vực gãy SDK, Ma trận Porting & Dự toán Golden Bench: [research-anchor-models-porting-strategy.md](research-anchor-models-porting-strategy.md)
5. Bối cảnh ban đầu: [gmap.md](../gmap.md)

---

## TÓM TẮT ĐIỀU HÀNH (EXECUTIVE OVERVIEW)

| Quyết định Kiến trúc | Chốt phương án v1 | Lý do Kỹ thuật & Kinh doanh |
| :--- | :--- | :--- |
| **Tech Stack Mobile & Core** | **Shared Rust Core (`UniFFI`) + Thin Native UI (`SwiftUI` iOS & `Jetpack Compose` Android)** | Hiệu năng tối đa, không trễ GC/bridge khi xử lý GNSS + ZUPT + mã hóa BLE V2 (`HKDF/AES-CCM/AES-CTR`) + nén Vector/Micro-Bitmap; truy cập trực tiếp 100% SDK gốc (`CoreBluetooth`, `CLServiceSession`, `FLP 3DMA`, `WearEngine`, `ConnectIQ`, `xms-wearable`). |
| **Lõi Dẫn đường & Bản đồ** | **`Ferrostar v0.61` + `Valhalla-VN` (3.9.2/3.9.3) + `MapLibre Native` + `maplibre/martin` + `Meilisearch CE` / `SQLite FTS5` + `Rallista/valhalla-mobile`** | Chặn 100% xe máy lên cao tốc (vá lỗ hổng 615 đoạn `motor_vehicle=yes`), mở hẻm VN không dính lỗi `442`, hỗ trợ địa giới mới 63→34 tỉnh (01/07/2025) & lỗi `đ→d`, giảm độ trễ GPS từ 3–4s xuống `< 250–400 ms`. |
| **Giao thức Đồng hồ Thống nhất** | **`UWP-NAV v1` (`0x01`–`0x06`, Little-Endian, CRC-8)** | 1 chuẩn duy nhất cho mọi hãng: Telemetry `≤ 64 B` (1 Hz + MCU đếm ngược 4–5 Hz), Vector Polyline `200–600 B`, Partial Micro-Bitmap `1,2–2,5 KB`, `WatchEvent 14 B`, và **`CallAlert 0x06` (`< 200 ms`, `RINGING_LOOP` cho Zalo/OTT)**. |
| **Lộ trình Phủ Thiết bị** | • **v1.0 (21 model):** **Xiaomi Vela** (9 model: Band 9/9 Pro/10/10 Pro/11, Watch S4/S5, RW 6; Band 8 Pro Android-only) + **Huawei Lite Wearable** (12 model: GT 4–7 Pro, Fit 3–5 Pro)<br>• **v1.1:** **Amazfit** (14 model Zepp OS 4.2–5.0) + **Garmin Connect IQ**<br>• **v1.2:** **Huawei Watch 5/6/6 Pro** (Full HarmonyOS ArkTS) + **Wear OS** (Samsung Watch 4–7) | Đánh thẳng nhóm volume người dùng lớn nhất tại Việt Nam ở v1.0, đồng thời giữ ranh giới cách ly sạch để mở rộng sang Amazfit, Garmin, HarmonyOS NEXT và Wear OS mà **0% regression** cho các model đã ổn định. |
| **Chống Regression & Vận hành Team AI Song song** | **Modular Monorepo + 6 `git worktree` + `contracts/` đóng băng + `sim-mock/` + `scripts/gate_local --strict` (SHA-256 Sealed, 4 Isolation Gates, Anti-God-File HARD FAIL, `R1/R2/R3`)** | Triệt tiêu căn bệnh *"sửa model B làm lag/vỡ model A"*, chặn phình nợ kỹ thuật từ ngày 1, và cho phép **5–6 Antigravity chạy song song 0 xung đột file** trên cùng 1 GitHub Repo. |
| **Mô hình Chi phí (FinOps)** | **VN Active-Active Primary** (Viettel IDC HN + Bizfly/Vietnix HCM) + **SG Failover** (OVH/Vultr) + **Cloudflare CDN Free / R2 (0 USD Egress)** | **75 USD/tháng** (10k MAU) → **157–225 USD/tháng** (50k MAU) → **238–368 USD/tháng** (100k MAU) — rẻ hơn **110×–230×** Google Maps, bảo toàn biên lợi nhuận gộp **> 93,5%** trên gói bán đứt 89.000 VND. |

---

## PHẦN 1: PHẠM VI SẢN PHẨM & MA TRẬN FULL TÍNH NĂNG

### 1.1. Sáu Trụ cột Tính năng Cốt lõi (Full Scope)

| Trụ cột | Tính năng Chi tiết | Yêu cầu Chấp nhận (Acceptance Criteria) |
| :--- | :--- | :--- |
| **1. Dẫn đường Chuẩn Giao thông VN** | • 3 hồ sơ: **Xe máy** (mặc định, có công tắc *"Ưu tiên đường lớn"*), **Ô tô**, **Đi bộ** (+ tự chuyển *"Gửi xe & đi bộ đoạn cuối"*).<br>• **2–3 tuyến thay thế (`alternates: 2`) + Ghim điểm qua (`Via-Point`)** + bộ xếp hạng bảo đảm Thẻ #1 nhanh nhất & không zig-zag hẻm (`QL.4D` Lào Cai) + **Heading-Aware Reroute** tôn trọng đường tắt người lái chọn.<br>• **Multi-Stop / Shipper Mode** (10–20 điểm dừng, nút *"Đã xong → Điểm tiếp"* trên cổ tay).<br>• **Offline Đa cấp trên R2 (`0 USD` egress):** Tải theo **34 Tỉnh/TP (`15–45 MB`, VD: Khánh Hoà ~27 MB)**, **chọn vùng tự do (Custom Bounding Box)**, hoặc **3 Miền / Toàn VN** + **tự động chuyển mạch ngầm Online → Offline `< 200 ms`** khi server/mạng lỗi.<br>• **1 chạm từ đồng hồ** về Nhà / Cơ quan / Điểm gần đây. | • 0% tuyến xe máy lọt cao tốc/hầm cấm xe máy; Thẻ #1 không bao giờ chậm & zig-zag hơn tuyến thay thế.<br>• 0 lỗi `442` vô lý nhờ 3-Tier Anti-442 Fallback (`35m → 150m → 400m` + Last-Mile Walk).<br>• Server `5xx`/mất 4G/hầm Thủ Thiêm tự chuyển sang `valhalla-mobile` trên máy trong `< 200 ms`. |
| **2. Chạy Tự Do — GSpeed (`Radar Tách Bạch` + `Sport Cockpit`)** | • Không cần đặt điểm đến: điện thoại để túi quần, đồng hồ chuyển sang **Mặc định = `Radar Tách Bạch`** (Biển tốc độ đỏ cực đại giữa + tốc độ Cyan lớn + pill trái Khu dân cư/Cấm rẽ + pill phải Camera + mét) hoặc tùy chọn **`Sport Cockpit`**.<br>• Hỗ trợ cả **đeo cổ tay, gắn ghi-đông xe máy và đeo lên vô-lăng ô tô**. | • Đánh thức màn hình + rung + chớp đỏ khi cách Camera AI `< 300m` hoặc vượt tốc độ (`+0/+3/+5 km/h`).<br>• Hỗ trợ **xoay toàn cục `0°/90°/180°/270°`** đồng nhất như giao diện Bản đồ. |
| **3. Cảnh báo Đặc sản VN (Nghị định 168)** | • 4 tầng ưu tiên: 🔴 Camera đèn đỏ/AI giao lộ → 🟠 Camera tốc độ & Biển khu dân cư 50/60 → 🟡 Đường 1 chiều / Cấm rẽ & Cấm ô tô theo khung giờ / **Cấm dừng–đỗ ngày chẵn – lẻ (`P.131b/c`)** / Đường sắt → 🔵 **Ngập nước mùa mưa & Tắc đường** (v1.0: báo kẹt xe/ngập 1 chạm TTL 30–45p + Hybrid Google Maps Mirror; v1.2+: **Self-Generating Probe Traffic** `0 USD` API ngoài khi đạt ≥ 15k–30k MAU).<br>• **Kiểm tra Quy định Giao thông Tuyến 100% Cục bộ (`0 ms`, đối chiếu ngày chẵn/lẻ & giờ thực trên máy)** ngay tại Route Preview — diệt lỗi *"Chưa kiểm tra được quy định giao thông của tuyến"*.<br>• **Personal Pin 1 chạm + Cộng đồng vòng kín:** Ghim mới có hiệu lực **ngay lập tức cho chính mình** (giải quyết biển báo thiếu ở tỉnh/QL20), đồng thời gửi kiểm duyệt cộng đồng.<br>• **Phân biệt độ tin cậy (`state_flags.b7`):** Biển xác minh **viền đỏ đậm**; tốc độ tham khảo mặc định TT 31/2019 **viền xám nét đứt**.<br>• Tra cứu Phạt nguội theo biển số trên Phone App. | • Bộ lọc chống báo giả 3 lớp (bán kính động + góc hướng `±35°` & bám tuyến `≤ 20m` + Barometer phân tầng cầu vượt/hầm).<br>• Tệp nhị phân cục bộ `< 500 KB`, truy vấn `0 ms` hoàn toàn offline. |
| **4. Nhập địa chỉ & Tiện ích Đô thị 1 Chạm** | • **Share Link 1 chạm (Điểm đơn & Cả Lộ trình Đa điểm `/maps/dir/...`) + Nhập GPX/KML** từ Google Maps, Apple Maps, **Zalo (`geo:` Android / Share Extension + Clipboard iOS)**, Messenger.<br>• **Tìm kiếm tiếng Việt:** Không dấu kể cả `đ→d`, hẻm nhiều xuyệt (`123/45/6`), hiểu song song **63 tỉnh cũ & 34 tỉnh mới (01/07/2025)**; debounce `300–350 ms` + LRU cache 24h + tự fallback `SQLite FTS5` Offline.<br>• **POI dọc tuyến không bắt quay đầu:** Cây xăng, **trạm sạc/đổi pin xe máy điện** (VinFast/Selex/Dat Bike), vá xe, bãi xe, ATM, nhà thuốc. | • `≥ 85–90%` truy vấn VN giải quyết ở Tầng 1 + Tầng 2 (`0 USD` API ngoài).<br>• Thời gian autocomplete `< 120 ms` (VN Primary ping `5–15 ms`); không bao giờ khóa tìm kiếm vì rate-limit CGNAT IPv4 hay lỗi `-1011`. |
| **5. Trợ lý Cổ tay, 4 Style, Nhật ký & Cuộc gọi Zalo** | • **Device Dashboard & Live Watch Preview:** Hiện % Pin, Dung lượng trống (MB), Số app đã cài, Phiên bản Watch App + **Cập nhật `.rpk` 1 chạm 100% Offline** (không đòi đăng nhập lại) + nút **`Gỡ ứng dụng khỏi đồng hồ` 1 chạm** + nút **`Trả kết nối cho Mi Fitness`**.<br>• **4 Kiểu hiển thị + `Tùy chỉnh Chữ & Màu` (khóa trong `clamp()` Safe-Area):** `Bản đồ trực quan` / `Mũi tên tối giản` / **`3D Lane HUD`** / `Radar Tách Bạch & Sport Cockpit`; chỉnh **Cỡ chữ Giờ (`≥ 24–28 px` mặc định)**, Cỡ & màu tên đường (tự tách mã OSM `CT.01; QL.1; AH1` → `CT.01`/`QL.1A`), **Màu nét tuyến**, **Biểu tượng xe**, Zoom, Khoảng cách rung & Xoay (`0°/90°/180°/270°`).<br>• **Hybrid Google Maps Mirror + Decree 168 Radar (Android):** Mặc định **TẮT (Opt-In)** + công tắc 1 chạm, lọc chặt `FLAG_ONGOING_EVENT + CATEGORY_NAVIGATION + nút Thoát` (**bỏ qua xem trước tuyến Glanceable Preview**); khi dẫn đường thật trộn trực tiếp Tốc độ Doppler + Camera phạt nguội cục bộ (`0 ms`) lên đồng hồ (kèm Anti-Confusion Guard).<br>• **Nhật ký Hành trình (`Ride Journal` kiểu Strava — SQLite cục bộ `0 USD`):** Vệt tuyến, km, tốc độ Doppler, camera đã qua, ước tính xăng/điện, **xuất GPX & Thẻ ảnh chia sẻ**.<br>• **Auto Day/Night Map Theme** + **Thanh 3 nút đáy trên đồng hồ** (`[Map | Mũi tên/3D | Bước rẽ]`) + **`Detach ≠ End Trip`** + Điều khiển nhạc.<br>• **`0x06 CallAlert` (`< 200 ms`, `RINGING_LOOP`):** Bộ lọc **`Strict Incoming-Only`** (bắt buộc đủ 2 nút `Nghe + Từ chối`, chặn cuộc gọi Zalo đi `"Đang gọi"`/`usesChronometer`); RTOS hiện Banner gọn 35–40% đỉnh; Wear OS `v1.2` dùng Popup Banner / Native `CallStyle` giữ trọn cử chỉ búng tay Samsung.<br>• Vị trí đậu xe, Thẻ QR nhanh, Dynamic Island iOS, TTS tiếng Việt *(+ 1 dòng ngày Âm lịch offline ở màn Chờ Idle; KHÔNG cài Watchface trong v1.0)*. | • Bấm Back/thoát Watch App **không bao giờ hủy chuyến**; mở lại phục hồi `< 300 ms`.<br>• Cuộc gọi Zalo đến rung `< 200–350 ms` và **0% báo nhầm khi gọi Zalo đi**; Google Maps xem trước tuyến **0% tự nhảy đồng hồ**.<br>• Cài & gỡ `.rpk` 100% Offline trong 3–15s, không bao giờ làm mọc icon `Xiaomi SmartHub`. |
| **6. Trust, Power & Self-Healing Center** | • **Smart AMOLED Sleep, `Auto Eco` & Wrist-Wake (4 chế độ đặt ngay trên Thẻ Thiết bị màn hình chính):** *Luôn sáng* (Zepp OS gọi đủ 3 lệnh trong Foreground Page: `setPageBrightTime + pauseDropWristScreenOff({ duration: 0 }) + setWakeUpRelaunch({ relaunch: true })`) / **`Auto Eco` (ẩn Map đoạn thẳng `> 800m` kèm pill `🍃 Eco • Map bật khi sắp rẽ`, tự bật lại `< 500m`)** / *Dim Sleep 75–80%* / *True-Black OLED Sleep* (tiết kiệm ~80–90% pin, đánh thức `< 150 ms`).<br>• **Im lặng Tuyệt đối Khi Nhàn rỗi (`Zero-Spam Idle Silence` + `Auto-Yield BLE`):** `0` gói `sendMessage`/`ping`/`launchWearApp` chạy nền khi `IDLE` (không sáng đồng hồ GT/Fit mỗi 5–10p giữa đêm!) + tự nhả BLE V2 sau 30s cho Mi Fitness.<br>• **Ma trận Tùy chỉnh Rung (`Haptic Settings Matrix` — chống tê cổ tay cho tài xế Xanh SM/Grab):** Tắt rung tổng + 3 Preset (`Đầy đủ` / `Tài xế: Chỉ Camera & Rẽ <50m` / `Chỉ Phạt nguội`) + 4 công tắc độc lập + Cường độ + Cooldown `≥ 15s`.<br>• **`Anti-Black-Screen Watch Guard` & `Non-Blocking Safe-Boot < 50 ms`:** Mất frame bản đồ `> 5s` tự bung Mũi tên lớn; chống treo cứng Huawei Fit 5 Pro & chống OOM reboot Xiaomi Band 9 Pro lúc khởi chạy.<br>• **OEM-Aware Android Diagnostics Wizard:** Deep Intent tự động theo ROM (**HyperOS, OneUI, ColorOS Associated Launch, OriginOS, EMUI**) + `<queries>` đủ `com.xiaomi.wearable` & `com.mi.health` + hướng dẫn xử lý Huawei treo `Updating`.<br>• **Self-Healing Auto-Reconnect** (`1s→2s→4s→8s`), Watchdog `5s/10s`, nút **"Dọn phiên & Kết nối lại sạch"**, Rain Lock, công tắc GPS thực vs `+5%`, ASCII CN. | • **0 lần reboot/treo cứng/OOM** lúc khởi chạy (Band 9 Pro / Fit 5 Pro) và trong bài Endurance Soak Test **4 giờ liên tục (14.400 nhịp 1 Hz)**.<br>• **0 lần tự đánh thức đồng hồ khi `IDLE`** trong bài kiểm thử qua đêm 8 giờ.<br>• Tiêu hao pin Mi Band ở chế độ True-Black OLED Sleep `< 3–4% / 45 phút`. |

### 1.2. Chuẩn Dùng thử Không rào cản, Hỗ trợ Máy Nội địa CN (Non-GMS) & Cổng CI Bản địa hóa
1. **Dùng thử 7 ngày Không ép IAP (Frictionless Non-IAP Trial):**
   - Quản lý Trial 7 ngày & gói Freemium trực tiếp trên Backend Entitlement (`Account + Device ID`), **tuyệt đối không trói vào Apple StoreKit / Google Play Subscription** → không bao giờ gặp lỗi `SKError.paymentNotAllowed` trên iPhone bật Screen Time / hạn chế thanh toán.
2. **Thanh toán 100% Đúng Luật Store (KHÔNG vi phạm `3.1.1` / `Payments Policy`) & Phân phối Tách bạch cho Máy Nội địa CN / Non-GMS:**
   - **TUYỆT ĐỐI CẤM nút *"Nhập mã quà tặng / mã kích hoạt"* mua bằng chuyển khoản ngân hàng** trong bản app phát hành trên **Apple App Store** (vi phạm Guideline `3.1.1`) và **Google Play Store tại Việt Nam** (Việt Nam không nằm trong chương trình *User Choice Billing* — vi phạm *Payments Policy* có nguy cơ khóa vĩnh viễn tài khoản Developer!).
   - **Bản App Store (iOS) & Google Play (Android GMS):** Cung cấp đầy đủ gói mua gốc qua Apple IAP & Google Play Billing (hỗ trợ sẵn MoMo, ZaloPay, ShopeePay, ATM nội địa, trừ tiền nhà mạng tại VN) + **đồng bộ tài khoản đa nền tảng hợp pháp theo Apple Guideline `3.1.3(b)`** (không link/gợi ý mua ngoài trong app; mã tặng miễn phí dùng Store Offer/Promo Codes chính chủ).
   - **Chống treo `"Đang tải giá từ Google Play..."` & Hỗ trợ Máy Nội địa CN / Non-GMS (`Vivo OriginOS`, Xiaomi CN, Oppo CN, Huawei):**
     - **Không khóa Trial / đăng nhập bằng Google Play Integrity** (dùng tài khoản/OTP + soft Hardware Keystore attestation).
     - Màn hình Billing đặt **timeout `8 giây` + nút Thử lại + hướng dẫn 2 bước làm mới cache Play Store** khi đổi vùng Play; tự nhận diện máy không có GMS (`isGooglePlayServicesAvailable != SUCCESS`) trong `1 giây` để hướng dẫn cài **bản phân phối riêng trên Huawei AppGallery (AppGallery IAP) hoặc Direct APK trên Website chính thức** (bản Direct APK ngoài CH Play hỗ trợ **VietQR / thanh toán nội địa hợp pháp**, xuất hóa đơn thuế đầy đủ).
3. **CI Localization, Strict Error Taxonomy & CGNAT-Safe Rate Limiting Gate:**
   - Mọi mã lỗi từ Rust Core, Swift, Kotlin, BLE SDK và Watch (bao gồm `RPK_PREPARE_TIMEOUT`, `paymentNotAllowed`, `NSURLErrorDomain -1011`, `WESErrorCode`, `BLE_QUEUE_FULL`, `442`, `429`, `5xx`) bắt buộc nằm trong `ErrorCatalog` tiếng Việt kèm hướng dẫn từng bước — **tách bạch tuyệt đối lỗi mạng/server (`5xx/429/Timeout` → tự rơi êm sang Offline `< 200 ms`) khỏi `442 No Path`**.
   - Áp debounce tìm kiếm `300–350 ms` + LRU cache 24h + **rate-limit theo token thiết bị (tuyệt đối KHÔNG ban cứng IPv4 vì CGNAT 4G Việt Nam)** để người dùng test/tìm địa chỉ liên tục không bao giờ bị khóa oan.
   - CI tự động **FAIL build** nếu bất kỳ enum lỗi hoặc i18n key nào thiếu bản dịch hoặc phát hiện chuỗi dạng `UPPER_SNAKE_CASE` / `NSURLErrorDomain` lọt vào lớp hiển thị UI.
4. **Onboarding Không Rào cản (`Zero-Blocker Offline Onboarding`) & Không Lỗi Cụt Đường (`Zero Dead-End Auth`):**
   - Nhúng tóm tắt Điều khoản & Chính sách **100% Offline trong app** — ô tích *"Đồng ý chính sách"* không bao giờ chờ WebView/server; vùng bấm tối thiểu **`48×48 dp` (`44×44 pt` iOS)** tách sạch khỏi link chữ, bọc `ScrollView` và chạy kiểm thử tự động CI ở **Chế độ Máy bay + Cỡ chữ hệ thống `200%`**.
   - Dùng **Refresh Token tự gia hạn ngầm** cho mọi tính năng Cloud; nếu phiên thực sự hết hạn luôn đặt nút CTA **`Đăng nhập lại ngay`** ngay trên thẻ thông báo (riêng cài/cập nhật `.rpk` đồng hồ chạy 100% Offline, không bao giờ đòi đăng nhập!).

---

## PHẦN 2: KIẾN TRÚC HỆ THỐNG TỔNG THỂ & TECH STACK HIỆU NĂNG CAO

### 2.1. Sơ đồ Kiến trúc End-to-End

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│                       WATCH RTOS ECOSYSTEM (38+ MODELS)                      │
│  v1.0: Xiaomi Vela (.rpk: Capsule/BandPro/Watch) │ Huawei Lite (.hap JS)     │
│  v1.1: Amazfit Zepp OS 5.0 (.zab)          │ Garmin Connect IQ (.iq)         │
│  v1.2: Huawei Full HarmonyOS (.hap ArkTS)  │ Wear OS Companion (DataLayer)   │
│  • MCU Local 4-5 Hz Countdown • Safe-Area Geometry • Smart OLED Sleep/Wake   │
│  • Local RINGING_LOOP (Zalo)  • Watchdog 5s/10s    • Root Global Rotation    │
└────────────────────────────────────▲─────────────────────────────────────────┘
                                     │ UWP-NAV v1 (0x01..0x06, Little-Endian)
                                     │ 3-Tier Latest-Only Single-In-Flight TX
┌────────────────────────────────────▼─────────────────────────────────────────┐
│               MOBILE APP (THIN NATIVE SHELL + SHARED RUST CORE)              │
│ ┌───────────────────────────────────┐ ┌────────────────────────────────────┐ │
│ │ iOS Thin Shell (Swift / SwiftUI)  │ │ Android Thin Shell (Kotlin/Compose)│ │
│ │ • CLUpdate(.automotiveNavigation) │ │ • FLP (3DMA, delay=0) + GPS_PROV   │ │
│ │ • CLServiceSession + BG Session   │ │ • FGS (connectedDevice|location)   │ │
│ │ • CoreBluetooth (Central/Periph)  │ │ • NotificationListener (Zalo/GMaps)│ │
│ │ • WearEngine iOS / ConnectIQ.xcfw │ │ • xms-wearable / WearEngine / CIQ  │ │
│ │ • UIDocumentPicker (Mi Fitness)   │ │ • AudioManager + OEM Deep Intents  │ │
│ │ • MapLibre Native + DynamicIsland │ │ • MapLibre Native + geo: Intent    │ │
│ └─────────────────┬─────────────────┘ └─────────────────┬──────────────────┘ │
│                   └──────────────────┬──────────────────┘                    │
│                                      ▼ UniFFI (Zero-copy FFI bindings)       │
│ ┌──────────────────────────────────────────────────────────────────────────┐ │
│ │                    SHARED RUST CORE (`core-rust/`)                       │ │
│ │ • Ferrostar v0.61 Nav State Machine + Pure RAM Trip FSM (`trip_id`)      │ │
│ │ • GNSS Sensor Fusion (ZUPT bất biến góc xoay + Barometer + Extrapolator) │ │
│ │ • SpeedCam Local R-Tree Engine (<500 KB, 3-Layer False-Positive Filter)  │ │
│ │ • UWP-NAV v1 Codec + 3-Tier TX Scheduler + Long-Straight Map Throttler   │ │
│ │ • Clean-Room Xiaomi BLE V2 Crypto (SPP v2, HKDF-SHA256, AES-CCM/CTR)     │ │
│ │ • Vector Polyline Simplifier (Douglas-Peucker Int8) + Partial PNG Packer │ │
│ │ • VN Address Preprocessor (`đ→d`, 63→34) + Street Abbreviator + ErrorMap │ │
│ │ • Offline Bridge (`valhalla-mobile` v0.6.6 + SQLite FTS5 + MBTiles)      │ │
│ └──────────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────┬─────────────────────────────────────────┘
              │ Online API (HTTPS)   │                    │ Offline Packs & Deltas
              ▼                      │                    ▼
┌────────────────────────────────────┴──────┐  ┌───────────────────────────────┐
│ Cloudflare DNS Load Balancer + CDN Free   │  │ Cloudflare R2 (0 USD Egress)  │
│  • Edge Cache HAN & SGN (95-99% HIT .mvt) │  │  • vn_{north,central,south}   │
│  • Geo-steering & Active Health Failover  │  │    .mbtiles + valhalla.tar.zst│
└──────────────┬────────────────────────────┘  │  • places_vn.sqlite.zst       │
       ┌───────┴──────────────────────┐        │  • speedcam_vn_delta.bin      │
       ▼                              ▼        │  • signed_profiles_override   │
┌─────────────────────────────┐ ┌───────────────────────────┐ └────────────────┘
│ PRIMARY: VN ACTIVE-ACTIVE   │ │ FAILOVER: SINGAPORE       │
│ • VN-1: Viettel IDC (HN)    │ │ • SG-1: OVH / Vultr SG    │
│ • VN-2: Bizfly/Vietnix (HCM)│ │   (Dự phòng DC nội địa)   │
│   - Valhalla-VN 3.9.3 (RAM) │ │                           │
│   - Meilisearch CE v1.60.2  │ │ [MONTHLY BUILD PIPELINE]  │
│   - Martin (.pmtiles→.mvt)  │ │ • Spot VM 8v/16G (2h/mo)  │
│   - Auth / Entitlement API  │ │ • Osmium → Valhalla 3.9.2 │
│   - PostgreSQL + Sentry     │ │   → Planetiler → DuckDB   │
└─────────────────────────────┘ └───────────────────────────┘
```

### 2.2. Nguyên tắc Chọn Tech Stack & Ranh giới Trách nhiệm
- **Tại sao KHÔNG chọn Flutter / React Native cho ứng dụng này:** Ứng dụng có 4 điểm chạm nền tảng sâu (`CoreBluetooth` State Restoration + `CBPeripheralManager`, `CLServiceSession` iOS 18, `MapLibre Native` GPU texture tùy biến tắt `1.1×` lag, SDK nhị phân của 4 hãng đồng hồ và `NotificationListenerService` Android). Dùng lớp cross-platform UI phải viết plugin cầu nối nặng nề cho cả 4 SDK đồng hồ và tăng rủi ro giết nền (OOM/Jetsam trên iPhone RAM 4–6 GB).
- **Quy tắc Vàng phân tách `Rust Core` vs `Thin Native Shell`:**
  - **100% logic nghiệp vụ, toán học, giao thức và chống lỗi nằm trong `core-rust/`** (viết 1 lần, test 1 lần, không bao giờ lệch hành vi giữa iOS và Android).
  - **SwiftUI & Jetpack Compose chỉ làm đúng 3 việc:** (1) Vẽ giao diện điện thoại mượt 60–120 fps + MapLibre View; (2) Hứng sự kiện hệ điều hành (GNSS, BLE I/O bytes, Notification, AudioManager, IAP, Deep Intents); (3) Bơm byte/event qua `UniFFI` vào Rust Core và nhận lệnh hành động trả ra.

---

## PHẦN 3: KIẾN TRÚC QUẢN TRỊ CHỐNG NỢ KỸ THUẬT, CHỐNG REGRESSION & VẬN HÀNH 6-LANE PARALLEL WORKTREE

Kiến trúc Phần 3 kế thừa toàn bộ kỷ luật công nghiệp của hệ thống `generic_robot_control` (*Contract-First, SDK Feed SHA-256, Isolation Gates, SHA-256 Governance Seal, Risk Tiers `R1/R2/R3`*) đồng thời **né triệt để 3 vết sẹo phình context** (cấm 2 cây `docs/` song song, khóa cứng `CURRENT_STATE.md`/`DEBT.md ≤ 150 dòng`, và dọn root + `.audit/` tự động). Mục tiêu kép: **(1) 0% regression chéo giữa 38+ model đồng hồ**, và **(2) chạy song song 5–6 cửa sổ Antigravity trên cùng 1 GitHub Repo với 0 Merge Conflict**.

### Lớp 1: Modular Monorepo với Ranh giới Cứng như Multi-Repo (`contracts/` Độc lập + `sim-mock/` + 1 Cây `docs/`)

```text
navi2/
├── AGENTS.md                       # Luật vận hành ngắn (<60 dòng, SHA-256 niêm phong)
├── CURRENT_STATE.md                # Ảnh chụp sống (HARD CAP <= 150 dòng, CHỈ AG-0 ghi)
├── DEBT.md                         # Nợ kỹ thuật ĐANG MỞ (HARD CAP <= 150 dòng, CHỈ AG-0 ghi)
├── contracts/                      # TẦNG 0: ZERO-DEPENDENCY (depends_on: [], READ-ONLY trong Wave!)
│   ├── CONTRACTS_SHA256.txt        # Hash niêm phong toàn bộ hợp đồng (tag contracts-v1.0.0)
│   ├── uwp-nav-v1/                 # Schema byte 0x01..0x06 + golden/negative .bin fixtures
│   ├── uniffi/navi_core.udl        # Hợp đồng FFI đóng băng giữa Rust Core ↔ Swift / Kotlin
│   ├── api/openapi-v1.yaml         # Hợp đồng HTTP Mobile ↔ Backend (Routing/Search/Auth)
│   ├── profiles/device_profile.schema.json
│   ├── errors/error_catalog.json   # Toàn bộ enum mã lỗi + chuỗi tiếng Việt 100%
│   └── design-tokens/              # tokens.json + 22 SVG nguồn + build-assets.mjs
├── sim-mock/                       # TẦNG MOCK TẤT ĐỊNH (Cho phép 5 worker chạy độc lập ngày 1!)
│   ├── navi-mock-phone/            # Phát gói UWP-NAV 0x01..0x06 cho AG-5 test Watch không cần Phone
│   ├── navi-mock-core/             # Stub UniFFI Swift & Kotlin cho AG-3/AG-4 dựng UI ngày 1
│   └── navi-mock-api/              # OpenAPI mock server cho Mobile không cần chờ Backend
├── core-rust/                      # TẦNG 1: SDK PRODUCER (Không chứa `if model == "..."`!)
│   ├── nav-engine/                 # Ferrostar wrapper, Pure RAM Trip FSM, Arrival Hysteresis
│   ├── gnss-fusion/                # ZUPT bất biến góc xoay, Barometer, Doppler speed
│   ├── speedcam-engine/            # R-Tree <500KB, 3-layer filter, Odd/Even P.131b/c, Personal Pin
│   ├── uwp-codec-scheduler/        # Implement contracts/uwp-nav-v1 + 3-Tier Latest-Only TX
│   ├── map-packer/                 # Douglas-Peucker Int8 Vector + Partial PNG 4-16 màu
│   ├── ble-v2-cleanroom/           # Clean-room Xiaomi BLE V2 (SPP v2, HKDF, Step-2 HMAC, AES-CCM/CTR)
│   └── uniffi-sdk-producer/        # Đóng gói NaviCore.xcframework + navi-core.aar + CORE_SDK_SHA256.txt
├── profiles/                       # TẦNG 2A: HỒ SƠ MODEL BẤT BIẾN (38+ file JSON độc lập)
│   ├── xiaomi/{band9,band9pro,band10,band10pro,band11,watch_s4,watch_s5,rw6,band8pro}.json
│   ├── huawei/{gt4,gt5,gt6,gt7,fit3,fit4,fit5,watch5,watch6}.json
│   ├── amazfit/{active2,balance2,balance3,bip6,bip_max,trex3pro,...}.json
│   └── garmin/{lowmem,midmem,highmem}.json
├── adapters/                       # TẦNG 2B: ADAPTER VẬN CHUYỂN TÁCH RỜI (CẤM IMPORT CHÉO!)
│   ├── xiaomi-ios-blev2/           ├── xiaomi-android-xms/
│   ├── huawei-wearengine-ios/      ├── huawei-wearengine-android/
│   ├── amazfit-direct-ble/         ├── garmin-ciq/
│   └── wearos-datalayer/           # v1.2
├── watches/                        # TẦNG 3: APP ĐỒNG HỒ SINGLE-CODEBASE (`shared/`+`targets/`) + WATCH_ARTIFACTS_SHA256.txt
│   ├── xiaomi-vela/                # 1 codebase (`conditional-compilation-webpack-plugin` + `--enable-jsc`) → 3 `.rpk`:
│   │   └── {shared/, targets/{capsule (192), bandpro (336/DPR 2.1), watch (466)}}
│   ├── huawei-shared-core/         # Lõi thuần ArkTS-Safe Strict TS (0 SDK import) biên dịch 2 đích: ES5 & .ets
│   ├── huawei-lite-js/             # DevEco 3.1 FA Model (`compatible: 6`) → 1 `.app` (2 thin HAP `"408*480"` & `"466*466"`)
│   ├── huawei-next-arkts/          # DevEco 5+/6+ Stage Model ArkTS (.hap cho Watch 5/6 — v1.2, tách cứng Lite!)
│   ├── amazfit-zeppos/             # Zeus CLI 1 `.zab` cho 14 mẫu (`s-390/s-432/r-466/r-480`, minVersion 4.2 — v1.1)
│   ├── garmin-monkeyc/             # `monkey.jungle` 1 `.iq` (`source-shared`/`source-standard`/`source-lowmem` — v1.1)
│   └── wearos-kotlin/              # Popup Banner / Native CallStyle (v1.2)
├── mobile-ios/                     # SwiftUI Thin Shell (chỉ tiêu thụ NaviCore.xcframework + contracts/)
├── mobile-android/                 # Jetpack Compose Thin Shell (chỉ tiêu thụ navi-core.aar + contracts/)
├── backend/                        # Valhalla-VN patch, Meilisearch ETL, Martin, R2 34-tỉnh, Auth API
├── shared_status/                  # Báo cáo riêng từng Lane (LANE_BACKEND.md..LANE_WATCHES.md, 0 conflict!)
├── scripts/                        # gate_local.{py|sh}, lock_rules.{py|sh}, verify_lane_scope.py, setup_worktrees.ps1
├── tests/
│   ├── golden-traces/              # 5 bộ trace GPS + BLE + Zalo Call + Idle 8h thực chiến VN
│   └── virtual-watch-sim/          # Giả lập trần RAM/MTU/ACK của toàn bộ 38+ DeviceProfile
├── docs/                           # DUY NHẤT 1 CÂY DOCS (R1–R6; KHÔNG tạo repo-docs song song!)
│   ├── 00_INDEX.md                 # Điểm vào duy nhất
│   ├── structure/{modules.json,module-layout.md,boundary-walkthroughs.md}
│   ├── decisions/                  # ADR-001..ADR-005 bất biến (đổi hướng dùng `supersedes`)
│   ├── lanes/                      # Lane Briefs (LANE_BACKEND.md .. LANE_WATCHES.md)
│   ├── roadmap/<M0..M3>/           # Milestone Trio: PLAN.md + TASKS.md + ACCEPTANCE.md
│   ├── plans/                      # Unit plans & <id>-checkpoint.md
│   └── history/                    # Lưu trữ log đã đóng (SP_LOG.md, DEBT_CLOSED.md)
└── debug_output/                   # Toàn bộ log, probe, scratch (gitignored; cấm rác ở root!)
```

- **Sổ đăng ký `14 Logical Modules (M01..M14)` trong `docs/structure/modules.json`:** Định nghĩa tường minh `paths`, `depends_on` (DAG không vòng), `public_entry`, `responsibility_in`, `scope_out` và `risk_tier` (`M01 Contracts`, `M02 NavEngine`, `M03 GnssFusion`, `M04 SpeedCamEngine`, `M05 UwpProtocol`, `M06 MapPacker`, `M07 BleV2CleanRoom`, `M08 UniFfiSdk`, `M09 BackendVnData`, `M10 MobileIos`, `M11 MobileAndroid`, `M12 WatchXiaomiVela`, `M13 WatchHuaweiLite`, `M14 WatchV11V12`).
- **Tài liệu `docs/structure/boundary-walkthroughs.md`:** Truy vết đầu-cuối **5 luồng sống còn** (*Routing/Offline Fallback*, *GNSS→UWP 4Hz*, *BLE V2 Clean-Room + WAL + Step-2 HMAC*, *Zalo Incoming `0x06`*, *Offline 34-Tỉnh R2*) bảo đảm không có logic bị nhét nhầm tầng.
- **Sẵn sàng tách Outsource trong 5 phút:** Nhờ `core-rust` xuất bản binary SDK (`CORE_SDK_SHA256.txt`) và `sim-mock/navi-mock-phone` độc lập, bất kỳ hãng đồng hồ nào trong `watches/*` đều có thể tách thành repo riêng giao nhà thầu ngoài mà **0% rò rỉ mã nguồn core**.

### Lớp 2: Hồ sơ Thiết bị Bất biến (`DeviceProfile`) + Remote Config Ed25519 + Pin Artifact SHA-256
Mỗi model có 1 file JSON độc lập khớp `contracts/profiles/device_profile.schema.json` (ví dụ `profiles/xiaomi/band9.json`):
```json
{
  "model_id": "xiaomi.band9",
  "vendor": "xiaomi_vela",
  "archetype": "CAPSULE",
  "resolution": [192, 490],
  "corner_radius_px": 0,
  "min_map_app_ver": "1.0.0",
  "pinned_rpk_sha256": "<pinned-at-release>",
  "transport": { "max_msg_bytes": 940, "ble_chunk_bytes": 244, "force_unlock_ms": 800, "ack_window": 4 },
  "render": {
    "tier": "MICRO_BITMAP_PARTIAL",
    "partial_viewport_portrait": [176, 200],
    "partial_viewport_landscape": [148, 172],
    "max_png_bytes": 2500,
    "long_straight_freeze_m": 800,
    "active_map_refresh_s": 4
  },
  "power": { "default_sleep_mode": "TRUE_BLACK_OLED", "keep_screen_on": true, "accel_wake_interval_ms": 200 },
  "haptic": { "driver": "SETTIMEOUT_EMULATION" },
  "quirks": { "single_ble_session_conflict_mifitness": true, "cn_fw_ascii_fallback_opt": true }
}
```
- **Remote Config Override ký số Ed25519:** Khi hãng đồng hồ tung firmware OTA làm lệch MTU hoặc giảm RAM trên 1 model cụ thể, đẩy gói JSON override đã ký **riêng cho đúng `(model_id, fw_ver)` trong 5 phút** mà không cần chờ duyệt App Store và không chạm 37 model còn lại.
- **Pin Artifact SHA-256 (`WATCH_ARTIFACTS_SHA256.txt` & `CORE_SDK_SHA256.txt`):** Nâng cấp `watch.rpk` cho Watch S5 không bao giờ bắt buộc thay `capsule.rpk` đang chạy siêu mượt của Band 9.

### Lớp 3: Hợp đồng `contracts/` Đóng băng (Append-Only + Golden Binary Fixtures)
- Không bao giờ sửa ý nghĩa hoặc độ dài trường đã phát hành trong `0x01`–`0x06`, `uniffi.udl` hay `openapi-v1.yaml`. Mở rộng chỉ qua bit dự phòng (`flags`) hoặc `msg_type` mới (`0x07+`) thương lượng tại `0x01 Handshake`.
- Mọi thay đổi `contracts/` phải tạo **ADR mới** (`docs/decisions/ADR-XXX.md`, bất biến sau khi duyệt, đổi hướng bằng `supersedes`), kèm **negative & round-trip fixtures** và cập nhật `CONTRACTS_SHA256.txt` bởi duy nhất `AG-0`.

### Lớp 4: Cổng Kiểm định Fail-Closed (`scripts/gate_local --strict`) + 4 Isolation Gates + Golden Trace Replay
Mọi PR và mọi lần commit bắt buộc vượt qua **1 lệnh duy nhất `scripts/gate_local --strict [--lane=<id>]`** (FAIL-CLOSED):
1. **Protected Governance Checksums (`lock_rules`):** Xác minh SHA-256 các file niêm phong (`AGENTS.md`, `scripts/gate_local`, `docs/structure/modules.json`, `contracts/CONTRACTS_SHA256.txt`, `ACCEPTANCE.md` đang chạy) trong `.audit/protected_checksums.sha256` — ngăn việc âm thầm nới lỏng rule hay skip test!
2. **Root Hygiene, Doc Budget & `.audit/` Auto-Prune:** **HARD FAIL** nếu có file rác/log/binary nằm ngoài `debug_output/`, nếu `CURRENT_STATE.md > 150 dòng` hoặc `DEBT.md > 150 dòng`; tự động giữ tối đa 10 thư mục chạy gần nhất trong `.audit/`.
3. **Anti-God-File Size Caps (HARD FAIL ngay từ ngày 1):** `≤ 400 dòng` (Rust core), `≤ 300 dòng` (adapter/service/backend), `≤ 280 dòng` (SwiftUI/Compose UI), `≤ 180 dòng` (contract/header), `≤ 200 dòng` (DB schema).
4. **4 Cổng Cô lập Chuyên biệt (`Isolation Gates`):**
   - **`CrossVendorIsolationGate` & `LaneScopeGate`:** Cấm `adapters/<A>` import `adapters/<B>`; cấm `watches/huawei-lite-js` và `watches/huawei-next-arkts` import lẫn nhau (chỉ cùng tiêu thụ thư viện thuần không phụ thuộc SDK `watches/huawei-shared-core/`); **HARD FAIL** nếu nhánh `lane/<X>` sửa dù 1 dòng ngoài `Write Scope` được cấp!
   - **`WatchSafetyTokenScanGate`:** Quét tĩnh **HARD FAIL** khi phát hiện token gây chết đồng hồ:
     - *Huawei Lite JS:* cấm `sendFile`, cấm `P2pClient.ping` đồng bộ trong `onInit`, cấm `margin` âm CSS, cấm cú pháp ES6 (`let`/`const`/`=>`, kiểm bằng `acorn --ecma5`), cấm `setInterval < 200ms`, **cấm `screenWindow` chứa `"480*408"` (bắt buộc `"408*480"`), cấm `compileSdkVersion`/`60101024` của DevEco 6.x, khóa `apiVersion.compatible <= 6`**.
     - *Xiaomi Vela:* cấm `0xFFFFFFFF` trong `app_capability`, cấm `@system.bluetooth.ble`/`vibrator.start` ở `capsule`/`bandpro`, cấm decode PNG trong `onInit`, **bắt buộc `deviceTypeList` chỉ chứa `"watch"` (cấm `"band"` trong `manifest.json`), bắt buộc có quyền `hapjs.permission.DEVICE_INFO`, cấm `designWidth: 466` ở target `capsule`/`bandpro`**.
     - *Amazfit Zepp OS:* **cấm `mstConnect`/`mstStartScan` trong thư mục `app-service/`** (chỉ chạy trong Foreground Page), **cấm `pauseDropWristScreenOff(true)`** (bắt buộc truyền object `{ duration: ... }`), khóa `minVersion <= "4.2"`.
     - *Garmin Monkey C:* cấm `dc.drawPolyline`, bắt buộc `try/catch (e instanceof Attention.BacklightOnTooLongException)` quanh `Attention.backlight`, **cấm gọi `.gyro` không có `has :gyro` (`FR 165` thiếu Gyroscope), cấm ánh xạ cứng phím giữa Venu 3 (`CIQQA-3734`)**.
   - **`StoreComplianceGate`:** Quét source, dependencies và binary Release của bản `App Store / Google Play` **HARD FAIL** nếu thấy: (a) chuỗi cấm thanh toán ngoài (`Nhập mã quà tặng`, `chuyển khoản` — bảo vệ tài khoản khỏi Apple `3.1.1` / Play VN); (b) dependency **AGPL/GPL** (`cargo-deny`/Gradle/SPM); (c) key/mã lỗi thô (`NSURLErrorDomain`, `RPK_PREPARE_TIMEOUT`, `MICRO_PAYMENTS_RESTRICTED_TITLE`) thiếu bản dịch tiếng Việt; (d) đường dẫn máy dev (`Users/brand`, `OneDrive`) rò rỉ trong binary!
   - **`AntiFakeNavTelemetryGate` (Golden Trace Replay trên 38+ Virtual Watch Simulators):** Replay tự động **5 bộ dấu vết thực chiến VN** (`trace_01_hcm_alleys`, `trace_02_tunnel_overpass`, `trace_03_highway_150km_4h`, `trace_04_decree168_zalo_storm` gồm cả gọi Zalo đi vs gọi đến + Google Maps Glanceable Preview, `trace_05_ble_drop_idle_8h`) + UI Onboarding Smoke Test (**Chế độ Máy bay + cỡ chữ `200%`**) — yêu cầu **100% PASS, 0 skipped**.

### Lớp 5: Bộ Phần cứng Chuẩn Vàng, Telemetry & Staged Rollout
- **Golden Hardware Bench Chuẩn Vàng theo Chiến lược 4 Anchor Model (~11,9 triệu VNĐ trọn gói 2 đợt — xem chi tiết [research-anchor-models-porting-strategy.md](research-anchor-models-porting-strategy.md#L316-L345)):**
  - *Đợt 1 (`v1.0`, bắt buộc 3 đồng hồ ~5,2 triệu VNĐ):* **`Xiaomi Smart Band 9`** *(Anchor #1)* + **`Xiaomi Smart Band 9 Pro`** *(bắt buộc khóa vực gãy OOM 1,71× không thể giả lập)* + **`Huawei Watch Fit 5`** *(Anchor #1 Lite Wearable)*. *(Tùy chọn QA tiền phát hành: `Huawei Watch GT 5` + 1 máy Xiaomi CN).*
  - *Đợt 2 (`v1.1`, bắt buộc 2 đồng hồ ~6,7 triệu VNĐ):* **`Amazfit Bip 6`** *(Anchor #1 Zepp OS 5.0; tùy chọn QA: `Active 2 Round`)* + **`Garmin Forerunner 165`** *(Anchor #1 duy nhất, thay `FR 265` tiết kiệm ~4,8 triệu VNĐ)*.
  - *Điện thoại Bench:* **iPhone iOS 17/18 RAM 4–6 GB** *(ưu tiên RAM 4–6 GB để tái hiện sớm iOS Jetsam)* + **Android GMS** + **Android nội địa CN (OriginOS/ColorOS/HyperOS)**.
- **Per-Device Health Telemetry & Canary Rollout (`5% → 25% → 100%`):** Theo dõi `(model_id, watch_fw, watch_app_ver, phone_os, phone_oem)` — tự giữ/hoàn tác nếu `ble_disconnect_rate`, `map_fallback_pct` hoặc crash của bất kỳ 1 model nào tăng `> 1,5%`.

### Lớp 6: Phân tầng Rủi ro `R1/R2/R3`, Kỷ luật Unit & Mô hình **6-Lane Parallel Worktree (5–6 Antigravity Song song)**

1. **Kỷ luật Unit & Phân tầng Rủi ro (`R1 / R2 / R3`):**
   - Mỗi unit gọn **`2–5 files`**, trần **`≤ 800` dòng diff**; tách riêng PR `Feature` vs `Refactor` vs `Device-Fix` (mọi nợ phát sinh ngoài phạm vi ghi vào `DEBT.md` qua `AG-0`).
   - **`R1` (Thấp — docs, copy, UI static):** Kiểm chứng liên quan + self-review.
   - **`R2` (Trung bình — tính năng, UI, adapter, search, offline):** Unit plan (`docs/plans/<id>.md`) + regression tests + `gate_local --strict` PASS + soát chéo độc lập read-only bằng **`brand-spec-reviewer` & `brand-code-reviewer`**.
   - **`R3` (Nguy kịch — `Valhalla-VN` chống lọt cao tốc, `ble-v2-cleanroom` crypto, `Watch Safe-Boot` chống brick/treo đồng hồ, `StoreComplianceGate`, sửa file quản trị):** Đủ `R2` + property/negative/soak tests + **bắt buộc chủ dự án duyệt trước khi merge hoặc chạy phần cứng thật**.

2. **Bản đồ Vận hành `6-Lane Parallel Worktree` trên cùng 1 GitHub Repo (Zero File Overlap):**
   Tạo 6 thư mục `git worktree` riêng biệt trên ổ đĩa (mỗi cửa sổ Antigravity mở 1 thư mục & 1 nhánh Git độc lập, không đụng file build của nhau):

| Cửa sổ Antigravity | Vai trò & Thư mục Worktree | Nhánh Git | **Quyền GHI Độc quyền (`Write Scope`)** | Chỉ ĐỌC (`Read-Only`) |
| :---: | :--- | :--- | :--- | :--- |
| **AG-0** *(Nhạc trưởng)* | Architect, Contracts & Integrator (`main/`) | `main` / `integration` | `contracts/**`, `docs/**`, `scripts/**`, `sim-mock/**`, `AGENTS.md`, `CURRENT_STATE.md`, `DEBT.md` | Toàn repo |
| **AG-1** | Backend & VN Data (`wt-backend/`) | `lane/backend` | `backend/**`, `shared_status/LANE_BACKEND.md` | `contracts/` |
| **AG-2** | Rust Core & BLE V2 Crypto (`wt-core/`) | `lane/core-rust` | `core-rust/**`, `profiles/**`, `shared_status/LANE_CORE.md` | `contracts/`, `tests/golden-traces/` |
| **AG-3** | iOS Native & Adapters (`wt-ios/`) | `lane/mobile-ios` | `mobile-ios/**`, `adapters/xiaomi-ios-blev2/**`, `adapters/huawei-wearengine-ios/**`, `shared_status/LANE_IOS.md` | `contracts/`, `sim-mock/` |
| **AG-4** | Android Native & Adapters (`wt-android/`) | `lane/mobile-android` | `mobile-android/**`, `adapters/xiaomi-android-xms/**`, `adapters/huawei-wearengine-android/**`, `shared_status/LANE_ANDROID.md` | `contracts/`, `sim-mock/` |
| **AG-5** *(hoặc tách 5A/5B)* | RTOS Watches `v1.0` (`wt-watches/`) | `lane/watches-v1` *(hoặc `watches-xiaomi` + `watches-huawei`)* | `watches/xiaomi-vela/**`, `watches/huawei-shared-core/**`, `watches/huawei-lite-js/**`, `shared_status/LANE_WATCHES.md` | `contracts/`, `sim-mock/navi-mock-phone/` |

3. **Nhịp Sóng Đồng bộ (`Wave 0 → Wave 1..N`):**
   - **Wave 0 (Chỉ chạy 1 cửa sổ `AG-0` — Tuần tự bắt buộc):** Dựng GitHub Repo, khung Governance + `gate_local --strict` + GitHub Actions CI (`LaneScopeGate`), hoàn tất **PoC-D1 (`Valhalla-VN`)**, **đóng băng `contracts/` (`tag: contracts-v1.0.0`)** + 3 bộ `sim-mock/`, tạo sẵn 5 thư mục `git worktree` + `docs/lanes/LANE_*.md`.
   - **Wave 1..N (Mở bung 5–6 Antigravity chạy song song tối đa):** Mỗi worker đọc đúng 3 file (`AGENTS.md` → `docs/lanes/LANE_<X>.md` → `contracts/`), code + chạy `gate_local --strict --lane=<X>` xanh 100%, ghi báo cáo ngắn vào `shared_status/LANE_<X>.md` (nếu cần đổi contract thì ghi đề xuất `CR`, **cấm tự sửa `contracts/`**), rồi mở PR lên GitHub.
   - **Kết sóng (`AG-0` Integrator):** Merge PR theo thứ tự `backend → core-rust → watches → mobile-ios / mobile-android`, chạy E2E Integration + Golden Traces, cập nhật `CURRENT_STATE.md`/`DEBT.md` (`≤ 150 dòng`), tag `wave-N` → 5 worktree `git rebase wave-N` vào sóng mới!
   - *(Lưu ý hạ tầng build song song: dùng **GitHub Actions `macos-15`** hoặc máy Mac cục bộ cho bước compile Xcode/IPA của `AG-3 iOS`; giới hạn `CARGO_BUILD_JOBS=4` & Gradle `--max-workers=4` khi chạy song song nhiều worktree trên PC Windows ≤ 32 GB RAM).*

---

## PHẦN 4: ĐẶC TẢ LÕI DẪN ĐƯỜNG, ĐỊNH VỊ GNSS & BẢN ĐỒ VIỆT NAM

### 4.1. Routing Engine Xe máy VN (`Valhalla-VN` + `Ferrostar v0.61`)
1. **Bộ vá `Valhalla-VN` (áp lúc `valhalla_build_tiles` với Valhalla `3.9.2` khớp `Rallista/valhalla-mobile v0.6.6`):**
   - `lua/graph.lua` dòng 6–7: `motorcycle_forward = "false"` cho `motorway` & `motorway_link`.
   - **Guard sau dòng 1056 (+ đồng bộ nhánh `backward` 1269–1442):** Chặn `motor_vehicle=yes` / `access=yes` ghi đè mở khóa cao tốc (vá triệt để **615 đoạn cao tốc `motor_vehicle=yes`** đã kiểm chứng qua Overpass ngày 17/12/2026), chỉ cho phép khi có tag tường minh `motorcycle=yes`.
   - `valhalla/mjolnir/adminconstants.h`: Thêm `"Vietnam"` khóa `kMotorroad` đối với `motorcycle`/`moped`, **giữ nguyên `kTrunk = -1`** (Quốc lộ 1A/5 xe máy vẫn chạy).
   - `vn_motorcycle_ban_ways.txt` (tiêm bằng `osmium` trước khi build): Danh sách công trình cấm xe máy (Hầm Hải Vân, Vành đai 3 trên cao HN, làn cao tốc Đại lộ Thăng Long, cầu Nhật Tân làn giữa...).
   - `lua/graph.lua` dòng 2209–2238: Cho phép xe máy qua `barrier=bollard|block` (chặn ô tô đầu hẻm) nếu không có `motorcycle=no`, nhưng **giữ chặn tuyệt đối** `barrier=motorcycle_barrier` & `cycle_barrier`.
   - `default_speeds.json` + **Cập nhật OSM hàng tuần / 2 tuần** + **Anti-ZigZag & Anti-Stubborn Reroute:** Hiệu chuẩn tốc độ thực tế xe máy VN (`primary 35–40`, `secondary 30–35`, `tertiary/residential 20–25`, `alley 12–15 km/h`); đặt `maneuver_penalty: 12` (`25` khi bật *"Ưu tiên đường lớn"*), `alternates: 2`, sắp xếp chắc chắn **Thẻ #1 luôn là tuyến nhanh nhất & ít zig-zag nhất** (`QL.4D` Lào Cai); khi lệch tuyến chủ động đi đường tắt (`> 30–35m` liên tục `≥ 2–3s`, `v > 8 km/h`), truyền **`heading` + `heading_tolerance: 60`** + tăng phạt quay đầu để tôn trọng hướng đi tắt của người lái!
2. **3-Tier Anti-442 Fallback & Chuyển mạch ngầm Online → Offline (`< 200 ms`):**
   - **Tầng 1:** `radius: 35m`, `costing: "motorcycle"`.
   - **Tầng 2 (nếu HTTP 400 `442`):** `radius: 150m`, `destination_only_penalty: 0`, `private_access_penalty: 0`.
   - **Tầng 3 (nếu vẫn `442`):** `radius: 400m`, `use_tracks: 0.8` → nếu đích nằm sâu trong khu cấm xe, tự cắt đoạn cuối sang **`WalkLastMile` (`maneuver_id = 15`)** kèm thông báo *"Đậu xe tại đầu ngõ và đi bộ X mét"*.
   - **Chuyển mạch Zero-Downtime khi Server bận/mất mạng (`5xx / 429 / Timeout`):** Tự chuyển Origin dự phòng rồi rơi êm trong `< 200 ms` sang **`valhalla-mobile` trên máy** (nếu đã tải gói tỉnh/vùng) — tuyệt đối không báo nhầm *"Không tìm được tuyến phù hợp"*.
3. **Ferrostar v0.61 Wrapper:** Triển khai `HybridRouteProvider` (qua `CustomRouteProvider`) chuyển mạch 2 chiều mượt Online (`Valhalla-VN`) ↔ Offline (`valhalla-mobile`) và bọc guard bảo vệ cho issue mở `#744` & `#18`.

### 4.2. Tìm kiếm Địa chỉ & POI 3 Tầng (`0 USD`-First, CGNAT-Safe & Đúng Luật TOS)
- **Tầng 1 (Client-side `0 USD`):** Phân giải Share Link `maps.app.goo.gl` / Apple Maps / Zalo **cả điểm đơn lẫn lộ trình nhiều điểm `/maps/dir/...` + nhập file GPX/KML** & hứng trực tiếp Android `ACTION_VIEW` `geo:` Intent (kèm iOS Share Extension + Clipboard banner).
- **Tầng 2 (Self-hosted Online `Meilisearch CE v1.60.2` + Offline `SQLite FTS5 + R-Tree`):**
  - Nguồn dữ liệu hợp pháp: OSM + Overture Places (`CDLA-Permissive-2.0`) + `vietnamadminunits` (ánh xạ song song 63 tỉnh cũ ↔ 34 tỉnh mới sau NQ 202/2025/QH15 hiệu lực 01/07/2025).
  - **Tiền xử lý bắt buộc trước NFD:** Đổi `đ → d` / `Đ → D` trước khi tách dấu Unicode (vì Charabia không tự gấp `đ`), chuẩn hóa hẻm nhiều xuyệt (`123/45/6`) và đồng nghĩa tiếng Việt (`q1` ↔ `quận 1`, `ql20` ↔ `quốc lộ 20`).
  - **Chống khóa tìm kiếm (`429 / -1011`):** Debounce `300–350 ms` + LRU cache 24h + rate-limit thân thiện CGNAT theo token thiết bị + tự rơi xuống `SQLite FTS5` Offline khi Online gặp `429/5xx`.
- **Tầng 3 (Fallback Pro có kiểm soát `≤ 5%` query):** Goong / Vietmap B2B (chỉ kích hoạt sau khi có xác nhận văn bản cho phép hiển thị trên nền MapLibre/OSM) hoặc nút 1 chạm *"Tìm trên Google Maps rồi Chia sẻ lại"*. **Tuyệt đối không trộn kết quả Google Places hay Apple `MKLocalSearch` lên MapLibre/OSM** (tránh vi phạm Google TOS 3.2.3 & Apple Attachment 6).

### 4.3. Định vị GNSS & Tốc độ Độ trễ `< 250–400 ms`
- **Android Dual-Stream:** `FusedLocationProviderClient` (`PRIORITY_HIGH_ACCURACY`, `maxUpdateDelayMillis = 0`, hưởng **3DMA GNSS** đô thị) cho vị trí + `LocationManager.GPS_PROVIDER` cho tốc độ Doppler thô & làm fallback trên máy Huawei không GMS.
- **iOS 17/18+:** `CLLocationUpdate.liveUpdates(.automotiveNavigation)` + `CLServiceSession` + `CLBackgroundActivitySession` (fallback `CLLocationManager` với `pausesLocationUpdatesAutomatically = false` cho iOS 16).
- **Lõi Rust Sensor Fusion (An toàn vật lý khi bỏ túi quần/cốp xe):**
  - Đọc trực tiếp **GNSS Doppler speed** (không dùng $\Delta d / \Delta t$ hay EMA nặng); công tắc hiển thị tốc độ thực (chuẩn CSGT) hoặc bù `+5%` theo ECE R39.
  - **ZUPT bất biến góc xoay** dùng $\text{Var}(\|\mathbf{a}\|)$ và $\|\boldsymbol{\omega}\|$ để khóa tốc độ về `0 km/h` tức thì khi dừng đèn đỏ mà **không tích phân gia tốc theo la bàn trong túi quần**.
  - **Barometer (`CMAltimeter` / `TYPE_PRESSURE`):** Phân biệt cầu vượt vs đường dưới trong bộ lọc camera phạt nguội.
  - **Tắt `1.1×` Animation Lag trên MapLibre Native** (`durationMultiplier = 0` hoặc `≤ 0.35`, đồng bộ puck + camera tránh issue `#3135`).

### 4.4. Bản đồ Nền & Động cơ Cảnh báo Phạt nguội Cục bộ
- **Online Vector Tiles:** **`maplibre/martin`** (Rust, ~30 MB RAM) đọc `.pmtiles` dựng bởi `Planetiler` (Shortbread `z0–z14`, `≤ 400 MB`) → phục vụ `/{z}/{x}/{y}.mvt` qua **Cloudflare CDN Free** (95–99% cache hit tại PoP HAN/SGN; né hoàn toàn 5 bug đang mở của `PMTilesFileSource` `#4852/#4786/#4891/#4629/#3658` và bẫy Cloudflare 512 MB).
- **Offline Maps Đa cấp (`0 USD` Egress, `0` CPU Server trên Cloudflare R2):** Khai thác lưới ô tĩnh `0.25° × 0.25°` của Valhalla kết hợp **MBTiles** + `SQLite FTS5` cho phép tải **34 gói Tỉnh/TP riêng lẻ (`15–45 MB`, VD: Khánh Hoà ~`27 MB`)**, **chọn vùng tự do trên bản đồ (Custom Bounding Box)**, hoặc **3 Miền / Toàn VN**.
- **SpeedCam & Kiểm tra Quy định Giao thông Tuyến Cục bộ (`< 500 KB` FlatBuffers / SQLite R-Tree, `0 ms`, 0 gọi API mạng):** Cập nhật delta hàng tuần + Personal Pin tức thì + quét biển tốc độ, khu dân cư, cấm vượt/cấm rẽ, **cấm dừng–đỗ ngày chẵn – lẻ (`P.131b/c`)** và **cấm theo khung giờ cao điểm** đối chiếu trực tiếp với ngày/giờ trên máy ngay tại màn hình xem trước tuyến (không bao giờ lỗi *"Chưa kiểm tra được quy định giao thông của tuyến"*) + lọc chống báo giả 3 lớp ($D_{\text{warn}} = \max(200\text{m}, v \cdot 12\text{s})$, góc hướng `≤ ±35°` & bám hành lang tuyến `≤ 20m`, kiểm tầng cầu/hầm `road_level_z`).

---

## PHẦN 5: HỢP ĐỒNG GIAO THỨC `UWP-NAV v1` & ĐỘNG CƠ TIN CẬY TRUYỀN THÔNG

### 5.1. Tổng quan 6 Gói tin `UWP-NAV v1` (Little-Endian, Header 4B `[0xA1, msg_type, seq, flags]`, CRC-8)

| `msg_type` | Tên Gói tin | Hướng | Kích thước | Tần suất / Ưu tiên | Vai trò & Điểm khóa Chống lỗi |
| :---: | :--- | :---: | :---: | :---: | :--- |
| **`0x01`** | `DeviceCapabilities` | Watch ↔ Phone | **`24 B`** | Lúc kết nối (**P0**) | Tự khai báo `vendor_id, form_factor, W×H, corner_r, ram_kb, max_msg_bytes, cap_flags (b0..b7), watch_app_ver`. Phone kiểm tra `watch_app_ver >= profile.min_map_app_ver` → bật banner cập nhật 1 chạm nếu lệch bản (diệt lỗi Mi Band 9 v2.8 rơi ngầm về chữ). |
| **`0x02`** | `NavTelemetry` | Phone → Watch | **`≤ 64 B`** | **`1 Hz`** (**P1 Latest-Only**) / Event Burst (**P0**, debounce `≥ 350ms`) | Mang `trip_id (u16)`, tốc độ Doppler, biển tốc độ (`b7=verified`), camera phạt nguội, `maneuver_id`, `next_maneuver_id`, `maneuver_dist_m`, `heading_deg`, `haptic_code`, **`zone_flags` (offset 28: Khu dân cư, Cấm rẽ/vượt, Cấm đỗ chẵn/lẻ, `b6=eco_hud_mode`)**, tên đường UTF-8/ASCII đã rút gọn (`≤ 33 B`). MCU tự nội suy đếm ngược **4–5 Hz**. |
| **`0x03`** | `VectorPolylineFrame` | Phone → Watch | **`200–600 B`** | **`3–5s`** hoặc `> 40m` (**P2**) | Tọa độ tương đối `Int8 [-127..+127]` sau Douglas-Peucker (tuyến chính + hẻm cắt ngang + POI camera). Dùng cho **Amazfit, Huawei GT/Fit/Watch 5–6, Garmin Mid/High** (`CAP_VECTOR_CANVAS = 1`), lọt gọn 1 gói Huawei `sendMessage` `< 1 KB`! |
| **`0x04`** | `MicroBitmapChunk` | Phone → Watch | **`1,2–2,5 KB`** (chunk `≤ 680 B` raw) | Khi `< 500m` tới ngã rẽ (**P2**); **`0 B/s` khi thẳng `> 800m`** | **Partial Map Viewport PNG 4–16 màu** (`176×200` dọc / `148×172` ngang Band; `160–192px` Watch) chỉ ăn ~110–140 KiB RAM + double-buffer `m0.png/m1.png` + `trip_id` fencing (dùng cho **Xiaomi Vela** do không có `<canvas>`). |
| **`0x05`** | `WatchEvent` | Watch → Phone | **`14 B`** | Theo thao tác (**P0**) | Gắn `trip_id`: `1=ReportCam`, `2/3=Zoom`, `4=HeadingUp`, `5=NextStop`, `6=AckBitmap`, `7=Ping`, **`8=StopNav` (chỉ khi giữ 2s)**, **`9=WatchDetached`**, **`10=ResyncTrip`**, `11..15=Media`, `16=ToggleMapHud`, **`17=MuteCallAlert`**, **`18=SwitchWatchStyle`**, **`19=MapRenderError`**. Gói sai `trip_id` bị hủy ngay! |
| **`0x06`** | `CallAlert` | Phone → Watch | **`≤ 56 B`** | Sự kiện cuộc gọi đến (**P0 Tuyệt đối, `< 200 ms`**) | Bộ lọc **`Strict Incoming-Only`** (yêu cầu đủ 2 nút `Nghe + Từ chối`, chặn cuộc gọi Zalo đi `"Đang gọi"`/`usesChronometer`); `b0=RINGING_LOOP` lặp rung `1,5s`/lần với **Banner gọn 35–40% đỉnh** trên RTOS và **Popup/Native `CallStyle`** giữ cử chỉ trên Wear OS `v1.2` (thay thế `CallBridge`). |

*(Chi tiết cấu trúc byte từng gói và bảng ánh xạ vận chuyển 4 hãng được lưu chuẩn tại [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md#L234-L409)).*

### 5.2. Mười Bất biến Độ tin cậy (Non-Negotiable Reliability Invariants)
1. **Hàng đợi Ưu tiên 3 Tầng Latest-Only Single-In-Flight:** P0 (`0x06 CallAlert`, `0x01`, `0x05 ACK`, `haptic != 0`, `arrived`) → P1 (1 slot duy nhất cho `0x02` — luôn ghi đè gói cũ, cấm FIFO gây lag dây chuyền) → P2 (`0x03`/`0x04` nhường P0/P1 ở ranh giới frame). Force-Unlock Timeout theo hãng: Amazfit `300ms`, Garmin `400–600ms`, Xiaomi Vela `800ms`, Huawei Wear Engine `1500ms`.
2. **Pure RAM Trip FSM + `trip_id` Fencing + Arrival Hysteresis:** Trạng thái `IDLE → ROUTING → NAVIGATING → ARRIVED → IDLE` chỉ sống trên RAM (không persist `ARRIVED` qua lần khởi động sau). Chỉ chuyển `ARRIVED` khi xe đã rời điểm xuất phát và vào bán kính `< 25m` liên tục `≥ 3s` ở tốc độ `< 5 km/h`.
3. **Detach ≠ End Trip:** Vuốt thoát Watch App gửi `WatchDetached` (tạm ngưng gửi map, Phone vẫn dẫn đường & phát TTS); mở lại Watch App gửi `ResyncTrip` khôi phục màn hình trong `< 300 ms`.
4. **Watchdog 2 Ngưỡng + Self-Healing Auto-Reconnect:** Watch `> 5s` im lặng ngừng nội suy đếm mét giả + hiện badge cảnh báo; `> 10s` rung khẩn cấp (`haptic_code = 9`). Phone chạy exponential backoff reconnect (`1s → 2s → 4s → 8s`, trần `10s`) bên trong FGS / `CLBackgroundActivitySession`, phát cảnh báo loa/tai nghe nếu mất kết nối `> 20s`.
5. **Xiaomi `.rpk` Pre-Flight, Local Step-2 `HMAC`, `Least-Privilege app_capability` & `Auto-Yield BLE`:**
   - **Lấy & xác minh `authKey` cục bộ (`< 1 ms`, diệt lỗi *"Đồng hồ từ chối auth key trong log"*):** Trên iOS copy đồng bộ `manifest.sqlite + -wal + -shm`; trên log Android trích ưu tiên khóa mới nhất khớp đúng MAC/`did` & phát hiện log bị che `***`; dùng Bước 2 BLE V2 (`watchNonce + hmac`) **kiểm chứng `HKDF + HMAC-SHA256` cục bộ toàn bộ ứng viên khóa trước khi gửi Bước 3** để phân tách chính xác sai khóa vs log bị ẩn vs Mi Fitness giữ phiên `005E/005F`.
   - **Không làm mọc icon `Xiaomi SmartHub` & Không chặn `Mi Fitness`:** Ở Bước 3 gửi **`Least-Privilege app_capability`** (tuyệt đối KHÔNG gửi `0xFFFFFFFF`!); **tự động nhả phiên BLE V2 sau 30 giây kết thúc chuyến đi (`Auto-Yield BLE`)** + nút 1 chạm *"Trả kết nối cho Mi Fitness"* để Mi Fitness đồng bộ sức khỏe 100% bình thường; cung cấp sẵn cài đặt `.rpk` 100% Offline và nút 1 chạm **`Gỡ ứng dụng khỏi đồng hồ`** (`UNINSTALL_APP`).
   - **Pre-Flight chống `RPK_PREPARE_TIMEOUT` & Oppo ColorOS:** Khai báo `<queries>` đủ cả `com.xiaomi.wearable` & `com.mi.health`, kiểm tra Associated Launch (ColorOS/OriginOS/HyperOS) + bộ nhớ trống (`≥ 5 MB`) + xả phiên `GET_INSTALLED_LIST` + retry `PREPARE_INSTALL_APP` (`1s→2s→4s`) + hộp thoại 3 bước tiếng Việt.
6. **Smart AMOLED 4-Mode Sleep, `Auto Eco` & Wrist-Wake (1 chạm ngay Thẻ Thiết bị):** Giữ `setKeepScreenOn(true)` (trên Zepp OS Bip 6 gọi đủ 3 lệnh trong Foreground Page: `setPageBrightTime({ brightTime }) + pauseDropWristScreenOff({ duration: 0 }) + setWakeUpRelaunch({ relaunch: true })` và gọi `resetDropWristScreenOff()` khi thoát); chế độ **`Auto Eco`** ẩn Map đoạn thẳng `> 800m` kèm pill minh bạch **`🍃 Eco • Map bật khi sắp rẽ`** (`zone_flags.b6 = 1`, tự bật Map `< 500m`); chế độ *True-Black OLED Sleep* phủ `#000000` + `brightness = 1..5` (tiết kiệm ~80–90% pin) đánh thức `< 150 ms` bằng gia tốc kế (`200ms`), cờ `wake_screen_now` hoặc chạm màn hình.
7. **Lưới An toàn Chống Đen Màn hình Bản đồ (`Anti-Black-Screen Watch Guard`):** Nếu Watch ở chế độ Bản đồ mà `> 5s` không nhận được frame hợp lệ hoặc decode lỗi, tuyệt đối không để 75% màn hình đen trống (lỗi Amazfit Balance sau update): tự bung **Mũi tên lớn toàn màn hình** + pill chẩn đoán và gửi `0x05 (event_type = 19: MapRenderError)` về Phone.
8. **Ma trận Tùy chỉnh Rung (`Haptic Settings Matrix`):** Công tắc tổng tắt rung + 3 Preset (`Đầy đủ` / `Tài xế Xanh SM-Grab: Chỉ Camera & Rẽ <50m` / `Chỉ Phạt nguội`) + 4 kênh độc lập + Cường độ + **Cooldown `≥ 15s`** chống rung dồn tê cổ tay.
9. **`Non-Blocking Watch Safe-Boot < 50 ms` & Khóa Vector-Only Lite Wearable (Diệt treo cứng Huawei Fit 5 Pro, đen màn Fit 5 & Reboot lúc mở Xiaomi Band 9 Pro):**
   - Trên **Huawei Lite Wearable (JS ES5.1):** `onInit()` chỉ dựng DOM chờ tối giản, không bao giờ chặn `onBackPress`, đẩy `P2pClient.registerReceiver()` vào `setTimeout(..., 200)` trong `try/catch` + `typeof` check, đặt `boot_timeout = 3s` thoát Splash. **Tuyệt đối không mở chế độ ảnh raster nặng (tránh OOM đen màn hình Fit 5) và không dùng `sendFile` lúc dẫn đường (tránh treo `Updating` GT 4)** — chỉ dùng `0x03 VectorPolylineFrame` (`< 20 KB` RAM, 1 Hz).
   - Trên **Xiaomi Vela (`.rpk`):** Tách cứng 3 gói theo bậc RAM (`capsule.rpk` / `band-pro.rpk` / `watch.rpk`), tuyệt đối **không decode ảnh PNG bản đồ hay gọi API kén model trong `onInit()`**; chỉ cấp phát `<image>` sau khi hoàn tất `0x01 Handshake` và nhận chunk `0x04` hợp lệ đầu tiên.
10. **Chính sách Im lặng Tuyệt đối Khi Nhàn rỗi (`Strict Zero-Spam Idle Watch Silence Policy`):** Khi `state == IDLE` (không dẫn đường, không bật Free-Ride, không có `0x06 CallAlert`), **TUYỆT ĐỐI `0` gói `sendMessage` / `ping` / `launchWearApp` chạy nền** (chống đồng hồ Huawei GT/Fit tự sáng đè màn hình mỗi 5–10 phút giữa đêm!); `ping()` chỉ chạy khi user đang mở màn hình `Device Dashboard` ở Foreground; tùy chọn tự bật Free-Ride mặc định **TẮT (Opt-In)** và đòi hỏi đồng thời Doppler `> 15 km/h` `≥ 10s` + ActivityRecognition `IN_VEHICLE`/`ON_BICYCLE` + khung giờ im lặng ban đêm.

---

## PHẦN 6: HỆ THỐNG RESPONSIVE WATCH UI (38+ MODEL → 7 ĐỘ PHÂN GIẢI → 4 KHUÔN)

### 6.1. Ma trận Gom cụm Thiết bị & Khuôn Hình học (Đã xác minh 38 Model + Garmin + Wear OS)

| Khuôn (`Archetype`) | Số model mục tiêu | Độ phân giải thực tế (`W × H`) | Công thức Safe-Area & Scale chuẩn |
| :--- | :---: | :--- | :--- |
| **`ROUND`** | **23 / 38** *(60,5%)* + Garmin Round + Wear OS | `466×466` (15), `480×480` (8) *(chênh 3%)* | $W_{\text{ref}} = 466$; dây cung an toàn $W_{\text{safe}}(y) = 2\sqrt{\max(0, R^2 - (y-R)^2)} - 2\cdot\text{pad}$ |
| **`RECT` / `RECT_NARROW`** | **12 / 38** *(31,6%)* + Garmin Venu Sq | `408×480` (5 Huawei Fit), `390×450` (2), `432×514` (2), **`336×480` (3: Band 8 Pro, Band 9 Pro & Band 10 Pro `M2552B1`)** | $W_{\text{ref}} = 408$; thụt góc $\text{cornerInset} = \lceil 0.293 \cdot R_c \rceil + 6\text{ px}$ |
| **`CAPSULE`** | **3 / 38** *(7,9%)* | `192×490` (Band 9), `212×520` (Band 10, Band 11) | $W_{\text{ref}} = 212$; thụt đầu bán nguyệt $\text{capInset} = \lceil 0.25 \cdot W \rceil$ (`48–53 px`) |
| **`LANDSCAPE_MOUNT`** | Áp dụng toàn bộ `CAPSULE` & `RECT` | `490×192`, `520×212`, `480×336`, `480×408`, `514×432` | Capsule: 3 cột `42% HUD | 32% Partial Map | 26% Speed`; Rect: `72% Wide Map | 28% Bottom HUD` |

### 6.2. Quy tắc Giao diện Thống nhất trên Mọi Đồng hồ
1. **4 Kiểu Hiển thị Đồng bộ + `Tùy chỉnh Chữ & Màu` + Xoay Toàn cục ở Tầng Gốc:**
   - Cả **4 kiểu** **`Bản đồ trực quan`**, **`Mũi tên tối giản`**, **`3D Lane HUD`**, và **`Radar Tách Bạch` (Mặc định Chạy Tự Do — Biển đỏ giữa + Tốc độ Cyan + Pill trái Khu dân cư/Cấm rẽ + Pill phải Camera) / `Sport Cockpit` (tùy chọn)** đều kế thừa biến xoay `rotation ∈ {0°, 90°, 180°, 270°}` tại root container → đeo cổ tay trái/phải, **xoay ngang ngay trên cổ tay cầm tay lái**, gắn ghi-đông xe máy hay đeo lên vô-lăng ô tô đều chuẩn xác mọi màn hình.
   - **Tùy chỉnh Chữ & Màu trong khung `clamp()` Safe-Area:** Mặc định cỡ chữ Giờ **`≥ 24–28 px`** dễ liếc nhanh (chọn `Vừa / Lớn / Cực lớn`), chỉnh cỡ/màu tên đường, **màu nét tuyến đường** (`Xanh dương/Xanh lá/Vàng/Cam/Tím`) và **biểu tượng xe** (`Mũi tên/Xe máy/Ô tô/Xe thể thao`) xem trước trực tiếp trên Live Watch Preview mà không bao giờ phá vỡ biên an toàn.
   - **Tinh chỉnh Capsule Ngang:** Cột trái HUD dùng **nền đặc tương phản cao (`#0A111D` / `#0F172A`) tách sạch khỏi vùng bản đồ** (không phủ gradient mờ đè lên tên đường bên dưới) và khóa chặt `capInset` hai đầu bán nguyệt để biển tốc độ không bị cắt góc.
2. **Chủ đề Ngày/Đêm Tự động & Thanh 3 Nút Đáy (`[🗺️ Map | ↱ Mũi tên | ☰ Bước rẽ]`):**
   - Ban ngày hỗ trợ nền bản đồ sáng tương phản cao cho nắng 12h trưa; ban đêm tự chuyển **OLED True Black `#000000`**.
   - Thanh 3 nút chuyển nhanh ở đáy giúp người dùng mới đổi chế độ trong 1 chạm, tự ẩn khi xe chạy nhanh hoặc bật **Rain Lock**.
3. **Ngữ nghĩa Màu sắc & Biển tốc độ:**
   - Đi thẳng `> 200m`: Đen OLED + Cyan `#00E5FF` • Chuẩn bị rẽ `50–200m`: Vàng Hổ phách `#FFB300` • Rẽ ngay `< 50m`: Xanh lá `#00E676` (+ huy hiệu rẽ kép nếu khúc rẽ kế `< 100m`) • Camera AI / Đèn đỏ / Quá tốc độ: Đỏ `#FF1744` toàn vùng đỉnh.
   - Biển tốc độ đã xác minh (`b7 = 1`): **viền đỏ đậm**; tốc độ tham khảo theo TT 31/2019 (`b7 = 0`): **viền xám nét đứt**.
4. **Pipeline Tài nguyên 1 Nguồn (`design-tokens/build-assets.mjs`):**
   - 1 file `tokens.json` + 1 bộ 16 icon mũi tên SVG + 6 icon cảnh báo SVG tự động sinh PNG 3 size bucket (`144 / 128 / 76 px`), hằng số layout cho Vela/Huawei Lite/Zepp/ArkTS/Monkey C, và bitmap font tiếng Việt 134 ký tự (từ **Be Vietnam Pro / Noto Sans — OFL-1.1**) cho Garmin `≥ 256 KB`.
   - Đã kiểm duyệt thị giác qua **Mockup Tương tác Responsive 1:1** (10 thiết bị đại diện, 8 kịch bản, chế độ Landscape & Safe-Area wireframe).

---

## PHẦN 7: TUÂN THỦ BẢN QUYỀN (CLEAN-ROOM), TOS & KIỂM DUYỆT STORE

### 7.1. Luật Bản quyền Mã nguồn Tuyệt đối (License Firewall)
- **DANH SÁCH CẤM COPY / PORT CODE (CHỈ ĐỌC DỮ KIỆN GIAO THỨC CLEAN-ROOM):**
  - `AstralSightStudios/AstroBox-NG` (**AGPL-3.0 + Section 7**), `Freeyourgadget/Gadgetbridge` (**AGPL-3.0-or-later**), `LiberiFatali/starpath` (**GPL-3.0**).
  - Toàn bộ repo `NONE` (*All Rights Reserved*): `NavigationIQ`, `WatchNav`, `MiBandGMaps`, `Nark`, `huawei-wear-engine-helper`, `LiteWearableMapDemo`.
- **DANH SÁCH NGUỒN AN TOÀN THƯƠNG MẠI (Giữ nguyên copyright/NOTICE):**
  - `Ferrostar` (BSD-3), `Valhalla` & `valhalla-mobile` (MIT), `MapLibre Native` (BSD-2), `Planetiler` (Apache-2.0), `Martin` (MIT/Apache-2.0), `Meilisearch CE` (MIT), `Overture Places` (CDLA-Permissive-2.0), `vietnamadminunits` (MIT), `cobanov/freeband` (MIT), `LordierClaw/blueband-map` (Apache-2.0), `@silver-zepp/easy-ble` (MIT), `huaweicodelabs/WearEngine` (Apache-2.0), SDK chính hãng Huawei / Garmin / Zepp.
- **CI License Gate:** `cargo-deny` (Rust), SwiftPM/Gradle license checker chặn mọi phụ thuộc copyleft mạnh (GPL/AGPL/LGPL tĩnh).

### 7.2. Checklist Kiểm duyệt Apple App Store, CH Play & Store Hãng Đồng hồ
1. **Apple App Store (Trọng tâm rủi ro cao nhất — Xiaomi Vela iOS & Thanh toán):**
   - *Guideline 2.5.2:* Nhúng cứng **duy nhất 3 file `.rpk` companion nội bộ** (`capsule.rpk`, `band-pro.rpk`, `watch.rpk`) đã ký trong app bundle; **tuyệt đối không tải `.rpk` từ server** và không làm kho app bên thứ ba; mô tả là *"Sync Watch Display Module"*.
   - *Guideline 3.1.1 & 3.1.3(b) (Thanh toán):* **Tuyệt đối không đặt ô *"Nhập mã quà tặng/kích hoạt"* hay hướng dẫn chuyển khoản ngân hàng trong app iOS**; cung cấp đầy đủ gói Apple IAP + nút *Khôi phục giao dịch mua*; chỉ hỗ trợ đăng nhập tài khoản đồng bộ đa nền tảng đúng chuẩn `3.1.3(b)` mà không dẫn link mua ngoài.
   - *Guideline 5.2.1 & 4.8:* Không có màn hình đăng nhập Xiaomi Account; lấy `authKey` hoàn toàn cục bộ qua `UIDocumentPicker` thư mục `Mi Fitness` (copy đủ `-wal`/`-shm`); ghi rõ tuyên bố không liên kết thương hiệu; cấp **Demo Mode không cần phần cứng** cho Reviewer.
   - *Guideline 2.5.4:* Khai báo `location`, `bluetooth-central`, `bluetooth-peripheral` + `PrivacyInfo.xcprivacy` + video quay thực tế ngoài trời cho App Review.
2. **Huawei AppGallery & Wear Engine:** Đăng ký tài khoản **Huawei Enterprise Developer** ngay từ Gate 0 để xin trọn quyền Wear Engine iOS + Android P2P và duyệt 2 nhánh `.hap` độc lập (Lite Wearable JS ES5.1 & HarmonyOS NEXT ArkTS).
3. **Google Play, Direct APK, Zepp Store & Connect IQ Store:**
   - **Bản Google Play (VN):** Bắt buộc dùng **Google Play Billing** (hỗ trợ MoMo/ZaloPay/ATM/nhà mạng tại VN), **không đặt ô nhập mã kích hoạt mua bằng chuyển khoản** (VN chưa thuộc *User Choice Billing*); tách riêng **Direct APK (Website) & Huawei AppGallery** cho máy Android nội địa CN / Huawei không GMS (hợp pháp dùng VietQR/AppGallery IAP).
   - Không dùng thương hiệu *"Google Maps"* trong tên/icon app trên kho đồng hồ; công khai rõ quyền `NotificationListenerService` (chỉ đọc cuộc gọi OTT & Mirror Mode khi người dùng chủ động bật); tuân thủ tuyệt đối Google Maps TOS 3.2.3 & Apple MapKit Attachment 6.

---

## PHẦN 8: KẾ HOẠCH POC BẮT BUỘC (GATE 0), LỘ TRÌNH PHÁT HÀNH & FINOPS

### 8.1. Gate 0 — 5 Bài PoC Xác minh Thực tế (Bắt buộc Đạt Trước khi Code Quy mô lớn)

| Mã PoC | Mục tiêu Kiểm chứng | Tiêu chí Đạt (Pass Criteria) |
| :--- | :--- | :--- |
| **PoC-D1 (Data & Routing VN)** | Tải cục bộ `vietnam-latest.osm.pbf` (320 MB) → chạy `osmium` thống kê đủ tag VN + áp bản vá `Valhalla-VN` (3.9.2) + chạy `Planetiler` + cắt thử gói **34 Tỉnh/TP (`15–45 MB`)** + benchmark `Meilisearch CE` (OSM + Overture + `vietnamadminunits` + `đ→d`). | • 50/50 tuyến xe máy VN khó (gồm `Cầu Tự Phú → Ngô Quyền`, `189/11 Hoàng Cầm`, `Phan Văn Chương`, `Phở Phượng gà 011 Soi Tiền / QL.4D Lào Cai`, tuyến `Hải Dương 20°56'49.3"N 106°15'14.4"E`, hẻm 3–4 xuyệt): **0 lỗi `442`, 0 tuyến lọt cao tốc, Thẻ #1 không zig-zag chậm hơn tuyến thay thế**.<br>• Đo chính xác dung lượng từng gói tỉnh (mục tiêu `15–45 MB`/tỉnh) & Recall@5 trên 500 truy vấn địa chỉ VN (gồm `94 Nguyễn Văn Kỉnh`, `189/11 Hoàng Cầm` & địa chỉ sau sáp nhập 01/07/2025). |
| **PoC-H1 (Xiaomi Vela iOS & 4h Soak)** | Test Clean-Room BLE V2 trên iPhone + `UIDocumentPicker` copy đủ `manifest.sqlite + -wal/-shm` + Local Step-2 `HMAC` verify + **đo `Least-Privilege app_capability` & mã subtype `UNINSTALL_APP`** trên **Band 9, Band 9 Pro, Band 10 Pro (`M2552B1`), Band 11, Watch S5** (kiểm tra `.rpk` MASS vs `.canopus` CPC2) & ColorOS `com.mi.health`. | • Sideload & gỡ sạch 3 gói `.rpk` (`capsule/band-pro/watch`) 100% Offline thành công; **0 lần reboot lúc mở Band 9 Pro**; **0 icon `Xiaomi SmartHub` lạ**; Mi Fitness đồng bộ lại bình thường sau `30s` `Auto-Yield BLE`.<br>• **Endurance Soak Test 4 giờ (14.400 nhịp 1 Hz) trên Band 9/10 Pro: 0 reboot/OOM**, pin True-Black OLED Sleep `< 4%/45 phút`. |
| **PoC-H2 (Huawei Wear Engine iOS & Lite Safe-Boot)** | Test Wear Engine iOS + Android trên **Anchor `WATCH FIT 5` (và tùy chọn `GT 5`)**: đo tỷ lệ sống nền Huawei Health trên iPhone khóa màn hình 45 phút (RAM 4–6 GB), xác minh **`DevEco 3.1 + apiVersion.compatible: 6`** & đóng gói 2 thin entry HAP (`"408*480"` + `"466*466"`) trong 1 `.app`, kiểm chứng **`Non-Blocking Safe-Boot < 50 ms`** & đo RAM JerryScript ES5.1 vẽ 45 đoạn Vector `<canvas>` ở 1 Hz. | • **0 treo cứng / 0 Error 40–47 lúc cài & mở trên Fit 5 / Fit 5 Pro**; gói `0x02`/`0x03` Base64 `< 1 KB` chạy ổn định `1–2 msg/s` 60 phút **0 OOM** trên Lite Wearable.<br>• Xác nhận tiến độ hồ sơ **Huawei Enterprise Developer** tại Việt Nam. |
| **PoC-H3 (Amazfit Zepp OS 5.0 iOS)** *(chuẩn bị v1.1)* | Trên **Anchor `Bip 6`**, đo vòng đời **`@zos/ble` `mstConnect` trong Foreground Page** (vì `AppService` loại trừ `mst*`) + **`pauseDropWristScreenOff({ duration: 0 })`** + lớp phủ True-Black OLED `#000000` nối `CBPeripheralManager` trên iPhone khóa 45 phút; đo `@zos/app` `getPerformance('memory') ≤ 1,5–2 MB` (an toàn cho lô `32 MB` lẫn `64 MB` PSRAM) & kiểm tra `deviceSource` của `Balance 2 XT` / `T-Rex Dual Solar`. | • Giữ link GATT `< 150 ms` ổn định 45 phút khóa màn hình iPhone, **0 tự tắt màn ở mốc pin 60%**, peak JS heap `≤ 2 MB`; xác minh thời gian phục hồi khi mở khóa sau khi vượt tầm 15m. |
| **PoC-H4 (Garmin CIQ iOS & AMOLED)** *(chuẩn bị v1.1)* | Trên **Anchor `Forerunner 165`**, test `ConnectIQ.xcframework` tự re-register `IQDevice` sau khi launch nền + `dc.drawLine()` mảng phẳng (`onUpdate() < 80k` ops) + `Attention.backlight` `try/catch` + bitmap font VN 134 ký tự (OFL-1.1) + dump `compiler.json`/`simulator.json` từ SDK cục bộ cho 12 họ Garmin (xác nhận `fr255` Non-Music `512` vs `768 KB`). | • Khôi phục kết nối nền thành công; 0 crash `BacklightOnTooLongException` & `BLE_QUEUE_FULL` trong 60 phút chạy thực tế; peak RAM `< 380–420 KB`. |

### 8.2. Lộ trình Phát hành Đa Giai đoạn (Phased Delivery Roadmap)
- **Giai đoạn 0 — Wave 0 (`AG-0` Tuần tự): Gate 0 PoC, Governance & Đóng băng `contracts-v1.0.0`:** Hoàn tất PoC-D1 (`Valhalla-VN` + 34 tỉnh), dựng GitHub Monorepo + khung Governance (`AGENTS.md`, `docs/00_INDEX.md`, `modules.json`, `scripts/gate_local --strict`, 4 Isolation Gates, GitHub Actions CI), đóng băng `contracts/` (`v1.0.0`) + 3 bộ `sim-mock/`, và sinh sẵn 5 thư mục `git worktree` để mở khóa chạy song song!
- **Giai đoạn 1 — Release `v1.0` (Full Features + 21 Model Volume lớn nhất VN):**
  - Toàn bộ 6 Trụ cột Full Tính năng trên **iOS & Android** (Online + Offline 34 tỉnh/vùng tự chọn, GSpeed `Sport Cockpit`, `3D Lane HUD`, Hybrid Google Maps Mirror + Radar, Decree 168 Alerts + Personal Pin, 3-Tier Search, Zalo `0x06 CallAlert`, Non-IAP Trial & Legal Billing + Direct APK/AppGallery cho máy CN, OEM Diagnostics Wizard).
  - Hỗ trợ chính thức **Xiaomi Vela (9 model: Band 9/9 Pro/10/10 Pro/11, Watch S4/S5, RW 6; Band 8 Pro Android-only)** + **Huawei Lite Wearable (12 model: GT 4–7 Pro, Fit 3–5 Pro)**.
- **Giai đoạn 2 — Release `v1.1` (Mở rộng 14 Model Amazfit + Garmin Connect IQ):**
  - Thêm adapter `amazfit-direct-ble/` + `watches/amazfit-zeppos/` (14 model Zepp OS 4.2–5.0) và `garmin-ciq/` + `watches/garmin-monkeyc/` (Low/Mid/High RAM) — không đụng vào adapter/profile của Xiaomi & Huawei.
- **Giai đoạn 3 — Release `v1.2` (HarmonyOS NEXT + Wear OS + Probe Traffic + Scale 100k+ MAU):**
  - Thêm `watches/huawei-next-arkts/` (`WATCH 5 / 6 / 6 Pro` Full HarmonyOS) và `watches/wearos-kotlin/` (Samsung Galaxy Watch 4/5/6/7/Ultra dùng Popup Banner / Native `CallStyle` giữ cử chỉ búng tay).
  - Kích hoạt **Self-Generating Probe Traffic (`0 USD` API ngoài)** khi đạt ≥ 15k–30k MAU, tự chủ hoàn toàn pipeline build bản đồ hàng tuần + fork CMake nội bộ cho `valhalla-mobile` + mở rộng dữ liệu crowdsourced SpeedCam/ngập nước.

### 8.3. Tóm tắt Dự toán FinOps (Giá thực tế 2026 — USD / tháng)

| Quy mô | Đỉnh Routing QPS (Burst 3× giờ cao điểm VN) | COGS / tháng *(Server-side HA, 0% fallback)* | COGS / tháng *(Hybrid Offline-First ≥ 60%)* | Đối chứng Google Maps (`TWO_WHEELER` Enterprise) | Biên lợi nhuận gộp *(Gói 89k VND ≈ 2,50 USD Net LTV, 3 năm)* |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **10.000 MAU** | `2,0 QPS` | **75 USD** | **75 USD** | 6.200 – 8.500 USD | **> 91%** |
| **30.000 MAU** | `6,0 QPS` | **162 USD** | **162 USD** | 15.500 – 22.000 USD | **> 92%** |
| **50.000 MAU** | `10,0 QPS` | **225 USD** | **157 USD** | 25.600 – 36.500 USD | **93,6% – 95,6%** |
| **100.000 MAU** | `20,0 QPS` | **368 USD** | **238 USD** | 47.000 – 68.000 USD | **94,7% – 96,5%** |

*(Chi tiết từng hạng mục Viettel IDC / Bizfly / Vietnix / OVH / Vultr / Cloudflare R2 và kịch bản cộng thêm ≤ 5% Tier-3 Pro fallback xem tại [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md#L405-L434)).*

---

## PHẦN 9: CỔNG DUYỆT THIẾT KẾ (DESIGN SIGN-OFF CHECKLIST)

Trước khi chuyển sang bước **Lập Kế hoạch Triển khai Chi tiết (`writing-plans` + khởi tạo cấu trúc `project-dev-workflow` Multi-Phase)**, cần xác nhận 4 điểm chốt cuối cùng:
1. **Phạm vi, Lộ trình thiết bị & Chiến lược 4 Anchor Model:** `v1.0` chốt **21 model** (**Xiaomi Vela 9 model — Anchor `Band 9 + Band 9 Pro`** + **Huawei Lite Wearable 12 model — Anchor `Watch Fit 5`**) trên cả **iOS & Android** → `v1.1` **Amazfit 14 model — Anchor `Bip 6`** + **Garmin — Anchor `Forerunner 165`** → `v1.2` **Huawei Watch 5/6 + Wear OS** *(chi tiết Ma trận Porting & Ngân sách Bench ~11,9 triệu VNĐ tại [research-anchor-models-porting-strategy.md](research-anchor-models-porting-strategy.md))*.
2. **Kiến trúc công nghệ & Vận hành Team AI Song song:** **Shared Rust Core (`UniFFI` SDK Producer) + Thin Native SwiftUI & Jetpack Compose**, áp dụng **Modular Monorepo + 6 `git worktree`**, `contracts/` đóng băng + `sim-mock/`, `watches/` Single-Codebase (`shared/`+`targets/`), **4 Isolation Gates (`gate_local --strict` SHA-256)**, phân tầng `R1/R2/R3` và **10 Bất biến Độ tin cậy**.
3. **Thứ tự thực thi an toàn:** Chạy **Wave 0 (`AG-0` tuần tự)** dựng khung Governance + **PoC-D1 (`vietnam-latest.osm.pbf` + `Valhalla-VN` + cắt gói tỉnh)** + đóng băng `contracts-v1.0.0` + dựng `sim-mock/` trước khi mở bung 5–6 Antigravity chạy song song Wave 1 (song song kiểm chứng phần cứng **PoC-H1/H2**).
4. **Cơ chế Kinh doanh & Tin cậy 100% Đúng Luật:** Dùng thử 7 ngày **Non-IAP** & **không khóa Google Play Integrity**; bản App Store / CH Play dùng IAP chuẩn + đồng bộ tài khoản `3.1.3(b)` (**cấm nút nhập mã chuyển khoản**); tách riêng bản **Huawei AppGallery / Direct APK (VietQR hợp pháp)** cho máy Android nội địa CN + **CI Localization & Error Taxonomy Gate**.
