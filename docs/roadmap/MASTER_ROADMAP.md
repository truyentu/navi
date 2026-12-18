# MASTER_ROADMAP.md — Bản đồ Tổng thể `navi2` (`M0 → M4` • Rolling-Wave 6-Lane)

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 19/12/2026 • **Nguyên tắc Lập kế hoạch:** **Rolling-Wave** — chỉ lập Detailed Plan (`PLAN.md` + `TASKS.md` + `ACCEPTANCE.md`) cho **cột mốc sắp chạy kế tiếp** sau khi Exit Gate của mốc trước đã PASS 100% (chống phình tài liệu và lệch hợp đồng).

---

## 1. Bản đồ 5 Cột mốc (`M0 → M4`) & Điều kiện Mở khóa (Exit Gates)

| Cột mốc | Chế độ Vận hành | Mục tiêu Cốt lõi | Thiết bị / Phạm vi | Cổng Qua Mốc Bắt buộc (Hard Exit Gate) |
| :--- | :--- | :--- | :--- | :--- |
| **`M0` — Wave 0** *(Hiện hành)* | **1 Antigravity (`AG-0` tuần tự)** | Dựng GitHub Monorepo, `scripts/gate_local.py --strict` (4 Isolation Gates + `lock_rules`), chạy **PoC-D1 (`Valhalla-VN` + 34 tỉnh + `Meilisearch CE`)**, đóng băng **`contracts-v1.0.0`** + 3 bộ `sim-mock/` + sinh 5 `git worktree`. | Dữ liệu VN (`vietnam-latest.osm.pbf`) + Virtual Simulators | • 50/50 tuyến VN khó `0` lỗi `442` & `0` lọt cao tốc.<br>• `CONTRACTS_SHA256.txt` đóng băng (`tag: contracts-v1.0.0`).<br>• `gate_local.py --strict` PASS 100%, 5 worktree sẵn sàng.<br>→ Xem [M0_wave0/ACCEPTANCE.md](M0_wave0/ACCEPTANCE.md). |
| **`M1` — Wave 1–2** *(3 Anchor `v1.0`)* | **5–6 Antigravity Song song (`AG-0..AG-5`)** | Xây dựng Full 6 Trụ cột Tính năng (iOS + Android + Rust Core + Backend VN + Watch Apps) và hoàn thiện 100% trên **3 đồng hồ Anchor Đợt 1** (kèm hoàn tất **PoC-H1 & PoC-H2** trên phần cứng thật). | **`Xiaomi Band 9` + `Band 9 Pro`** & **`Huawei Watch Fit 5`** trên iOS 17/18 (RAM 4–6 GB) + Android GMS & CN | • 5 Golden Traces PASS 100% + 4h Soak Test Band 9/9 Pro `0` OOM/reboot + `0` icon `Xiaomi SmartHub` + `0` treo cứng Fit 5.<br>• Onboarding Chế độ Máy bay + cỡ chữ `200%` PASS.<br>• `StoreComplianceGate` & `WatchSafetyTokenScanGate` 0 lỗi. |
| **`M2` — Wave 3** *(Port 21 Mẫu `v1.0` & Phát hành)* | **Song song (`AG-0..AG-5`) → Canary** | Port từ 3 Anchor sang toàn bộ **21 mẫu `v1.0`** (9 Xiaomi Vela + 12 Huawei Lite Wearable), hoàn thiện đóng gói Store (App Store iOS, Google Play VN, Huawei AppGallery, Direct APK VietQR CN) & Canary Rollout `5% → 25% → 100%`. | Đủ **21 mẫu `v1.0`** (gồm `Band 10/10 Pro/11`, `Watch S4/S5`, `RW 6`, `Band 8 Pro` Android, `GT 4–7 Pro`, `Fit 3–5 Pro`) | • `WATCH_ARTIFACTS_SHA256.txt` & `CORE_SDK_SHA256.txt` niêm phong.<br>• Tỉ lệ lỗi `ble_disconnect_rate` / crash mọi model `< 1,5%`.<br>• Duyệt thành công App Store, CH Play & AppGallery Enterprise. |
| **`M3` — Wave 4** *(Release `v1.1`)* | **Song song (`AG-0` + `AG-2..AG-5`)** | Chạy **PoC-H3 (`Amazfit Bip 6`)** & **PoC-H4 (`Garmin Forerunner 165`)**, hoàn thiện trên 2 Anchor Đợt 2 rồi port sang **14 mẫu Amazfit Zepp OS 5.0** + **12 họ Garmin Connect IQ** (`M14`) — **0% chạm vào `M12/M13`**. | Tổng cộng **38+ mẫu** (thêm `Bip 6 → 14 mẫu Amazfit` & `FR 165 → 12 họ Garmin`) | • `CrossVendorIsolationGate` chứng minh `0` regression trên 21 mẫu `v1.0`.<br>• Bip 6 giữ Foreground `mstConnect` + `{ duration: 0 }` 45p `0` tắt màn, heap `≤ 2 MB`.<br>• FR 165 `0` crash `BacklightOnTooLongException` & `BLE_QUEUE_FULL`. |
| **`M4` — Wave 5+** *(Release `v1.2` & Scale 100k MAU)* | **Theo nhu cầu thị trường** | Thêm **`Huawei Watch 5/6/6 Pro` (ArkTS)** dùng chung `M15 huawei-shared-core`, thêm **`Wear OS`** (Popup Banner / Native `CallStyle`), kích hoạt **Self-Generating Probe Traffic (`0 USD`)** khi đạt ≥ 15k–30k MAU, và nội bộ hóa CMake `valhalla-mobile` (`D-005`). | Watch 5/6 + Samsung Watch 4–7/Ultra + 50k–100k+ MAU | • COGS duy trì `≤ 238–368 USD/tháng` ở 100k MAU (`> 93,5%` gross margin).<br>• Tách hoàn toàn rủi ro bus-factor `valhalla-mobile`. |

---

## 2. Nhịp Sóng Đồng bộ cho 5–6 Antigravity (`Wave Cadence`)
1. **Đầu sóng (`AG-0`):** Gắn tag `wave-N-start`, phát `PLAN/TASKS` của sóng vào `docs/roadmap/<M>/` và cập nhật mục tiêu ngắn vào 5 file `docs/lanes/LANE_*.md`.
2. **Trong sóng (5–6 cửa sổ Antigravity song song trên 6 `git worktree`):**
   - Mỗi worker chỉ code trong `Write Scope` được cấp, dùng `sim-mock/` để chạy test độc lập ngày 1.
   - Trước khi mở PR, bắt buộc PASS `python scripts/gate_local.py --strict --lane=<X>` và cập nhật tóm tắt (`≤ 100 dòng`) vào `shared_status/LANE_<X>.md`.
   - Nếu cần thay đổi `contracts/`, ghi mục `CR` (Change Request) trong `shared_status/LANE_<X>.md` — **cấm tự sửa `contracts/`**.
3. **Kết sóng (`AG-0` Integrator):**
   - Merge PR theo đúng thứ tự phụ thuộc: **`lane/backend` → `lane/core-rust` (xuất `CORE_SDK_SHA256.txt`) → `lane/watches-v1` (xuất `WATCH_ARTIFACTS_SHA256.txt`) → `lane/mobile-ios` & `lane/mobile-android`**.
   - Chạy toàn bộ E2E Integration + 5 Golden Traces + R2/R3 read-only subagent review (`brand-spec-reviewer` & `brand-code-reviewer`), cập nhật `CURRENT_STATE.md` / `DEBT.md` (`≤ 150 dòng`), tag `wave-N` → 5 worktree `git rebase wave-N`.

---

## 3. Phân vai 6 Cửa sổ Antigravity & Tài liệu Khởi phiên
| Cửa sổ | Worktree & Nhánh | Modules (`modules.json`) | Lane Brief |
| :---: | :--- | :--- | :--- |
| **AG-0** | `navi2/` (`main`) | `M01` + Governance + `sim-mock/` | [CURRENT_STATE.md](../../CURRENT_STATE.md) + [M0_wave0/PLAN.md](M0_wave0/PLAN.md) |
| **AG-1** | `wt-backend/` (`lane/backend`) | `M09` | [LANE_BACKEND.md](../lanes/LANE_BACKEND.md) |
| **AG-2** | `wt-core/` (`lane/core-rust`) | `M02..M08` + `profiles/` | [LANE_CORE.md](../lanes/LANE_CORE.md) |
| **AG-3** | `wt-ios/` (`lane/mobile-ios`) | `M10` | [LANE_IOS.md](../lanes/LANE_IOS.md) |
| **AG-4** | `wt-android/` (`lane/mobile-android`) | `M11` | [LANE_ANDROID.md](../lanes/LANE_ANDROID.md) |
| **AG-5** | `wt-watches/` (`lane/watches-v1`) | `M12`, `M13`, `M15` *(v1.1+: `M14`)* | [LANE_WATCHES.md](../lanes/LANE_WATCHES.md) |

---

## 4. Backlog Tính năng Mở rộng Cho `M2` / `v1.1` *(Không chạm `contracts-v1.0.0` Wave 1)*
- **`Multi-Alert Landscape Free-Ride HUD` (`D-013`):** Mở rộng chế độ `start_free_ride()` chạy nền song song với Google Maps / app dẫn đường khác (không cần tạo tuyến trong `navi2`):
  - **Hàng đợi đa cảnh báo phía trước (tối đa 3 biển báo/camera + khoảng cách đếm ngược):** camera phạt nguội/tốc độ, cấm đi thẳng, cấm quay đầu, cấm rẽ, khu dân cư; hiển thị cùng biển giới hạn tốc độ, tốc độ hiện tại đổi màu khi vượt tốc, và tên đường.
  - **Bố cục Xoay Ngang (`Landscape HUD`) + Dọc (`Portrait`)** chuyên dụng cho Xiaomi Band capsule (`M12`) và đồng bộ Huawei (`M13`/`M15`).
  - **Điều kiện mở khóa:** Thực hiện trong `M2` / `v1.1` bằng ADR nâng cấp append-only `contracts-v1.1` (`upcoming_alerts[<=3]` trên `UWP` & `UniFFI`) kết hợp dữ liệu biển báo đường phố rời trong pipeline ETL `M2` (`D-008`) — **giữ nguyên 100% `contracts-v1.0.0` suốt Wave 1**.
