# CURRENT_STATE.md — Ảnh chụp Trạng thái Dự án `navi2`

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 150 dòng`

## 1. Tóm tắt Vị trí Hiện tại
| Thuộc tính | Giá trị hiện tại |
| :--- | :--- |
| **Cột mốc hiện hành** | **`M1 / Wave 1 → MỞ HÀNG ĐỢI MERGE DAG (M1-G1.2)`** → Chủ dự án đã duyệt checkpoint **`R3`** cho `M1-B1`, `M1-C1..C3`, `M1-W1`; bắt đầu merge **Nút #1 `lane/backend` (`1c2a197`)** vào `main`; `M1-W3` & `M1-I3` vừa đẩy chờ kiểm toán R3 |
| **Đặc tả gốc đã duyệt** | [docs/design-spec-v1.md](docs/design-spec-v1.md) (`v1.2`, `452` dòng — đã đồng bộ 4 Anchor Models) |
| **Trạng thái Git & Worktree** | Nhánh `main` (đang merge DAG `M1-G1.2`), tag **`contracts-v1.0.0` (`f7acb7e`)**; `5/5` nhánh `origin/lane/*` đều xanh `ci-gates` (`0` vi phạm Write Scope); `lane/backend` đã rebase lên `9c591b8` |
| **Trạng thái `contracts/`** | **FROZEN (`contracts-v1.0.0` suốt Wave 1 theo [ADR-006](docs/decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md)):** `contracts/CONTRACTS_SHA256.txt` (`23` files, `d3a3093`) nguyên vẹn trong `.audit/protected_checksums.sha256`; `CR-B1-01/02/B3-01` gom sang `v1.0.1`/`M2` (`D-009`) |
| **Trạng thái `gate_local`** | **ACTIVE & SEALED (`d6dedef`):** `gate_local.py --strict --lane=AG-0` PASS (`9/9`), `main` CI `50319087047` PASS, `macos-15` `50320536857` (`M1-I2`, `31/31` XCTest) PASS; `50324422142` (`M1-I3`) đang chạy |
| **Kế hoạch Sóng Kế tiếp** | **`M1 / Wave 1–2` READY:** [docs/roadmap/M1_v1_anchors/PLAN.md](docs/roadmap/M1_v1_anchors/PLAN.md) + `TASKS.md` + `ACCEPTANCE.md` & 5 [docs/lanes/LANE_*.md](docs/lanes/LANE_BACKEND.md) đã điền đủ task Wave 1 |
| **Chiến lược 4 Anchor Model** | **Đợt 1 (`v1.0`):** `Band 9` + `Band 9 Pro` (Xiaomi) & `Watch Fit 5` (Huawei) • **Đợt 2 (`v1.1`):** `Bip 6` (Amazfit) & `Forerunner 165` (Garmin) |

## 2. Đã Hoàn thành (Đã Kiểm chứng)
- [x] **Nghiên cứu 4 trụ cột, Watch UI Mockup v2 (`2.200` tổ hợp, `0` lỗi) & Master Design Spec `v1.2`** (chi tiết lưu tại [docs/history/SP_LOG.md](docs/history/SP_LOG.md)).
- [x] **Nhịp 1 — Khung Governance, Roadmap & Plan `M0`:** `AGENTS.md`, `docs/00_INDEX.md`, `docs/structure/{modules.json,module-layout.md,boundary-walkthroughs.md}`, `docs/decisions/ADR-001..005`, `docs/roadmap/MASTER_ROADMAP.md`, `docs/lanes/LANE_*.md`, `docs/roadmap/M0_wave0/{PLAN,TASKS,ACCEPTANCE}.md`.
- [x] **Unit `M0-U1` (`R3` PASS + Sealed — `d6c25f9`):** `git init -b main`, `.gitignore`, `.gitattributes`, `scripts/{gate_local,gate_checks,gate_watch_safety,lock_rules}.py`, `.github/workflows/ci-gates.yml`, `.audit/protected_checksums.sha256`, `73/73` pytest PASS + R3 reviewers PASS.
- [x] **Unit `M0-U2` (`R3` PASS — `904e991`, PoC-D1):** `Valhalla-VN 3.9.2` đạt `50/50` tuyến (`0` lỗi `442`, `0` cao tốc/hầm/vành đai trên cao, `costing: motorcycle` thuần, `F-01` Cao Bồ – Mai Sơn `120 km/h` bị chặn trực tiếp), 34 gói tỉnh (`L2` trung vị `23.80 MB`, `FTS5` `14.40 MB`), `Meilisearch CE v1.60.2` `90.2%` Strict Recall@5 (`500` truy vấn độc nhất, `P50 = 7.0 ms`), [docs/plans/m0-u2-poc-d1-report.md](docs/plans/m0-u2-poc-d1-report.md), `81/81` pytest + `10/10` Lua + R3 reviewers PASS + chủ dự án duyệt.
- [x] **Unit `M0-U3` (`R3` PASS + Double-Sealed — `d3a3093`):** Đóng băng đủ 6 nhóm `contracts/` (`uwp-nav-v1` + `7` valid/`9` invalid `.bin`, `navi_core.udl`, `openapi-v1.yaml`, `device_profile.schema.json`, `error_catalog.json` `31` mã lỗi VN, `design-tokens/{tokens.json,build-assets.mjs}`, `CONTRACTS_SHA256.txt`), niêm phong kép vào `.audit/protected_checksums.sha256`, `92/92` pytest + `gate_local --strict` (`9/9`) PASS + chủ dự án duyệt R3.
- [x] **Unit `M0-U4` (`R2` PASS — `2b6ec64`):** Dựng đủ 3 bộ `sim-mock/` (`navi-mock-phone/mock_phone.py`, `navi-mock-core/{SwiftStub,KotlinStub}`, `navi-mock-api/server.py` 9/9 endpoint + `200/442/429/503/401`) và 5 bộ `tests/golden-traces/trace_01..05.jsonl` + `watch_sim.py` + `replay_runner.py` (`30/30` PASS trên 6 profile mẫu), `101/101` pytest + `gate_local --strict` (`9/9`) + R2 reviewers PASS.
- [x] **Unit `M0-U5` (`R2` PASS — `f7acb7e` + `contracts-v1.0.0`):** `scripts/setup_worktrees.ps1` (`118/120L`) + `tests/governance/test_setup_worktrees.py` (`5/5`), kế hoạch `M1` ([docs/roadmap/M1_v1_anchors/](docs/roadmap/M1_v1_anchors/PLAN.md)), 5 `docs/lanes/LANE_*.md`, [docs/plans/m0-wave0-checkpoint.md](docs/plans/m0-wave0-checkpoint.md), gắn tag `contracts-v1.0.0` & tạo 5 worktree thật (`G0-1..G0-6` PASS 100%).
- [x] **Unit `M1-G1.1` (`R2` PASS — `dc5fa48`, đóng `D-006`):** Tạo `.github/workflows/ios-build.yml` (`macos-15`) & `tests/governance/test_ios_build_workflow.py` (`5/5`, tổng `111/111` pytest); Run `50296321908` (`macos-15`: `Xcode 16.4`, `Swift 6.1.2`, `SwiftStub` `arm64-apple-ios17.0-simulator` + `rust-ios-xcframework`) PASS `2/2` job & chuyển `D-006` sang [DEBT_CLOSED.md](docs/history/DEBT_CLOSED.md).
- [x] **Wave 1 Governance & R3 Checkpoint (`d6dedef` + [ADR-006](docs/decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md)):** Đóng `CR-AG5-001` (`gate_watch_safety.py`, Run `50314337114` PASS); chủ dự án duyệt checkpoint `R3` cho `M1-B1` (`d32a2e0`), `M1-C1`/`M1-C2` (`f31d41d`), `M1-W1` (`b0af34c`); giữ đóng băng `contracts-v1.0.0` suốt Wave 1 (`CR-B1-01/02` → `D-009`, bẫy tích hợp Wave 2 → `D-010`).

## 3. Việc Kế tiếp (`M1 / Wave 1` — 6-Lane Song song)
1. **`AG-1..AG-5` (5 worktree song song):** Hoàn tất nốt các unit Wave 1 còn lại (`AG-1`: `M1-B2..B3` đã mở khóa; `AG-2`: `M1-C3..C4`; `AG-5`: `M1-W2..W3`; `AG-3`: chốt `M1-I2` + `M1-I3`; `AG-4`: `M1-A2..A3`) và tuân thủ quy ước [ADR-006](docs/decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md).
2. **`AG-0` (`main`):** Theo dõi `ios-build` (`50315415076`), tiếp nhận `CR` mới, mở hàng đợi merge DAG Wave 1 (`backend → core-rust → watches-v1 → mobile-ios & mobile-android`) khi đủ tiêu chí `M1-G1.2`, và chuẩn bị đợt `contracts-v1.0.1` (`D-009`) + nối `NaviCore.xcframework` thật (`M1-G1.3`).

## 4. Điểm Nghẽn / Rủi ro Phần cứng Đang Theo dõi
- Xem 9 mục đang mở tại [DEBT.md](DEBT.md) (`D-001`..`D-005`, `D-007`..`D-010`) — gồm 4 cổng xác minh thực máy `PoC-H1..H4`, `M2` ETL (`D-007`/`D-008`), đợt `contracts-v1.0.1` (`D-009`), 2 điểm tích hợp `M1-G1.3` (`D-010`), và `D-005` (`M4`); **`D-006` đã đóng** tại [DEBT_CLOSED.md](docs/history/DEBT_CLOSED.md).
- **Luật cắt bớt:** Khi đóng `M0` và mở `M1`, đẩy mục hoàn thành cũ sang [docs/history/SP_LOG.md](docs/history/SP_LOG.md) để luôn giữ file này `≤ 150 dòng`.
