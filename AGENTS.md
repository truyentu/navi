# AGENTS.md — Luật Vận hành Dự án `navi2` (6-Lane Parallel Worktree)

**Quy chế Khởi phiên (Đọc đúng 3 file trước khi làm bất kỳ việc gì):**
1. Đọc `AGENTS.md` (file này).
2. `AG-0`: đọc `CURRENT_STATE.md` → `docs/roadmap/<M>/TASKS.md`. Worker (`AG-1..AG-5`): đọc `docs/lanes/LANE_<X>.md` → `contracts/`.
3. **KHÔNG** đọc tràn lan toàn bộ `docs/research-*.md` trừ khi task trỏ thẳng tới 1 mục cụ thể.

## 1. Quyền Ghi Độc quyền (`Zero-Overlap Write Scope`)
- `AG-0` (`main`): `contracts/**`, `docs/**`, `scripts/**`, `sim-mock/**`, `AGENTS.md`, `CURRENT_STATE.md`, `DEBT.md`.
- `AG-1` (`lane/backend`): `backend/**`, `shared_status/LANE_BACKEND.md`.
- `AG-2` (`lane/core-rust`): `core-rust/**`, `profiles/**`, `shared_status/LANE_CORE.md`.
- `AG-3` (`lane/mobile-ios`): `mobile-ios/**`, `adapters/xiaomi-ios-blev2/**`, `adapters/huawei-wearengine-ios/**`, `shared_status/LANE_IOS.md`.
- `AG-4` (`lane/mobile-android`): `mobile-android/**`, `adapters/xiaomi-android-xms/**`, `adapters/huawei-wearengine-android/**`, `shared_status/LANE_ANDROID.md`.
- `AG-5` (`lane/watches-v1`): `watches/xiaomi-vela/**`, `watches/huawei-shared-core/**`, `watches/huawei-lite-js/**`, `shared_status/LANE_WATCHES.md`.
- Worker **CẤM tự sửa `contracts/`**; nếu cần đổi hợp đồng, ghi đề xuất `CR` trong `shared_status/LANE_<X>.md` để `AG-0` duyệt ADR.

## 2. Trần Chống God-File, God-Doc & God-PR (`HARD FAIL` trong `gate_local --strict`)
- **Code:** Rust `≤ 400L` | Adapter/Backend/Watch logic `≤ 300L` (Huawei Lite JS `< 48 KB`/file) | UI `≤ 280L` | DB Schema `≤ 200L` | Contract `≤ 180L`.
- **Docs:** `AGENTS.md ≤ 60L` | `CURRENT_STATE.md ≤ 150L` | `DEBT.md ≤ 150L` | `shared_status/LANE_*.md ≤ 100L` | `docs/lanes/*.md ≤ 120L` | `M*/{PLAN,TASKS,ACCEPTANCE}.md ≤ 250L`.
- **Unit/PR:** `2–5 files`, `≤ 800 dòng diff`; tách riêng `Feature` vs `Refactor` vs `Device-Fix`. Nợ ngoài phạm vi ghi vào `shared_status/` để `AG-0` tổng hợp vào `DEBT.md`.
- **Root Hygiene:** Cấm để log/scratch/binary ngoài `debug_output/` (gitignored). `.audit/` tự dọn giữ tối đa 10 bản gần nhất.

## 3. Cổng Bắt buộc, Bản quyền & Phân tầng Rủi ro
- Mọi commit/PR phải PASS **`python scripts/gate_local.py --strict [--lane=<X>]`** (kiểm tra `lock_rules` SHA-256 + `CrossVendorIsolationGate` + `LaneScopeGate` + `WatchSafetyTokenScanGate` + `StoreComplianceGate` + `AntiFakeNavTelemetryGate`).
- **Cấm tuyệt đối:** Copy mã `AGPL/GPL/NONE` (clean-room 100%); đưa nút nhập mã chuyển khoản vào bản App Store/Google Play; tự ý nới trần gate/xóa file/chạy lệnh git phá hủy không có duyệt của chủ dự án.
- **Phân tầng Rủi ro:** `R1` (self-review) | `R2` (`gate_local --strict` + `brand-spec-reviewer` & `brand-code-reviewer`) | `R3` (`Valhalla-VN`, `ble-v2-cleanroom`, `Safe-Boot`, `StoreCompliance`, Governance: đủ `R2` + negative/soak tests + **bắt buộc chủ dự án duyệt**).
- Ngôn ngữ giao tiếp & tài liệu: **Tiếng Việt** (giữ thuật ngữ kỹ thuật tiếng Anh chuẩn).
