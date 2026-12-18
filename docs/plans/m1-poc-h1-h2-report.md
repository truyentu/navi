# Báo cáo Bench Phần cứng `M1` — `PoC-H1` (Xiaomi) & `PoC-H2` (Huawei)

**Trạng thái:** `[TEMPLATE — CHỜ BENCH THỰC MÁY WAVE 2]` • **Cập nhật:** 18/12/2026 • **Chủ trì:** `AG-0` + `AG-2` + `AG-3` + `AG-5` • **Risk Tier:** `R3`  
**Cổng nghiệm thu liên kết:** [ACCEPTANCE.md](../roadmap/M1_v1_anchors/ACCEPTANCE.md) (`G1-7`, `G1-8`) • **Đóng nợ:** `D-001`, `D-002` ([DEBT.md](../../DEBT.md))

> **Nguyên tắc FAIL-CLOSED:** Mọi ô `[PENDING]` bắt buộc điền số đo thực tế trên thiết bị thật kèm đường dẫn log trong `debug_output/` (local) trước khi chuyển trạng thái sang `[PASSED]` và xin chủ dự án duyệt gắn tag `m1-v1-anchors`.

---

## 1. Môi trường Bench & Niêm phong Build Tham chiếu
| Thành phần | Giá trị / SHA-256 thực tế | Ghi chú |
| :--- | :--- | :--- |
| **Commit `main` / Tag** | `[PENDING: wave-1 / commit SHA]` | Sau hoàn tất `M1-G1.2` + `M1-G1.3` |
| **`core-rust/CORE_SDK_SHA256.txt`** | `[PENDING: XCFramework + AAR SHA-256]` | Không còn `SwiftStub` / `KotlinStub` |
| **`watches/WATCH_ARTIFACTS_SHA256.txt`** | `capsule.rpk`: `586bbf6f...` • `band-pro.rpk`: `a1fcd2fc...` • `Fit 5 HAP`: `[PENDING]` | Kiểm khớp trước khi sideload |
| **Điện thoại thử nghiệm iOS** | `[PENDING: Model iPhone RAM 4–6 GB, iOS ver]` | Bắt buộc kiểm nền RAM 4–6 GB |
| **Điện thoại thử nghiệm Android** | `[PENDING: Model GMS & Non-Root / CN ROM, Android ver]` | Bắt buộc kiểm Non-Root `authKey` UX |
| **Đồng hồ Anchor `v1.0`** | `Xiaomi Smart Band 9` (FW: `[PENDING]`) • `Band 9 Pro` (FW: `[PENDING]`) • `Huawei Watch Fit 5` (HOS: `[PENDING]`) | 3 mẫu Anchor Đợt 1 (`ADR-004`) |

---

## 2. Kết quả `PoC-H1` — Xiaomi `Band 9` + `Band 9 Pro` (`G1-7`, Đóng `D-001`)

### 2.1 Bảng Tiêu chí Cứng (`Hard Exit Gates`)
| # | Hạng mục kiểm chứng | Ngưỡng PASS bắt buộc | Kết quả `Band 9` | Kết quả `Band 9 Pro` | Trạng thái |
| :-: | :--- | :--- | :---: | :---: | :---: |
| 1 | Sideload `.rpk` **100% Offline** (Airplane Mode) | Thành công trong `3–15s`, `0` network | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 2 | Gỡ sạch `.rpk` offline (`UNINSTALL_APP`) | Xác nhận gỡ sạch, `0` treo ứng dụng | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 3 | `Vela Safe-Boot` lúc khởi chạy | `< 50 ms`, `0` reboot trên `Band 9 Pro` | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 4 | Least-Privilege `app_capability` | **`0` icon `Xiaomi SmartHub` mọc ra** | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 5 | **Endurance Soak 4 giờ (`14.400` nhịp 1 Hz)** | **`0` OOM, `0` reboot**, `0` đen màn hình | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 6 | Pin **True-Black OLED Sleep** (45 phút) | `< 4% / 45 phút` | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 7 | **`Auto-Yield BLE 30s`** sau kết thúc chuyến | Trả BLE sau `30s`, Mi Fitness sync lại bình thường | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 8 | `0x06 CallAlert` Zalo (đến vs gọi đi) | Banner `35–40%`, `< 200 ms`, `0%` báo nhầm gọi đi | `[PENDING]` | `[PENDING]` | `[PENDING]` |

### 2.2 Khóa Tham số Giao thức Thực máy (`D-001` Closure Data)
- **Bitmask `app_capability` tối thiểu (chốt vào `ble-v2-cleanroom`):** `[PENDING — mặc định kiểm 0x0F]`
- **Chế độ mã hóa dây firmware (`AES-128-CCM` vs `AES-128-CTR` legacy framing):** `[PENDING — xác nhận có khớp Encrypt-then-MAC 8B hay không]`
- **Mã subtype `UNINSTALL_APP` MASS thực tế:** `[PENDING]`
- **Định dạng payload `@system.interconnect` thực máy (`hex` vs `base64` vs raw bytes, `D-010`):** `[PENDING]`
- **Luồng UX lấy `authKey` Android Non-Root & Global QuickApp Service:** `[PENDING — ghi rõ số bước người dùng & tỷ lệ thành công]`
- **Kiểm tra mẫu mở rộng (nếu mượn được `Band 11` / `Watch S5`):** `[PENDING — .rpk MASS hay .canopus CPC2]`

---

## 3. Kết quả `PoC-H2` — Huawei `Watch Fit 5` (`G1-8`, Đóng `D-002`)

### 3.1 Bảng Tiêu chí Cứng (`Hard Exit Gates`)
| # | Hạng mục kiểm chứng | Ngưỡng PASS bắt buộc | Kết quả iOS (RAM 4–6 GB) | Kết quả Android | Trạng thái |
| :-: | :--- | :--- | :---: | :---: | :---: |
| 1 | Cài & mở bản DevEco 3.1 (`compatible: 6`, `408*480`) | **`0` Error 30/40/47**, không treo cứng | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 2 | `Non-Blocking Safe-Boot` (`setTimeout(..., 200)` `P2pClient`) | `< 50 ms` hiển thị frame đầu | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 3 | **Soak 60 phút liên tục** (`0x02`/`0x03` Base64 `< 1 KB` @ `1–2 msg/s`) | **`0` OOM**, `0` đen màn, `0` lỗi `isTransferring` | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 4 | Vector `<canvas>` 1 Hz (`45` điểm) | RAM `< 20 KB`, mọi JS `< 48 KB` (`acorn --ecma5` PASS) | `[PENDING]` | `[PENDING]` | `[PENDING]` |
| 5 | Cảnh báo giữ nền iPhone RAM 4–6 GB (`WESErrorCode = 9`) | Hiển thị tiếng Việt chuẩn, phục hồi kết nối sạch | `[PENDING]` | `N/A` | `[PENDING]` |

### 3.2 Xác minh Hành chính & Đóng gói (`D-002` Closure Data)
- **Trạng thái duyệt tài khoản Huawei Enterprise Developer tại VN:** `[PENDING — Ngày nộp / Ngày duyệt / Mã hồ sơ (không lộ secret)]`
- **Khả năng tương thích `apiVersion.compatible: 6` trên HOS 4 & HOS 6 (có cần hạ `5` không):** `[PENDING]`
- **Kiểm chứng 1 `.app` chứa 2 entry HAP (`"408*480"` + `"466*466"`) trên AppGallery Connect:** `[PENDING]`

---

## 4. Kết quả Tổng hợp `G1-6` (5 Golden Traces E2E trên 3 Anchor Profile)
- Lệnh xác minh cuối: `python tests/golden-traces/replay_runner.py --all --profiles profiles/` && `python -m pytest tests/ -v`
- Kết quả: `[PENDING — 15/15 Golden Traces trên 3 Anchor + 0 skipped]`

---

## 5. Ký duyệt Đóng Mốc `M1` (`m1-v1-anchors`)
- [ ] `AG-0` xác nhận `G1-1..G1-8` PASS 100%, đã đóng `D-001` & `D-002` sang `docs/history/DEBT_CLOSED.md`.
- [ ] Chủ dự án phê duyệt kết quả thực máy `PoC-H1` & `PoC-H2` và cho phép gắn tag **`m1-v1-anchors`**.
