# ADR-006: Giữ Đóng băng `contracts-v1.0.0` Suốt Wave 1 & Gom `CR-B1-01`/`CR-B1-02` Sang Đợt `contracts-v1.0.1`

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không — bổ sung vận hành cho ADR-005)* • **Risk Tier:** `R2`

## Bối cảnh
Trong Wave 1 của `M1`, `AG-1` (`lane/backend` @ `d32a2e0`) hoàn tất `M1-B1` (`R3`) và gửi 2 đề xuất hợp đồng không gây vỡ runtime:
1. **`CR-B1-01` (`error_catalog.json` + `openapi-v1.yaml`):** Bổ sung mã chuẩn `INVALID_REQUEST` (`retryable: false, fallback_offline: false`) & `BadRequest400` cho lỗi validation schema/JSON body.
2. **`CR-B1-02` (`openapi-v1.yaml`):** Khai báo tường minh `'401': Unauthorized401` trên `POST /v1/route` (và các endpoint bảo vệ bởi `deviceToken`) + tài liệu hóa thứ tự `[Arrive(14), WalkLastMile(15)]` cho đồng bộ với `AG-2`.

Đổi `contracts/` giữa Wave 1 sẽ phá niêm phong kép `.audit/protected_checksums.sha256` (`contracts/CONTRACTS_SHA256.txt`), làm hỏng bài kiểm tra khớp byte `31/31` `error_catalog.json` trên `lane/mobile-ios` & `lane/mobile-android`, và ép cả 5 lane rebase giữa chừng dù runtime hiện tại đã an toàn.

## Quyết định
1. **Giữ Đóng băng Tuyệt đối `contracts-v1.0.0` Suốt Wave 1 (`0` sửa đổi `contracts/**`):**
   - Toàn bộ 5 worker (`AG-1..AG-5`) tiếp tục phát triển và kiểm thử Wave 1 trên nền bất biến `contracts-v1.0.0` (`23` file, `31` mã lỗi trong `error_catalog.json`).
2. **Xử lý `CR-B1-01` (`DEFERRED → Batch contracts-v1.0.1`, theo dõi tại `DEBT.md` `D-009`):**
   - Trong Wave 1 (`M1-B1..B3`), `AG-1` giữ quy ước tương thích với `sim-mock/navi-mock-api/server.py`: trả HTTP `400` kèm `{"error_code": "NET_TLS_OR_HTTP_ERROR", "retryable": false, "fallback_offline": false}` cho lỗi schema/body validation. Cả iOS (`NaviApiError.shouldFallbackOffline`) và Android (`ApiException`) ưu tiên cờ `fallback_offline` trong response JSON nên không kích hoạt fallback nhầm.
   - Mã `INVALID_REQUEST` (`32` mã lỗi) + `BadRequest400` sẽ được nâng cấp nguyên tử trong 1 đợt **`contracts-v1.0.1`** duy nhất sau khi chốt merge DAG `wave-1` (hoặc trước `M2`), cùng mọi CR phát sinh cuối Wave 1.
3. **Xử lý `CR-B1-02` (`ACCEPTED — Quy ước áp dụng ngay, ghi schema vào contracts-v1.0.1`):**
   - Mọi endpoint thuộc global `security: [{ deviceToken: [] }]` (đủ `9/9` endpoint, gồm `POST /v1/route`) trả `401 AUTH_SESSION_EXPIRED` khi thiếu/rỗng/vượt trần `X-Device-Token` (khớp `sim-mock/navi-mock-api/server.py:124-125`).
   - Chuẩn hóa thứ tự bước cuối khi kích hoạt `WalkLastMile` là **`[..., Arrive(14), WalkLastMile(15)]`** (đã xác nhận khớp 100% giữa `backend/routing/anti_442.py` của `AG-1` và `core-rust/nav-engine/src/fallback.rs` của `AG-2`).
4. **Quy ước Phối hợp Liên-Lane & Phê duyệt Checkpoint `R3` Wave 1 (Chủ dự án duyệt 18/12/2026):**
   - **R3 APPROVED (mở khóa tiếp tục Wave 1, chờ merge DAG `M1-G1.2`):** `M1-B1` (`origin/lane/backend @ d32a2e0`, mở khóa `AG-1` chạy `M1-B2..B3`), `M1-C1` & `M1-C2` (`origin/lane/core-rust @ f31d41d`), và `M1-W1` (`origin/lane/watches-v1 @ b0af34c`).
   - **Khóa sẵn 2 điểm tích hợp Wave 2 (`D-010`):** (a) `AG-3`/`AG-4` phải nạp đủ JSON 11 trường từ `profiles/xiaomi/band9.json` trước khi gắn Rust SDK thật (`M1-G1.3`) để tránh crash `InvalidDeviceProfile`; (b) `AG-3`/`AG-4` (`M1-I3`/`M1-A3`) chốt rõ framing `@system.interconnect` (`hex` vs `base64`/raw) với `watches/xiaomi-vela/shared/vela_bridge.js`. Đề xuất tùy chọn `SwiftStub/Package.swift` của `AG-3` không chặn Wave 1.

## Hệ quả & Ràng buộc Bất biến
- Không làm gãy test của `AG-2..AG-5` giữa Wave 1 và giữ nguyên niêm phong `contracts-v1.0.0`.
- Khi mở đợt `contracts-v1.0.1` (`D-009`), `AG-0` bắt buộc cập nhật đồng bộ `contracts/`, `CONTRACTS_SHA256.txt`, `.audit/protected_checksums.sha256`, `sim-mock/navi-mock-api/`, và thông báo `AG-3`/`AG-4` cập nhật test `error_catalog.json` trong cùng một nhịp có chủ dự án duyệt `R3`.
