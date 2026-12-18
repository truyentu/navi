# docs/00_INDEX.md — Điểm Vào Duy Nhất của Hệ thống Tài liệu `navi2`

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Quy chế Tài liệu (`R1–R6`):**
- **R1 (Một cây `docs/` duy nhất):** Mọi tài liệu kiến trúc, kế hoạch, ADR và nghiên cứu nằm dưới `docs/`; cấm tạo thư mục tài liệu song song (`repo-docs/`, `wiki/`).
- **R2 (Header bắt buộc):** Mọi file tài liệu sống ghi rõ trạng thái (`[CURRENT]` / `[TARGET]` / `[FROZEN]`) và ngày cập nhật.
- **R3 (Tách Hiện trạng vs Đích đến):** `CURRENT_STATE.md` chỉ mô tả thứ **đã tồn tại và kiểm chứng**; kiến trúc mục tiêu đánh dấu `[TARGET]`.
- **R4 (ADR Bất biến):** File `docs/decisions/ADR-*.md` đã duyệt không sửa nội dung cốt lõi; đổi hướng bằng cách tạo ADR mới ghi `supersedes: ADR-XXX`.
- **R5 (Ngân sách Dòng Cứng):** `AGENTS.md ≤ 60L`, `CURRENT_STATE.md ≤ 150L`, `DEBT.md ≤ 150L`, `shared_status/*.md ≤ 100L`, `docs/lanes/*.md ≤ 120L`, `M*/{PLAN,TASKS,ACCEPTANCE}.md ≤ 250L`.
- **R6 (Chống trùng lặp):** Lane Briefs & Plans trỏ link sang `contracts/` và `design-spec-v1.md`, không copy-paste lại bảng thông số.

---

## 1. Lối vào Khởi phiên (Đọc trước tiên)
| File | Vai trò | Đối tượng đọc |
| :--- | :--- | :--- |
| [AGENTS.md](../AGENTS.md) | Luật vận hành cứng (`≤ 60L`), Write Scope & Isolation Gates | **Mọi Antigravity (`AG-0..AG-5`)** |
| [CURRENT_STATE.md](../CURRENT_STATE.md) | Ảnh chụp sống hiện tại & bước kế tiếp (`≤ 150L`) | `AG-0` + Chủ dự án |
| [DEBT.md](../DEBT.md) | Nợ kỹ thuật & khoảng trống kiểm chứng đang mở (`≤ 150L`) | `AG-0` + Chủ dự án |
| [shared_status/README.md](../shared_status/README.md) | Quy cách báo cáo sóng & đề xuất đổi Contract (`CR`) | `AG-0..AG-5` |

## 2. Đặc tả Kiến trúc & Nghiên cứu Nền (Đã Xác minh)
| File | Phạm vi | Trạng thái |
| :--- | :--- | :---: |
| [design-spec-v1.md](design-spec-v1.md) | **Master Design Spec `v1.2`** — Nguồn chân lý tổng thể (`452L`) | `[CURRENT]` |
| [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md) | `Valhalla-VN`, `Ferrostar`, Geocoding 3 tầng, GNSS, 34 tỉnh R2 & FinOps | `[FROZEN]` |
| [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md) | 4 hệ sinh thái RTOS, License Audit & giao thức `UWP-NAV v1` | `[FROZEN]` |
| [research-vn-market-and-responsive-watch-ui.md](research-vn-market-and-responsive-watch-ui.md) | 6 trụ cột tính năng, 38 model, 4 khuôn Responsive UI & Store Compliance | `[FROZEN]` |
| [research-anchor-models-porting-strategy.md](research-anchor-models-porting-strategy.md) | Chiến lược **4 Anchor Model**, Ma trận Porting & Dự toán Golden Bench | `[FROZEN]` |

## 3. Cấu trúc Mô-đun & Quyết định Kiến trúc Bất biến (`ADRs`)
- **Kiến trúc Mô-đun:** [modules.json](structure/modules.json) (`M01..M15` DAG) • [module-layout.md](structure/module-layout.md) • [boundary-walkthroughs.md](structure/boundary-walkthroughs.md)
- **ADRs (`[FROZEN]`):**
  - [ADR-001](decisions/ADR-001-rust-core-uniffi-native-shells.md) — Shared Rust Core (`UniFFI` SDK Producer) + Thin Native SwiftUI & Jetpack Compose
  - [ADR-002](decisions/ADR-002-vn-navigation-core-valhalla-ferrostar-r2.md) — Lõi Dẫn đường VN (`Valhalla-VN` + `Ferrostar` + 34 Tỉnh R2 + Local Decree 168)
  - [ADR-003](decisions/ADR-003-uwp-nav-v1-and-cleanroom-license-firewall.md) — Giao thức `UWP-NAV v1` (`0x01–0x06`) & Tường lửa Bản quyền Clean-Room
  - [ADR-004](decisions/ADR-004-four-anchor-models-and-single-codebase-watches.md) — Chiến lược 4 Anchor Model & Single-Codebase `watches/` (`shared/` + `targets/`)
  - [ADR-005](decisions/ADR-005-six-lane-worktree-and-store-billing-compliance.md) — Vận hành 6-Lane Parallel Worktree, 4 Isolation Gates & Tuân thủ Thanh toán Store
  - [ADR-006](decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md) — Giữ Đóng băng `contracts-v1.0.0` Suốt Wave 1, Gom `CR-B1-01/02` Sang `v1.0.1` & R3 Checkpoint Sign-Off

## 4. Lộ trình, Lane Briefs & Kế hoạch Thực thi (`Rolling-Wave`)
- **Bản đồ tổng thể:** [MASTER_ROADMAP.md](roadmap/MASTER_ROADMAP.md) (`M0 → M4`, điều kiện chuyển mốc)
- **Mốc `M0 / Wave 0` (Đang chốt `U5.4`):** [PLAN.md](roadmap/M0_wave0/PLAN.md) • [TASKS.md](roadmap/M0_wave0/TASKS.md) • [ACCEPTANCE.md](roadmap/M0_wave0/ACCEPTANCE.md) • [Checkpoint M0](plans/m0-wave0-checkpoint.md) • [PoC-D1 Report](plans/m0-u2-poc-d1-report.md)
- **Kế hoạch Chi tiết `M1 / Wave 1–2` (3 Anchor `v1.0`):** [PLAN.md](roadmap/M1_v1_anchors/PLAN.md) • [TASKS.md](roadmap/M1_v1_anchors/TASKS.md) • [ACCEPTANCE.md](roadmap/M1_v1_anchors/ACCEPTANCE.md) • [Wave 2 Runbook](plans/m1-wave2-integration-runbook.md) • [PoC-H1/H2 Report Template](plans/m1-poc-h1-h2-report.md)
- **Lane Briefs & Chỉ thị Sóng cho 5 Worker Song song (`ACTIVE — WAVE 1`):**
  - **[DISPATCH.md](lanes/DISPATCH.md)** *(Bảng chỉ thị sống từ `AG-0`: R3 sign-off, ADR-006, D-010 cho `AG-1..AG-5`)*
  - [LANE_BACKEND.md](lanes/LANE_BACKEND.md) (`AG-1`) • [LANE_CORE.md](lanes/LANE_CORE.md) (`AG-2`) • [LANE_IOS.md](lanes/LANE_IOS.md) (`AG-3`) • [LANE_ANDROID.md](lanes/LANE_ANDROID.md) (`AG-4`) • [LANE_WATCHES.md](lanes/LANE_WATCHES.md) (`AG-5`)
- **Lưu trữ lịch sử:** [SP_LOG.md](history/SP_LOG.md) • [DEBT_CLOSED.md](history/DEBT_CLOSED.md)
