# M0 (Wave 0) — Tiêu chí Nghiệm thu Cứng (`ACCEPTANCE.md`)

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Quy tắc:** **FAIL-CLOSED** — chỉ được phép gắn tag `contracts-v1.0.0` và mở bung 5–6 Antigravity chạy song song ở Wave 1 (`M1`) khi **100% cổng dưới đây đạt PASS** với bằng chứng lệnh chạy thật.

---

## Bảng Cổng Nghiệm thu Mốc `M0` (`Hard Exit Gates`)

| Mã Cổng | Hạng mục | Lệnh Kiểm chứng Chính xác | Tiêu chí PASS Bắt buộc (0 ngoại lệ) |
| :---: | :--- | :--- | :--- |
| **`G0-1`** | **Cổng Fail-Closed & 4 Isolation Gates** | `pytest tests/governance/test_gate_local.py -v` && `python scripts/gate_local.py --strict --lane=AG-0` | • 100% test phủ cả 6 nhóm lỗi (trần dòng, vượt `Write Scope`, import chéo, token cấm Watch, chuỗi cấm Store, sửa SHA-256 niêm phong) đều bắt được.<br>• `gate_local.py --strict` trả mã thoát `0`, `0` skipped, `.audit/protected_checksums.sha256` khớp 100%. |
| **`G0-2`** | **Chống God-File, God-Doc & Root Hygiene** | `python scripts/gate_local.py --strict --check-hygiene` | • `0` file rác/log/binary ở thư mục gốc ngoài `debug_output/`.<br>• `AGENTS.md ≤ 60L`, `CURRENT_STATE.md ≤ 150L`, `DEBT.md ≤ 150L`, mọi `docs/lanes/*.md ≤ 120L`, mọi `M0_wave0/*.md ≤ 250L`, mọi script/test tuân thủ trần dòng.<br>• `docs/structure/modules.json` hợp lệ JSON và DAG `M01..M15` có `0` chu trình. |
| **`G0-3`** | **PoC-D1 Định tuyến Xe máy VN & Tìm kiếm** | `python scripts/poc_d1/run_poc_d1.py --verify` | • **50/50 tuyến khó VN** (gồm `Cầu Tự Phú → Ngô Quyền`, `189/11 Hoàng Cầm`, `Phan Văn Chương`, `QL.4D Lào Cai`, `Hải Dương`): **`0` lỗi `442`**, **`0` tuyến lọt cao tốc**, Thẻ #1 không zig-zag chậm hơn tuyến thay thế.<br>• Báo cáo `docs/plans/m0-u2-poc-d1-report.md` ghi đủ dung lượng đo thật của 34 gói tỉnh (`15–45 MB`) và Recall@5 trên 500 truy vấn `Meilisearch CE` (gồm `94 Nguyễn Văn Kỉnh` & 63→34 tỉnh). |
| **`G0-4`** | **Đóng băng `contracts/` (`contracts-v1.0.0`)** | `pytest tests/contracts/test_uwp_fixtures.py -v` && `python scripts/lock_rules.py --verify-contracts` | • Đủ 6 nhóm hợp đồng (`uwp-nav-v1`, `uniffi`, `api`, `profiles`, `errors`, `design-tokens`), mỗi file `≤ 180L`, `0` phụ thuộc code runtime.<br>• Golden & negative binary fixtures cho `0x01..0x06` (`0x02 ≤ 64B` có `zone_flags`, `0x06 ≤ 56B`) PASS 100%; `100%` mã lỗi trong `error_catalog.json` có bản dịch tiếng Việt + hướng dẫn hành động.<br>• `contracts/CONTRACTS_SHA256.txt` khớp toàn bộ file và đã được chủ dự án duyệt. |
| **`G0-5`** | **3 Bộ `sim-mock/` & 5 Golden Traces** | `pytest tests/golden-traces/test_sim_mock_and_replay.py -v` | • `navi-mock-phone`, `navi-mock-core` (Swift & Kotlin stubs) và `navi-mock-api` chạy độc lập khớp `contracts/`.<br>• 5 bộ Golden Traces (`trace_01..05`) replay xanh 100% trên Virtual Watch Simulators (gồm lọc Zalo gọi đi vs gọi đến, GMaps Glanceable Preview & 8h Idle Silence). |
| **`G0-6`** | **Sẵn sàng 6-Lane Parallel Worktree & `M1` Plan** | `git tag -l contracts-v1.0.0` && `git worktree list` | • Tag `contracts-v1.0.0` tồn tại trên commit sạch đã pass CI.<br>• Đủ 6 thư mục worktree (`main` + 5 `../wt-*`) trên 5 nhánh `lane/*` tách biệt, đã seed 5 file `shared_status/LANE_*.md` (`≤ 100L`).<br>• Bộ `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md` và 5 `docs/lanes/LANE_*.md` đã điền đủ task Wave 1, sẵn sàng mở 5–6 Antigravity song song. |

---

## Chữ ký Duyệt Đóng Mốc (`Sign-Off`)
- [ ] `AG-0` xác nhận toàn bộ `G0-1..G0-6` PASS + đã hoàn tất soát chéo read-only (`brand-spec-reviewer` & `brand-code-reviewer`) cho mọi unit `R2/R3`.
- [ ] Chủ dự án duyệt kết quả **PoC-D1** & **đóng băng `contracts-v1.0.0`** để mở khóa Wave 1 (`M1`).
