# M0 (Wave 0) — Danh sách Tác vụ Chi tiết (`TASKS.md`)

**Trạng thái:** `[CLOSED — M0 COMPLETE]` • **Cập nhật:** 18/12/2026 • **Người thực thi:** Duy nhất `AG-0` (tuần tự) • **Quy tắc:** Chỉ đánh dấu `[x]` sau khi chạy lệnh kiểm chứng PASS thật sự.

---

## Unit `M0-U1`: Git Repo, `scripts/gate_local.py --strict` & CI (`Risk: R3`)
- [x] **U1.1 — Khởi tạo Git & `.gitignore`:** Chạy `git init -b main`, tạo `.gitignore` + `.gitattributes` (`eol=lf`), kiểm `git status` sạch file rác ở root.
- [x] **U1.2 — Viết failing tests cho 4 Isolation Gates & Caps (`tests/governance/`):** Tạo 73 test cases across `conftest.py`, `test_gate_local.py`, `test_watch_safety_gates.py`, `test_isolation_and_store_gates.py` phủ đầy đủ 6 nhóm lỗi fail-closed + git worktree `.git` + `git mv` staged/committed + binary SHA-256.
- [x] **U1.3 — Xác nhận test FAIL trước khi viết code:** Chạy `pytest tests/governance/test_gate_local.py -v` → FAIL trước khi implement (Red phase).
- [x] **U1.4 — Implement `scripts/gate_checks.py` (`260/300L`), `scripts/gate_watch_safety.py` (`173/300L`), `scripts/gate_local.py` (`180/300L`) & `scripts/lock_rules.py` (`150/150L`):** Đọc toàn bộ ngưỡng và DAG từ `docs/structure/modules.json`, tự dọn `.audit/runs/` giữ 10 bản gần nhất.
- [x] **U1.5 — Tạo `.github/workflows/ci-gates.yml` (`71L`) & xác nhận PASS:** `73/73` pytest PASS (`0` skipped) & `gate_local.py --strict --lane=AG-0` PASS (`8/8`).
- [x] **U1.6 — Review R3 & Commit:** Đạt `PASS` từ cả `brand-spec-reviewer` & `brand-code-reviewer` (2 vòng), chủ dự án duyệt niêm phong `python scripts/lock_rules.py --seal` & commit `M0-U1`.

---

## Unit `M0-U2`: PoC-D1 Dữ liệu OSM VN, `Valhalla-VN` 3.9.2 & `Meilisearch CE` (`Risk: R3`)
- [x] **U2.1 — Chuẩn bị dữ liệu cục bộ:** Tải `vietnam-latest.osm.pbf` (`369.2 MiB`, `geo2day` `17/12/2026`) vào Docker volume `navi2_poc_d1` (`E:`), thống kê thật qua `vn_pbf_tools.py stats` (`7,588/11,441` cao tốc thiếu `motorcycle=no`, `328` bẫy `motor_vehicle=yes`, `20` đoạn Cao Bồ – Mai Sơn `120 km/h` gắn nhầm `motorcycle=yes`, `868,450` `service`, `4,442` `living_street`).
- [x] **U2.2 — Tạo bộ dữ liệu benchmark lặp lại được:** Viết `tests/poc_d1/vn_50_routes.json` (50 tuyến khó VN gồm `R01..R50`, mở rộng `R13` hành lang Cao Bồ – Mai Sơn) và `tests/poc_d1/vn_500_queries.json` (`500/500` truy vấn độc nhất `LF`, `0` trùng lặp, `0` typo, phủ đủ 23 tỉnh sáp nhập).
- [x] **U2.3 — Chạy baseline trước khi vá (xác nhận tồn tại lỗi thực tế):** Chạy `Valhalla 3.9.2` mặc định trên 50 tuyến → `baseline-moto` đạt `47/50` (`1` lỗi `442` tại `R07`, `2` tuyến lọt cao tốc `R15` CT.04 & `R19` CT.01), lưu log tại `debug_output/poc-d1/baseline.json`.
- [x] **U2.4 — Áp bản vá VN (`vn_pbf_tools.py` ↔ `vn_motorway_patch.lua`) & chạy `run_poc_d1.py`:** Build lại `Valhalla-VN 3.9.2` (`11,182` motorway + `375` motorroad + `25` hầm/cầu cạn + `2,083` `moped=no` + `198` bollard), áp Anti-ZigZag & 3-Tier Anti-442 (`costing: motorcycle` thuần); đo 34 gói tỉnh (`L2` trung vị `23.80 MB`, `FTS5` `14.40 MB`) & chạy `Meilisearch CE v1.60.2` (`366,050` POI gán đa giác OSM thật) trên 500 truy vấn (`Planetiler` + Geofabrik `admin_level=2 VN` + Overture ghi nợ `D-007`/`D-008` cho `M2`).
- [x] **U2.5 — Xuất báo cáo & Kiểm chứng PASS:** Ghi số liệu thật vào `docs/plans/m0-u2-poc-d1-report.md`; `run_poc_d1.py --verify` PASS `8/8` (`50/50` tuyến, `0` `442`, `0` vi phạm, `min_traced=25`, `Strict Recall@5 = 90.2%`, khớp SHA-256 `vn_pbf_tools.py`), `lua5.4` `10/10` PASS, `pytest` `81/81` PASS.
- [x] **U2.6 — Review R3 & Commit:** Đạt `PASS` từ cả `brand-spec-reviewer` (Vòng 2) & `brand-code-reviewer` (Vòng 3), chủ dự án duyệt `M0-U2` (kèm ngoại lệ `D-007`/`D-008`) → `gate_local.py --strict --lane=AG-0` PASS (`8/8`) → commit `M0-U2`.

---

## Unit `M0-U3`: Đóng băng Tầng 0 `contracts/` (`CONTRACTS_SHA256.txt`) (`Risk: R3`)
- [x] **U3.1 — Viết failing tests hợp đồng (`tests/contracts/test_uwp_fixtures.py`):** Kiểm round-trip đủ 6 gói `0x01..0x06`, kiểm `0x02 ≤ 64 B` (có `zone_flags` offset `28`), `0x06 ≤ 56 B`, kiểm negative fixtures (sai magic `0xA1`, sai CRC-8, vượt trần byte), kiểm JSON Schema hợp lệ cho `device_profile.schema.json` và 100% mã lỗi trong `error_catalog.json` có chuỗi tiếng Việt + không chứa chuỗi hệ thống thô.
- [x] **U3.2 — Xác nhận test FAIL:** Chạy `pytest tests/contracts/test_uwp_fixtures.py -v` → FAIL trước khi implement.
- [x] **U3.3 — Viết đủ 6 nhóm hợp đồng (mỗi file `≤ 180L`):** `contracts/uwp-nav-v1/schema.json` + golden/negative `.bin`; `contracts/uniffi/navi_core.udl`; `contracts/api/openapi-v1.yaml`; `contracts/profiles/device_profile.schema.json`; `contracts/errors/error_catalog.json`; `contracts/design-tokens/{tokens.json,build-assets.mjs}`.
- [x] **U3.4 — Kiểm test PASS & sinh `CONTRACTS_SHA256.txt`:** Chạy `pytest tests/contracts/ -v` (`11/11` PASS; tổng repo `92/92` PASS) và `python scripts/lock_rules.py --seal-contracts` sinh `contracts/CONTRACTS_SHA256.txt`.
- [x] **U3.5 — Review R3 & Commit:** Chủ dự án duyệt đóng băng R3 → niêm phong kép `python scripts/lock_rules.py --seal` → `python scripts/gate_local.py --strict --lane=AG-0` PASS (`9/9`) → commit `M0-U3`.

---

## Unit `M0-U4`: Dựng 3 Bộ `sim-mock/` & 5 Bộ `tests/golden-traces/` (`Risk: R2`)
- [x] **U4.1 — Viết failing tests (`tests/golden-traces/test_sim_mock_and_replay.py` + `test_sim_mock_edge_cases.py`):** Chạy RED phase (`8/8` FAIL đúng lý do trước khi viết mã), phủ đủ `navi-mock-phone` khớp 7 golden fixtures `0x01..0x06`, `navi-mock-core` khớp 100% `navi_core.udl` + `public init`, `navi-mock-api` đủ 9 endpoint & `200`/`442`/`429`/`503`/`401`, và `replay_runner.py` + negative fail-closed trên 6 profile mẫu (Band 9, Band 9 Pro, Fit 5, GT 5, Bip 6, FR 165).
- [x] **U4.2 — Implement 3 bộ `sim-mock/`:** `sim-mock/navi-mock-phone/mock_phone.py` (`243L`), `sim-mock/navi-mock-core/{SwiftStub/{NaviCoreMockTypes.swift (117L),NaviCoreMock.swift (178L)},KotlinStub/{NaviCoreMockTypes.kt (78L),NaviCoreMock.kt (173L)}}`, `sim-mock/navi-mock-api/server.py` (`219L`).
- [x] **U4.3 — Tạo 5 bộ Golden Traces thực chiến VN & `replay_runner.py`:** `sample_profiles.json` + `trace_01_hcm_alleys.jsonl`..`trace_05_ble_drop_idle_8h.jsonl` + `watch_sim.py` (`245L`) + `replay_runner.py` (`58L`) đạt `30/30 PASS` (gồm Zalo gọi đi vs gọi đến, GMaps Opt-In & Glanceable Preview, 14.400 tick soak 4h, Auto-Yield BLE 30s & 8h Idle Silence).
- [x] **U4.4 — Kiểm PASS & Commit:** `pytest -v` (`101/101` PASS, `0` skipped) & `python scripts/gate_local.py --strict --lane=AG-0` (`9/9` PASS) + soát chéo R2 (`brand-spec-reviewer` & `brand-code-reviewer` Vòng 2 đều PASS) → commit `M0-U4`.

---

## Unit `M0-U5`: `setup_worktrees.ps1`, Tag `contracts-v1.0.0` & Kế hoạch `M1` (`Risk: R2`)
- [x] **U5.1 — Viết `scripts/setup_worktrees.ps1` (`118/120L`):** Hỗ trợ `-DryRun`, kiểm repo root + nhánh `main` sạch + tag `contracts-v1.0.0` + chống đè thư mục/nhánh/stale worktree/D-F ref trước khi chạy `git worktree add ../wt-<lane> -b lane/<x> contracts-v1.0.0`, seed 5 file `shared_status/LANE_*.md` (`8/100L`, UTF-8 LF) + bộ test `tests/governance/test_setup_worktrees.py` (`5/5` PASS).
- [x] **U5.2 — Chạy DryRun & kiểm tra toàn bộ Gate:** Chạy `pwsh -NoProfile -File scripts/setup_worktrees.ps1 -DryRun`, `python -m pytest tests/ -v`, `python tests/golden-traces/replay_runner.py --all` và `python scripts/gate_local.py --strict --lane=AG-0` PASS (`9/9`).
- [x] **U5.3 — Lập Kế hoạch Chi tiết `M1 / Wave 1` & Cập nhật 5 Lane Briefs:** Tạo `docs/roadmap/M1_v1_anchors/{PLAN.md,TASKS.md,ACCEPTANCE.md}` (mỗi file `≤ 250L`) căn cứ đúng `contracts-v1.0.0`, điền danh sách Task Wave 1 vào 5 file `docs/lanes/LANE_*.md` (`≤ 120L`), cập nhật `CURRENT_STATE.md` (`≤ 150L`), `docs/00_INDEX.md` và ghi `docs/plans/m0-wave0-checkpoint.md`.
- [x] **U5.4 — Đóng Mốc `M0` & Gắn Tag (Đã duyệt & Hoàn tất):** Commit `M0-U5` (`f7acb7e`) → gắn annotated tag `contracts-v1.0.0` (`f7acb7e`) → chạy `pwsh -NoProfile -File scripts/setup_worktrees.ps1` sinh 5 worktree `../wt-{backend,core,ios,android,watches}` + seed 5 `shared_status/LANE_*.md` (`8/100L`) → xác nhận `gate_local --strict --lane=AG-1..AG-5` PASS `9/9` trên cả 5 worktree.
