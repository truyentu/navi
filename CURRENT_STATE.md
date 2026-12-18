# CURRENT_STATE.md — Ảnh chụp Trạng thái Dự án `navi2`

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 150 dòng`

## 1. Tóm tắt Vị trí Hiện tại
| Thuộc tính | Giá trị hiện tại |
| :--- | :--- |
| **Cột mốc hiện hành** | **`M0 / Wave 0` — Đã chốt `M0-U1..M0-U4` (`sim-mock/` & `golden-traces/` R2 PASS)** → Sẵn sàng chạy **`M0-U5` (`setup_worktrees.ps1`, tag `contracts-v1.0.0`, Plan `M1`)** |
| **Đặc tả gốc đã duyệt** | [docs/design-spec-v1.md](docs/design-spec-v1.md) (`v1.2`, `452` dòng — đã đồng bộ 4 Anchor Models) |
| **Trạng thái Git & Worktree** | Nhánh `main` (chưa push `M0-U3`/`M0-U4`, chưa tạo 5 `git worktree` — chờ `M0-U5`) |
| **Trạng thái `contracts/`** | **SEALED & DOUBLE-LOCKED:** `contracts/CONTRACTS_SHA256.txt` (`23` files, commit `d3a3093`) đã niêm phong kép trong `.audit/protected_checksums.sha256` (gắn tag `contracts-v1.0.0` tại `M0-U5`) |
| **Trạng thái `gate_local`** | **ACTIVE & SEALED:** `gate_local.py --strict --lane=AG-0` PASS (`9/9`), `101/101` pytest PASS, `replay_runner.py --all` PASS (`30/30`), `lock_rules.py --verify` & `--verify-contracts` PASS |
| **Chiến lược 4 Anchor Model** | **Đợt 1 (`v1.0`):** `Band 9` + `Band 9 Pro` (Xiaomi) & `Watch Fit 5` (Huawei) • **Đợt 2 (`v1.1`):** `Bip 6` (Amazfit) & `Forerunner 165` (Garmin) |

## 2. Đã Hoàn thành (Đã Kiểm chứng)
- [x] **Nghiên cứu 4 trụ cột chuyên sâu:**
  - [docs/research-vietnam-navigation-core-best-suite.md](docs/research-vietnam-navigation-core-best-suite.md) (`466L`)
  - [docs/research-rtos-watch-protocols.md](docs/research-rtos-watch-protocols.md) (`455L`)
  - [docs/research-vn-market-and-responsive-watch-ui.md](docs/research-vn-market-and-responsive-watch-ui.md) (`303L`)
  - [docs/research-anchor-models-porting-strategy.md](docs/research-anchor-models-porting-strategy.md) (`361L`)
- [x] **Watch UI Mockup v2:** Pass ma trận tự động `2.200` tổ hợp (`11` máy × `10` kịch bản × `5` style × `4` góc xoay; `0` lỗi).
- [x] **Master Design Spec `v1.2`:** Giải quyết `54/54` lỗi & yêu cầu thị trường VN, đồng bộ `37/37` liên kết nội bộ (`0` lỗi).
- [x] **Nhịp 1 — Khung Governance, Roadmap & Plan `M0`:** `AGENTS.md`, `docs/00_INDEX.md`, `docs/structure/{modules.json,module-layout.md,boundary-walkthroughs.md}`, `docs/decisions/ADR-001..005`, `docs/roadmap/MASTER_ROADMAP.md`, `docs/lanes/LANE_*.md`, `docs/roadmap/M0_wave0/{PLAN,TASKS,ACCEPTANCE}.md`.
- [x] **Unit `M0-U1` (`R3` PASS + Sealed — `d6c25f9`):** `git init -b main`, `.gitignore`, `.gitattributes`, `scripts/{gate_local,gate_checks,gate_watch_safety,lock_rules}.py`, `.github/workflows/ci-gates.yml`, `.audit/protected_checksums.sha256`, `73/73` pytest PASS + R3 reviewers PASS.
- [x] **Unit `M0-U2` (`R3` PASS — PoC-D1):** `Valhalla-VN 3.9.2` đạt `50/50` tuyến (`0` lỗi `442`, `0` cao tốc/hầm/vành đai trên cao, `costing: motorcycle` thuần, `F-01` Cao Bồ – Mai Sơn `120 km/h` bị chặn trực tiếp), 34 gói tỉnh (`L2` trung vị `23.80 MB`, `FTS5` `14.40 MB`), `Meilisearch CE v1.60.2` `90.2%` Strict Recall@5 (`500` truy vấn độc nhất, `P50 = 7.0 ms`), [docs/plans/m0-u2-poc-d1-report.md](docs/plans/m0-u2-poc-d1-report.md), `81/81` pytest + `10/10` Lua + R3 reviewers PASS + chủ dự án duyệt.
- [x] **Unit `M0-U3` (`R3` PASS + Double-Sealed — `d3a3093`):** Đóng băng đủ 6 nhóm `contracts/` (`uwp-nav-v1` + `7` valid/`9` invalid `.bin`, `navi_core.udl`, `openapi-v1.yaml`, `device_profile.schema.json`, `error_catalog.json` `31` mã lỗi VN, `design-tokens/{tokens.json,build-assets.mjs}`, `CONTRACTS_SHA256.txt`), niêm phong kép vào `.audit/protected_checksums.sha256`, `92/92` pytest + `gate_local --strict` (`9/9`) PASS + chủ dự án duyệt R3.
- [x] **Unit `M0-U4` (`R2` PASS):** Dựng đủ 3 bộ `sim-mock/` (`navi-mock-phone/mock_phone.py`, `navi-mock-core/{SwiftStub,KotlinStub}`, `navi-mock-api/server.py` 9/9 endpoint + `200/442/429/503/401`) và 5 bộ `tests/golden-traces/trace_01..05.jsonl` + `watch_sim.py` + `replay_runner.py` (`30/30` PASS trên 6 profile mẫu: Band 9, Band 9 Pro, Fit 5, GT 5, Bip 6, FR 165), `101/101` pytest + `gate_local --strict` (`9/9`) + R2 dual reviewers Vòng 2 PASS.

## 3. Việc Kế tiếp (Đúng Thứ tự Thực thi — Chỉ `AG-0` Tuần tự)
1. **`M0-U5` (`R2` — Kế tiếp):** Viết `scripts/setup_worktrees.ps1`, kiểm đạt 100% [docs/roadmap/M0_wave0/ACCEPTANCE.md](docs/roadmap/M0_wave0/ACCEPTANCE.md), gắn tag **`contracts-v1.0.0`**, lập Detailed Plan `M1 / Wave 1` (`docs/roadmap/M1_v1_anchors/` + cập nhật 5 `docs/lanes/LANE_*.md`), rồi mở bung 5–6 Antigravity!

## 4. Điểm Nghẽn / Rủi ro Phần cứng Đang Theo dõi
- Xem 8 mục đang mở tại [DEBT.md](DEBT.md) (`D-001`..`D-008`) — gồm 4 cổng xác minh thực máy `PoC-H1..H4`, hồ sơ Huawei Enterprise, và 2 hạng mục `M2` ETL (`D-007` `Planetiler` + Geofabrik `admin_level=2 VN`; `D-008` Overture Places + phường/xã).
- **Luật cắt bớt:** Khi chuyển sang `M1`, đẩy mục đã hoàn thành xuống [docs/history/SP_LOG.md](docs/history/SP_LOG.md) để luôn giữ file này `≤ 150 dòng`.
