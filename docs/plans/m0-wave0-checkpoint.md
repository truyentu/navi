# M0 (Wave 0) Checkpoint — Bàn giao Chốt `contracts-v1.0.0` & Mở khóa `M1 / Wave 1`

**Trạng thái:** `[CURRENT — READY FOR OWNER SIGN-OFF U5.4]` • **Cập nhật:** 18/12/2026 • **Chủ quản:** `AG-0` • **Nhánh:** `main` (`HEAD = 2b6ec64` + thay đổi `M0-U5`)

---

## 1. Chuỗi Unit & Commit Đã Hoàn tất trong `M0 / Wave 0`
| Unit | Risk | Commit | Phạm vi Đã Kiểm chứng |
| :---: | :---: | :---: | :--- |
| **`M0-U1`** | `R3` | `d6c25f9` | Git repo, `.gitignore`/`.gitattributes`, `scripts/{gate_local,gate_checks,gate_watch_safety,lock_rules}.py`, CI `.github/workflows/ci-gates.yml`, `.audit/protected_checksums.sha256` (`73/73` pytest PASS + R3 owner seal). |
| **`M0-U2`** | `R3` | `904e991` | **PoC-D1:** `Valhalla-VN 3.9.2` `50/50` tuyến VN (`0` `442`, `0` cao tốc/hầm, `F-01` Cao Bồ – Mai Sơn `120 km/h` bị chặn trực tiếp), 34 gói tỉnh (`L2` trung vị `23.80 MB`, `FTS5` `14.40 MB`), `Meilisearch CE v1.60.2` `90.2%` Strict Recall@5 (`500` truy vấn, `P50 = 7.0 ms`), `10/10` Lua parity, [m0-u2-poc-d1-report.md](m0-u2-poc-d1-report.md). |
| **`M0-U3`** | `R3` | `d3a3093` | Đóng băng **23 file** trong `contracts/` (`uwp-nav-v1` + `7` valid/`9` invalid `.bin`, `navi_core.udl`, `openapi-v1.yaml`, `device_profile.schema.json`, `error_catalog.json` `31` mã lỗi VN, `design-tokens/{tokens.json,build-assets.mjs}`) + `contracts/CONTRACTS_SHA256.txt` niêm phong kép trong `.audit/protected_checksums.sha256`. |
| **`M0-U4`** | `R2` | `2b6ec64` | 3 bộ `sim-mock/` (`navi-mock-phone/mock_phone.py`, `navi-mock-core/{SwiftStub,KotlinStub}`, `navi-mock-api/server.py` 9/9 endpoint + `200/442/429/503/401`) & 5 bộ `tests/golden-traces/trace_01..05.jsonl` + `watch_sim.py` + `replay_runner.py` (`30/30` PASS trên 6 profile mẫu). |
| **`M0-U5`** | `R2` | *(pending commit)* | `scripts/setup_worktrees.ps1` (`118/120L`, `-DryRun` + fail-closed + stale/D-F ref guard) + `tests/governance/test_setup_worktrees.py` (`5/5` PASS), bộ kế hoạch `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`, cập nhật 5 `docs/lanes/LANE_*.md`, `CURRENT_STATE.md`, `docs/00_INDEX.md` và checkpoint này. |

---

## 2. Trạng thái 6 Cổng Nghiệm thu `M0` ([M0 ACCEPTANCE](../roadmap/M0_wave0/ACCEPTANCE.md))
| Mã Cổng | Trạng thái | Bằng chứng Kiểm chứng |
| :---: | :---: | :--- |
| **`G0-1`** | **PASS** | `pytest tests/governance/ -v` (`78/78` PASS gồm 73 gate tests + 5 `setup_worktrees.ps1` tests) & `python scripts/gate_local.py --strict --lane=AG-0` (`9/9` PASS, `0` violations). |
| **`G0-2`** | **PASS** | `python scripts/gate_local.py --strict --check-hygiene` PASS (`0` file rác root, mọi file code/doc trong trần `modules.json`, DAG `M01..M15` có `0` chu trình). |
| **`G0-3`** | **PASS** *(có ngoại lệ `D-007`/`D-008` đã duyệt)* | `python scripts/poc_d1/run_poc_d1.py --verify` (`8/8` PASS, đối chiếu SHA-256 `vn_pbf_tools.py` & `m0-u2-poc-d1-report.md`) + `tests/poc_d1/test_poc_d1_logic.py` (`8/8` PASS). |
| **`G0-4`** | **PASS** | `pytest tests/contracts/ -v` (`11/11` PASS) & `python scripts/lock_rules.py --verify-contracts` & `--verify` (`23` file khớp 100% SHA-256). |
| **`G0-5`** | **PASS** | `pytest tests/golden-traces/ -v` (`9/9` PASS) & `python tests/golden-traces/replay_runner.py --all` (`30/30` PASS, `0` skipped). |
| **`G0-6`** | **READY FOR `U5.4`** | `pwsh -NoProfile -File scripts/setup_worktrees.ps1 -DryRun` PASS (`0` mutations), kế hoạch `M1` & 5 Lane Briefs hoàn tất; **chờ chủ dự án duyệt thực thi `U5.4`** (commit, gắn tag `contracts-v1.0.0`, tạo 5 worktree thật & push `origin`). |

---

## 3. Khoảng trống & Nợ Kỹ thuật Đang Mở (Chuyển tiếp sang `M1`–`M4`)
- Xem đầy đủ 8 mục `D-001..D-008` tại [DEBT.md](../../DEBT.md):
  - **Mục phải đóng trong `M1`:** `D-001` (`PoC-H1` Xiaomi Band 9 / 9 Pro + Global QuickApp + Non-Root Android `authKey`), `D-002` (`PoC-H2` Huawei Watch Fit 5 + Huawei Enterprise Developer), `D-006` (CI `.github/workflows/ios-build.yml` trên `macos-15`).
  - **Mục chuyển `M2`/`M3`/`M4`:** `D-007`/`D-008` (`M2` ETL `Planetiler` + Geofabrik `admin_level=2 VN` + Overture Places), `D-003`/`D-004` (`M3` `PoC-H3/H4` Amazfit & Garmin), `D-005` (`M4` CMake `valhalla-mobile`).

---

## 4. Trình tự Chốt `U5.4` & Mở Khóa 6-Lane Wave 1 (Chỉ chạy sau khi Chủ dự án Duyệt)
```powershell
# 1. Commit M0-U5 & xác nhận gate_local --strict lần cuối
git add scripts/setup_worktrees.ps1 tests/governance/test_setup_worktrees.py `
  docs/roadmap/M1_v1_anchors/ docs/lanes/ docs/roadmap/M0_wave0/TASKS.md `
  docs/00_INDEX.md docs/plans/m0-wave0-checkpoint.md CURRENT_STATE.md
git commit -m "chore(m0): add worktree bootstrap script, M1 plans and Wave 0 checkpoint"
python scripts/gate_local.py --strict --lane=AG-0

# 2. Gắn tag đóng băng hợp đồng v1.0.0
git tag -a contracts-v1.0.0 -m "Freeze contracts v1.0.0 and close M0 Wave 0"

# 3. Sinh 5 thư mục worktree song song + seed 5 shared_status/LANE_*.md
pwsh -NoProfile -File scripts/setup_worktrees.ps1
git worktree list

# 4. Đẩy nhánh main và đúng tag contracts-v1.0.0 lên origin
git push origin main contracts-v1.0.0
```
*(Ghi chú: Không chỉnh sửa `docs/roadmap/M0_wave0/ACCEPTANCE.md` vì file đang được niêm phong SHA-256 trong `.audit/protected_checksums.sha256`; chỉ re-seal nếu chủ dự án yêu cầu ghi chữ ký trực tiếp vào file đó.)*
