# docs/structure/boundary-walkthroughs.md — Truy vết 5 Luồng Sống Còn Qua Ranh giới Mô-đun

**Trạng thái:** `[TARGET]` • **Cập nhật:** 18/12/2026 • **Mục đích:** Bảo đảm không một logic nghiệp vụ, crypto hay lọc phần cứng nào bị nhét nhầm tầng khi 6 Antigravity làm việc song song.

---

## Luồng 1: Định tuyến Xe máy VN & Tự động Fallback Online → Offline (`< 200 ms`)
1. **UI (`M10` SwiftUI / `M11` Compose):** Nhận tọa độ/Share Link `/maps/dir/...` → gọi `M08 UniFfiSdk::planRoute(req)`. *(UI không tự gọi HTTP Valhalla hay tự parse lỗi!)*
2. **Backend (`M09`):** `Valhalla-VN` (3.9.2 đã vá Lua/admin/blacklist) tính `alternates: 2` với `maneuver_penalty: 12` và trả GeoJSON theo `contracts/api/openapi-v1.yaml`.
3. **Core (`M02` NavEngine):**
   - Chấm điểm **Anti-ZigZag Route Ranker** (chặn tuyến ngoằn ngoèo chậm hơn làm Thẻ #1 như `QL.4D` Lào Cai).
   - Nếu `442` → chạy **3-Tier Anti-442** (`35m → 150m → 400m` + `WalkLastMile` đoạn hẻm cuối).
   - Nếu `5xx / 429 / Timeout / -1011` → phân loại lỗi **Network/Server** (TUYỆT ĐỐI không gộp với `442`!) và tự chuyển sang `Rallista/valhalla-mobile` Offline trong **`< 200 ms`**.
4. **Core (`M04` SpeedCamEngine):** Kiểm tra cục bộ `0 ms` các điểm Camera + Cấm dừng đỗ ngày chẵn/lẻ `P.131b/c` + khung giờ cấm dọc tuyến để gắn vào Route Preview.
5. **UI (`M10` / `M11`):** Chỉ render danh sách tuyến & ánh xạ mã lỗi sang chuỗi tiếng Việt từ `contracts/errors/error_catalog.json`.

## Luồng 2: Định vị GNSS Dual-Stream → ZUPT → Đồng hồ 4–5 Hz (`< 250–400 ms`)
1. **Platform Sensor (`M10` `CLServiceSession` + `liveUpdates` / `M11` `FLP 3DMA`):** Đẩy raw GNSS + Doppler speed + Accelerometer + Barometer vào `M08::pushSensorSample()`.
2. **Core (`M03` GnssFusion):** Chạy **ZUPT bất biến góc xoay** (triệt tiêu nhảy tốc độ khi dừng đèn đỏ trong túi quần) + lọc Barometer phân tầng cầu vượt/hầm → tách **Dual-Stream** (10 Hz nội suy mượt cho UI Phone; 1 Hz không trễ cho Watch).
3. **Core (`M02` + `M04` + `M05`):** Cập nhật khoảng cách tới ngã rẽ + quét R-Tree `< 500 KB` (`0 ms`) → `M05 UwpProtocol` đóng gói **`0x02 NavTelemetry` (`≤ 64 B`, CRC-8)** đưa vào **3-Tier Latest-Only TX Queue** (đè frame cũ, không bao giờ chất đống).
4. **Adapter (`M10`/`M11`):** Chỉ gửi raw bytes xuống BLE/WearEngine (cấm giải mã hay sửa byte!).
5. **Watch (`M12`/`M13`/`M14`):** Kiểm CRC-8 + `trip_id` → hiển thị ngay + chạy bộ đếm ngược cục bộ `4–5 Hz` trên MCU.

## Luồng 3: Xiaomi BLE V2 Clean-Room iOS + SQLite WAL + Local Step-2 HMAC
1. **UI (`M10`):** Mở `UIDocumentPicker` chọn thư mục `Mi Fitness` → copy nguyên cụm **`manifest.sqlite + -wal + -shm`** vào sandbox tạm → truyền danh sách ứng viên `authKey` xuống `M08`.
2. **Core (`M07` BleV2CleanRoom):** Thực thi 100% logic trạng thái BLE V2: dựng gói Step 1, chạy **Local Step-2 `HKDF + HMAC-SHA256` (`< 1 ms`)** lọc đúng `authKey` khớp challenge trước khi gửi Step 3, gắn **`Least-Privilege app_capability`** (cấm `0xFFFFFFFF` gây mọc icon `Xiaomi SmartHub`), mã hóa AES-CCM/CTR và quản lý bộ đếm **`Auto-Yield BLE` (30s)**.
3. **Adapter (`adapters/xiaomi-ios-blev2/`):** Chỉ làm cầu `CoreBluetooth` ghi/nhận chunk `244 B` trên `0xFE95` (`005E/005F`) và gọi `cancelPeripheralConnection()` khi `M07` ra lệnh Yield.
4. **Watch (`M12` `xiaomi-vela`):** Khởi chạy theo `Vela Safe-Boot < 50 ms` (0 decode PNG trong `onInit`), nhận gói `0x01..0x06`, ghi ảnh theo cơ chế double-buffer `m0.png/m1.png`.

## Luồng 4: Cảnh báo Cuộc gọi Zalo Đến `0x06 CallAlert` (`< 200 ms`, 0% Báo nhầm Gọi đi)
1. **Android Listener (`M11` `NotificationListenerService`):** Chạy **`Strict Incoming-Only Classifier`** — CHỈ kích hoạt khi gói Zalo/OTT có **đủ CẢ 2 nút hành động `Nghe + Từ chối`**, không phải `"Đang gọi"` và `usesChronometer == false` → đẩy sự kiện sang `M08::pushIncomingCall()`.
2. **Core (`M05`):** Đóng gói **`0x06 CallAlert` (`≤ 56 B`)** xếp vào hàng đợi **P0 (cắt ngang mọi gói bản đồ/telemetry)** và tôn trọng `Haptic Settings Matrix` + nút Mute từ `0x05 WatchEvent (17)`.
3. **Watch (`M12`/`M13`/`M14`):** Hiện top banner gọn `35–40%` (không che mũi tên rẽ) + rung nhịp `RINGING_LOOP` `1,5s` (Wear OS `v1.2` dùng Popup/Native `CallStyle`).

## Luồng 5: Tải Gói Offline 34 Tỉnh/Vùng Tự Chọn từ Cloudflare R2 (`0 USD` Egress)
1. **Backend (`M09`):** Pipeline hàng tuần cắt sẵn `vietnam-latest.osm.pbf` thành **34 gói tỉnh (`15–45 MB`)** + lưới ô tĩnh `0.25°` Valhalla + `SQLite FTS5` + `< 500 KB` SpeedCam kèm chữ ký SHA-256 đẩy lên **Cloudflare R2** (`0` CPU động).
2. **Mobile (`M10`/`M11`):** Tải tuần tự có resume & kiểm tra SHA-256 trực tiếp từ R2/CDN → ghi vào thư mục dữ liệu ứng dụng → gọi `M08::mountOfflinePack(path)`.
3. **Core (`M02` + `M04`):** Gắn ngay vào `valhalla-mobile` & R-Tree mà không cần khởi động lại ứng dụng; đảm bảo **0% phụ thuộc mạng** khi chạy đường dài/qua hầm/mất sóng 4G.
