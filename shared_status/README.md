# shared_status/README.md — Quy cách Báo cáo Sóng & Đề xuất Đổi Hợp đồng (`CR`)

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Trần cứng:** Mỗi file `LANE_*.md` **`≤ 100 dòng`** (`HARD FAIL` trong `gate_local --strict`).

## Quy tắc
- Mỗi worker (`AG-1..AG-5`) **chỉ ghi đúng 1 file của mình** (`LANE_BACKEND.md`, `LANE_CORE.md`, `LANE_IOS.md`, `LANE_ANDROID.md`, `LANE_WATCHES.md`) để bảo đảm **0 Merge Conflict**.
- Tuyệt đối không ghi trực tiếp vào `CURRENT_STATE.md`, `DEBT.md` hay `contracts/` — chỉ `AG-0` đọc 5 file này vào cuối sóng để tổng hợp.

## Mẫu Chuẩn cho `shared_status/LANE_<X>.md` (`≤ 100 dòng`)
```markdown
# LANE_<X> Status — Wave <N> (Updated: YYYY-MM-DD)
- **Branch / Head:** `lane/<x>` @ `<short-sha>`
- **Gate Result:** `python scripts/gate_local.py --strict --lane=<X>` → PASS / FAIL
- **Completed Units:** `- [x] <Unit ID>: <1-line summary + test evidence>`
- **In Progress / Blockers:** `- [ ] <Unit ID>: <blocker>`
- **Contract Change Requests (`CR`):** *(Ghi "None" nếu không có; nếu có: nêu rõ file `contracts/*`, trường đề xuất, lý do)*
- **Out-of-Scope Debt Spotted:** *(Ghi 1 dòng để AG-0 đưa vào `DEBT.md`, KHÔNG tự sửa ngoài phạm vi!)*
```
