# CURRENT_STATE.md — Ảnh chụp Trạng thái Dự án `navi2`

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 150 dòng`

## 1. Tóm tắt Vị trí Hiện tại
| Thuộc tính | Giá trị hiện tại |
| :--- | :--- |
| **Cột mốc hiện hành** | **`M0 / Wave 0` — Hoàn tất `M0-U1..M0-U4` & `M0-U5 (U5.1..U5.3)`** → Chờ chủ dự án xác nhận chốt **`U5.4` (commit `M0-U5`, gắn tag `contracts-v1.0.0`, chạy `setup_worktrees.ps1` thật & push `origin`)** |
| **Đặc tả gốc đã duyệt** | [docs/design-spec-v1.md](docs/design-spec-v1.md) (`v1.2`, `452` dòng — đã đồng bộ 4 Anchor Models) |
| **Trạng thái Git & Worktree** | Nhánh `main` (`HEAD = 2b6ec64`, ahead `origin/main` 2 commits + thay đổi `M0-U5`); `setup_worktrees.ps1 -DryRun` đã xác minh 5 worktree `../wt-{backend,core,ios,android,watches}` (chưa tạo thư mục thật chờ duyệt) |
| **Trạng thái `contracts/`** | **SEALED & DOUBLE-LOCKED:** `contracts/CONTRACTS_SHA256.txt` (`23` files, commit `d3a3093`) đã niêm phong kép trong `.audit/protected_checksums.sha256` (sẵn sàng gắn tag `contracts-v1.0.0` tại `U5.4`) |
| **Trạng thái `gate_local`** | **ACTIVE & SEALED:** `gate_local.py --strict --lane=AG-0` PASS (`9/9`), `106/106` pytest PASS, `replay_runner.py --all` PASS (`30/30`), `lock_rules.py --verify` & `--verify-contracts` PASS |
| **Kế hoạch Sóng Kế tiếp** | **`M1 / Wave 1–2` READY:** [docs/roadmap/M1_v1_anchors/PLAN.md](docs/roadmap/M1_v1_anchors/PLAN.md) + `TASKS.md` + `ACCEPTANCE.md` & 5 [docs/lanes/LANE_*.md](docs/lanes/LANE_BACKEND.md) đã điền đủ task Wave 1 |
| **Chiến lược 4 Anchor Model** | **Đợt 1 (`v1.0`):** `Band 9` + `Band 9 Pro` (Xiaomi) & `Watch Fit 5` (Huawei) • **Đợt 2 (`v1.1`):** `Bip 6` (Amazfit) & `Forerunner 165` (Garmin) |

## 2. Đã Hoàn thành (Đã Kiểm chứng)
- [x] **Nghiên cứu 4 trụ cột, Watch UI Mockup v2 (`2.200` tổ hợp, `0` lỗi) & Master Design Spec `v1.2`** (chi tiết lưu tại [docs/history/SP_LOG.md](docs/history/SP_LOG.md)).
- [x] **Nhịp 1 — Khung Governance, Roadmap & Plan `M0`:** `AGENTS.md`, `docs/00_INDEX.md`, `docs/structure/{modules.json,module-layout.md,boundary-walkthroughs.md}`, `docs/decisions/ADR-001..005`, `docs/roadmap/MASTER_ROADMAP.md`, `docs/lanes/LANE_*.md`, `docs/roadmap/M0_wave0/{PLAN,TASKS,ACCEPTANCE}.md`.
- [x] **Unit `M0-U1` (`R3` PASS + Sealed — `d6c25f9`):** `git init -b main`, `.gitignore`, `.gitattributes`, `scripts/{gate_local,gate_checks,gate_watch_safety,lock_rules}.py`, `.github/workflows/ci-gates.yml`, `.audit/protected_checksums.sha256`, `73/73` pytest PASS + R3 reviewers PASS.
- [x] **Unit `M0-U2` (`R3` PASS — `904e991`, PoC-D1):** `Valhalla-VN 3.9.2` đạt `50/50` tuyến (`0` lỗi `442`, `0` cao tốc/hầm/vành đai trên cao, `costing: motorcycle` thuần, `F-01` Cao Bồ – Mai Sơn `120 km/h` bị chặn trực tiếp), 34 gói tỉnh (`L2` trung vị `23.80 MB`, `FTS5` `14.40 MB`), `Meilisearch CE v1.60.2` `90.2%` Strict Recall@5 (`500` truy vấn độc nhất, `P50 = 7.0 ms`), [docs/plans/m0-u2-poc-d1-report.md](docs/plans/m0-u2-poc-d1-report.md), `81/81` pytest + `10/10` Lua + R3 reviewers PASS + chủ dự án duyệt.
- [x] **Unit `M0-U3` (`R3` PASS + Double-Sealed — `d3a3093`):** Đóng băng đủ 6 nhóm `contracts/` (`uwp-nav-v1` + `7` valid/`9` invalid `.bin`, `navi_core.udl`, `openapi-v1.yaml`, `device_profile.schema.json`, `error_catalog.json` `31` mã lỗi VN, `design-tokens/{tokens.json,build-assets.mjs}`, `CONTRACTS_SHA256.txt`), niêm phong kép vào `.audit/protected_checksums.sha256`, `92/92` pytest + `gate_local --strict` (`9/9`) PASS + chủ dự án duyệt R3.
- [x] **Unit `M0-U4` (`R2` PASS — `2b6ec64`):** Dựng đủ 3 bộ `sim-mock/` (`navi-mock-phone/mock_phone.py`, `navi-mock-core/{SwiftStub,KotlinStub}`, `navi-mock-api/server.py` 9/9 endpoint + `200/442/429/503/401`) và 5 bộ `tests/golden-traces/trace_01..05.jsonl` + `watch_sim.py` + `replay_runner.py` (`30/30` PASS trên 6 profile mẫu), `101/101` pytest + `gate_local --strict` (`9/9`) + R2 reviewers PASS.
- [x] **Unit `M0-U5 (U5.1..U5.3)` (`R2` — Chờ xác nhận `U5.4`):** Viết `scripts/setup_worktrees.ps1` (`118/120L`, hỗ trợ `-DryRun` + fail-closed + stale/D-F guard) & `tests/governance/test_setup_worktrees.py` (`5/5` PASS); lập bộ Kế hoạch Chi tiết `M1` ([docs/roadmap/M1_v1_anchors/](docs/roadmap/M1_v1_anchors/PLAN.md)), điền danh sách Task Wave 1 vào 5 file `docs/lanes/LANE_*.md` (`≤ 120L`), ghi [docs/plans/m0-wave0-checkpoint.md](docs/plans/m0-wave0-checkpoint.md).

## 3. Việc Kế tiếp (Chờ Duyệt Đóng Mốc `M0` → Mở Khóa Wave 1 `M1`)
1. **Chủ dự án xác nhận `U5.4`:** Commit `M0-U5` → `git tag -a contracts-v1.0.0 -m "Freeze contracts v1.0.0 and close M0 Wave 0"` → chạy `pwsh -NoProfile -File scripts/setup_worktrees.ps1` tạo 5 worktree `../wt-{backend,core,ios,android,watches}` + seed 5 `shared_status/LANE_*.md` → `git push origin main contracts-v1.0.0`.
2. **Mở bung 5–6 Antigravity song song cho `M1 / Wave 1`:** Mở 5 cửa sổ tương ứng `../wt-{backend,core,ios,android,watches}` theo quy chế `AGENTS.md` → `docs/lanes/LANE_<X>.md` → `contracts/`.

## 4. Điểm Nghẽn / Rủi ro Phần cứng Đang Theo dõi
- Xem 8 mục đang mở tại [DEBT.md](DEBT.md) (`D-001`..`D-008`) — gồm 4 cổng xác minh thực máy `PoC-H1..H4`, CI iOS `macos-15` (`D-006`), và 2 hạng mục `M2` ETL (`D-007` `Planetiler` + Geofabrik `admin_level=2 VN`; `D-008` Overture Places + phường/xã).
- **Luật cắt bớt:** Khi đóng `M0` và mở `M1`, đẩy mục hoàn thành cũ sang [docs/history/SP_LOG.md](docs/history/SP_LOG.md) để luôn giữ file này `≤ 150 dòng`.
