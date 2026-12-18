# ADR-005: Vận hành 6-Lane Parallel Worktree, 4 Isolation Gates & Tuân thủ Thanh toán Store

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không)* • **Risk Tier:** `R3`

## Bối cảnh
Dự án cần tăng tốc tối đa bằng cách chạy song song **5–6 cửa sổ Antigravity** trên cùng 1 GitHub Repo mà không gây xung đột merge, không phình nợ kỹ thuật/God-file và tuyệt đối không vi phạm chính sách thanh toán của Apple App Store / Google Play Việt Nam (gây nguy cơ khóa tài khoản Developer).

## Quyết định
1. **Mô hình 6-Lane Parallel Worktree (`AG-0..AG-5`):**
   - 1 Modular Monorepo + 6 thư mục `git worktree` riêng biệt (`main/`, `wt-backend/`, `wt-core/`, `wt-ios/`, `wt-android/`, `wt-watches/`), **Zero-Overlap Write Scope** quy định cứng trong `docs/structure/modules.json`.
   - Chỉ `AG-0` ghi `contracts/`, `docs/`, `CURRENT_STATE.md` (`≤ 150L`), `DEBT.md` (`≤ 150L`). Các worker báo cáo qua `shared_status/LANE_<X>.md` (`≤ 100L`) và chỉ đổi hợp đồng thông qua đề xuất `CR`.
   - Vận hành theo sóng: **Wave 0 (`AG-0` tuần tự)** đóng băng `contracts-v1.0.0` + `sim-mock/` → **Wave 1..N (5–6 Antigravity song song)** → `AG-0` merge & tag `wave-N`.
2. **4 Isolation Gates & Niêm phong `lock_rules` SHA-256 (`scripts/gate_local.py --strict`):**
   - Fail-closed kiểm tra SHA-256 file quản trị, Root Hygiene, trần file code (`≤ 400/300/280/200/180L`), trần doc, `CrossVendorIsolationGate + LaneScopeGate`, `WatchSafetyTokenScanGate`, `StoreComplianceGate`, và `AntiFakeNavTelemetryGate` (5 Golden Traces + Onboarding Airplane/200% font).
3. **Tuân thủ Thanh toán & Dùng thử Không Rào cản:**
   - Dùng thử 7 ngày **Non-IAP & không khóa Google Play Integrity**.
   - Bản **App Store & Google Play VN**: chỉ dùng native Apple IAP / Google Play Billing + đồng bộ tài khoản hợp pháp Apple `3.1.3(b)` — **TUYỆT ĐỐI CẤM nút nhập mã kích hoạt/chuyển khoản trong app** (`StoreComplianceGate` HARD FAIL).
   - Tách build **Huawei AppGallery / Direct APK Website** hỗ trợ VietQR hợp pháp cho máy Android nội địa CN / Non-GMS.

## Hệ quả & Ràng buộc Bất biến
- Mọi thay đổi file quản trị hoặc cổng `R3` bắt buộc chủ dự án duyệt; trên PC Windows ≤ 32 GB RAM giới hạn `CARGO_BUILD_JOBS=4` & Gradle `--max-workers=4` khi chạy song song.
