# M0 (Wave 0) — Governance, PoC-D1 (`Valhalla-VN`), `contracts-v1.0.0` & 6-Lane Bootstrap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `brand-dev-kit:executing-plans` (chạy tuần tự duy nhất trên cửa sổ `AG-0` ở Wave 0 — chưa mở 5 worker song song cho đến khi `M0` đạt 100% `ACCEPTANCE.md`). Theo dõi từng bước bằng checkbox (`- [ ]`) tại [TASKS.md](TASKS.md).

**Goal:** Dựng hoàn chỉnh hạ tầng quản trị fail-closed (`gate_local.py --strict`), xác minh dữ liệu định tuyến xe máy Việt Nam thực tế (**PoC-D1**), đóng băng toàn bộ tầng hợp đồng **`contracts/` (`tag: contracts-v1.0.0`)**, cung cấp 3 bộ **`sim-mock/`** tất định và khởi tạo sẵn **5 thư mục `git worktree`** để mở khóa 5–6 Antigravity chạy song song ở Wave 1 (`M1`).

**Architecture:** `AG-0` vận hành tuần tự trên nhánh `main` theo đúng 5 unit gọn (`M0-U1` → `M0-U5`), mỗi unit chạm `2–5` file chính (`≤ 800` dòng diff) và áp TDD/test-first cho mọi script cổng kiểm định & bộ fixture hợp đồng. Toàn bộ thông số ngưỡng trần đọc từ 1 nguồn chân lý duy nhất `docs/structure/modules.json`.

**Tech Stack:** Git + Git Worktree, Python 3.11+ (`scripts/gate_local.py`, `scripts/lock_rules.py`, `pytest`), PowerShell 7 (`scripts/setup_worktrees.ps1`), Docker (`Valhalla 3.9.2`, `Meilisearch CE v1.60.2`, `osmium-tool`, `Planetiler`), OpenAPI 3.1, UniFFI UDL, JSON Schema, GitHub Actions.

---

## Phạm vi Mốc `M0 / Wave 0` (`Scope IN / Scope OUT`)
- **Scope IN:** Khởi tạo Git repo + CI nền; 4 Isolation Gates + `lock_rules` SHA-256; chạy PoC-D1 trên `vietnam-latest.osm.pbf`; toàn bộ `contracts/**` + golden/negative binary fixtures + `CONTRACTS_SHA256.txt`; 3 bộ `sim-mock/**`; 5 bộ `tests/golden-traces/`; script `setup_worktrees.ps1` & chuẩn bị bản kế hoạch `M1`.
- **Scope OUT:** **KHÔNG** viết mã sản xuất của `core-rust/`, `mobile-ios/`, `mobile-android/`, `backend/` production hay `watches/` (đó là nhiệm vụ Wave 1 của 5 worker `AG-1..AG-5`).

---

## Phân rã 5 Unit Thực thi (`M0-U1` → `M0-U5`)

### Unit `M0-U1`: Khởi tạo Git, Cổng Fail-Closed `scripts/gate_local.py --strict` & CI (`Risk: R3`)
- **Scope OUT:** Không sửa `docs/design-spec-v1.md` hay tạo file code ứng dụng.
- **Files:**
  - Create: `.gitignore` (ignore `debug_output/`, `.audit/runs/`, build caches)
  - Create: `scripts/gate_local.py` (`≤ 300L`, CLI điều phối đọc `docs/structure/modules.json` & chạy toàn bộ checks)
  - Create: `scripts/gate_checks.py` (`≤ 300L`, tách riêng 4 Isolation Gates: `LaneScopeGate`, `CrossVendorIsolationGate`, `WatchSafetyTokenScanGate`, `StoreComplianceGate`, kèm Root Hygiene & File/Doc Size Caps)
  - Create: `scripts/lock_rules.py` (`≤ 150L`, sinh/kiểm tra `.audit/protected_checksums.sha256` & tự dọn `.audit/runs/` giữ 10 bản gần nhất)
  - Create: `.github/workflows/ci-gates.yml` (chạy `gate_local.py --strict` trên mọi PR + tự nhận diện nhánh `lane/*`)
  - Test: `tests/governance/test_gate_local.py` (unit test chứng minh fail-closed: file vượt trần dòng FAIL, `pauseDropWristScreenOff(true)` FAIL, `"480*408"` FAIL, `Nhập mã quà tặng` FAIL, sửa ngoài `Write Scope` FAIL, sửa file niêm phong SHA-256 FAIL!)
- **Verify:** `pytest tests/governance/test_gate_local.py -v` và `python scripts/gate_local.py --strict --lane=AG-0` → `0` lỗi.

### Unit `M0-U2`: PoC-D1 Thực tế Dữ liệu & Định tuyến Xe máy Việt Nam (`Risk: R3`)
- **Scope OUT:** Chưa triển khai production K8s/Cloudflare/Auth API; mọi file tạm `.pbf`/tile lưu trong `debug_output/poc-d1/` (gitignored).
- **Files:**
  - Create: `scripts/poc_d1/vn_motorway_patch.lua` (`≤ 180L`, vá 4 lỗi OSM VN: cấm xe máy lên cao tốc kể cả 615 đoạn `motor_vehicle=yes`, mở hẻm VN, tốc độ hẻm)
  - Create: `scripts/poc_d1/run_poc_d1.py` (`≤ 280L`, chạy 50 tuyến VN khó gồm `Cầu Tự Phú → Ngô Quyền`, `189/11 Hoàng Cầm`, `Phan Văn Chương`, `QL.4D Lào Cai`, `Hải Dương` + 3-Tier Anti-442 + Anti-ZigZag + benchmark `Meilisearch CE` 500 truy vấn gồm `94 Nguyễn Văn Kỉnh` & 63→34 tỉnh)
  - Create: `tests/poc_d1/vn_50_routes.json` & `tests/poc_d1/vn_500_queries.json` (bộ dữ liệu kiểm chứng lặp lại được)
  - Create: `docs/plans/m0-u2-poc-d1-report.md` (ghi kết quả đo thực tế, bảng dung lượng 34 gói tỉnh `15–45 MB` và Recall@5)
- **Verify:** `python scripts/poc_d1/run_poc_d1.py --verify` → `50/50` tuyến `0` lỗi `442`, `0` tuyến lọt cao tốc, Thẻ #1 không zig-zag chậm hơn tuyến thay thế, dung lượng mỗi gói tỉnh nằm trong khung mục tiêu.

### Unit `M0-U3`: Đóng băng Tầng 0 `contracts/` (`depends_on: []`, `CONTRACTS_SHA256.txt`) (`Risk: R3`)
- **Scope OUT:** Không viết mã runtime Rust/Swift/Kotlin/JS bên trong `contracts/`; mỗi file contract `≤ 180L`.
- **Files:**
  - Create: `contracts/uwp-nav-v1/schema.json` + `contracts/uwp-nav-v1/fixtures/{valid,invalid}/*.bin` (đủ 6 gói `0x01..0x06`, Little-Endian, CRC-8, `0x02 ≤ 64B` có `zone_flags` tại offset `28`, `0x06 ≤ 56B`)
  - Create: `contracts/uniffi/navi_core.udl` (giao diện đóng băng Rust Core ↔ Swift / Kotlin)
  - Create: `contracts/api/openapi-v1.yaml` (Routing, Search, 34-Province Packs, Auth/Trial, Personal Pin)
  - Create: `contracts/profiles/device_profile.schema.json` + `contracts/errors/error_catalog.json` (100% mã lỗi ánh xạ tiếng Việt + hướng dẫn hành động)
  - Create: `contracts/design-tokens/tokens.json` + `contracts/design-tokens/build-assets.mjs` (đồng bộ 4 Archetype & 22 icon nguồn từ Watch UI Mockup v2)
  - Create: `contracts/CONTRACTS_SHA256.txt` (niêm phong toàn bộ file trong `contracts/`)
  - Test: `tests/contracts/test_uwp_fixtures.py` (kiểm round-trip & negative CRC-8/overflow/invalid `msg_type` + kiểm 100% `error_catalog.json` có chuỗi tiếng Việt hợp lệ)
- **Verify:** `pytest tests/contracts/test_uwp_fixtures.py -v` và `python scripts/lock_rules.py --verify-contracts`.

### Unit `M0-U4`: Dựng 3 Bộ `sim-mock/` Tất định & 5 Bộ `tests/golden-traces/` (`Risk: R2`)
- **Scope OUT:** Mock chỉ phát dữ liệu tất định theo `contracts/` để 5 worker chạy độc lập ngày 1 — không chứa thuật toán routing/crypto thật.
- **Files:**
  - Create: `sim-mock/navi-mock-phone/mock_phone.py` (`≤ 250L`, phát tuần tự khung `UWP-NAV 0x01..0x06` cho `AG-5` test Watch không cần Phone)
  - Create: `sim-mock/navi-mock-core/SwiftStub/NaviCoreMock.swift` & `sim-mock/navi-mock-core/KotlinStub/NaviCoreMock.kt` (`≤ 200L` mỗi file, khớp `navi_core.udl` để `AG-3`/`AG-4` dựng UI ngay ngày 1)
  - Create: `sim-mock/navi-mock-api/server.py` (`≤ 220L`, mock server khớp `openapi-v1.yaml`, mô phỏng cả `200`, `442`, `429`, `503` cho Mobile test fallback `< 200ms`)
  - Create: `tests/golden-traces/trace_01_hcm_alleys.jsonl` .. `trace_05_ble_drop_idle_8h.jsonl` + `tests/golden-traces/replay_runner.py` (`≤ 250L`, mô phỏng 38+ `DeviceProfile` cho `AntiFakeNavTelemetryGate`)
- **Verify:** `pytest tests/golden-traces/test_sim_mock_and_replay.py -v` → 100% PASS, 0 skipped.

### Unit `M0-U5`: Kịch bản `setup_worktrees.ps1`, Gắn Tag `contracts-v1.0.0` & Khởi tạo Plan `M1` (`Risk: R2`)
- **Scope OUT:** Không bắt đầu viết code Wave 1 trong bước này; dừng ngay sau khi mở khóa 5 worktree sạch để chuyển sang vận hành song song.
- **Files:**
  - Create: `scripts/setup_worktrees.ps1` (`≤ 120L`, tự tạo 5 thư mục `../wt-backend`, `../wt-core`, `../wt-ios`, `../wt-android`, `../wt-watches` trên 5 nhánh `lane/*` từ tag `contracts-v1.0.0` và seed 5 file `shared_status/LANE_*.md`)
  - Create: `docs/roadmap/M1_v1_anchors/{PLAN.md,TASKS.md,ACCEPTANCE.md}` (điền kế hoạch Wave 1 cho 5 worker căn cứ trên `contracts-v1.0.0` đã đóng băng)
  - Modify: `docs/lanes/LANE_*.md` (điền danh sách Task Wave 1 cụ thể), `CURRENT_STATE.md`, `docs/plans/m0-wave0-checkpoint.md`
- **Verify:** Chạy `python scripts/lock_rules.py --seal` (chủ dự án duyệt) → `python scripts/gate_local.py --strict --lane=AG-0` PASS → gắn tag `contracts-v1.0.0` → chạy `pwsh -File scripts/setup_worktrees.ps1 -DryRun` rồi thực thi tạo 5 worktree.

---

## Cổng Xác nhận Trước khi Chuyển Sóng (`R2/R3 Review`)
- Cuối `M0-U1`, `M0-U2`, `M0-U3` (`R3`): bắt buộc soát chéo độc lập read-only bằng `brand-spec-reviewer` & `brand-code-reviewer` + **chủ dự án duyệt kết quả PoC-D1 & `CONTRACTS_SHA256.txt`** trước khi gắn tag `contracts-v1.0.0`.
