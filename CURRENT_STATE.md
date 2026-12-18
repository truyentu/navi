# CURRENT_STATE.md — Ảnh chụp Trạng thái Dự án `navi2`

**Trạng thái:** `[CURRENT]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 150 dòng`

## 1. Tóm tắt Vị trí Hiện tại
| Thuộc tính | Giá trị hiện tại |
| :--- | :--- |
| **Cột mốc hiện hành** | **`M0 / Wave 0` — Đã chốt `M0-U1` (R3 PASS + Sealed)** → Sẵn sàng chạy **`M0-U2` (PoC-D1 `Valhalla-VN`)** |
| **Đặc tả gốc đã duyệt** | [docs/design-spec-v1.md](docs/design-spec-v1.md) (`v1.2`, `452` dòng — đã đồng bộ 4 Anchor Models) |
| **Trạng thái Git & Worktree** | Đã khởi tạo `git init -b main` + `.gitignore` + `.gitattributes` (chưa tạo 5 `git worktree` — chờ `M0-U5`) |
| **Trạng thái `contracts/`** | Chưa sinh & chưa đóng băng tag `contracts-v1.0.0` (nhiệm vụ `M0-U3`) |
| **Trạng thái `gate_local`** | **ACTIVE & SEALED:** `scripts/gate_local.py --strict --lane=AG-0` PASS (`8/8`), `73/73` pytest PASS, `.audit/protected_checksums.sha256` niêm phong 9 file lõi |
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
- [x] **Unit `M0-U1` (`R3` PASS + Sealed):** `git init -b main`, `.gitignore`, `.gitattributes`, `scripts/{gate_local,gate_checks,gate_watch_safety,lock_rules}.py`, `.github/workflows/ci-gates.yml`, `.audit/protected_checksums.sha256`, `73/73` pytest PASS + R3 `brand-spec-reviewer` & `brand-code-reviewer` PASS.

## 3. Việc Kế tiếp (Đúng Thứ tự Thực thi — Chỉ `AG-0` Tuần tự)
1. **`M0-U2` (`R3` — Kế tiếp):** Chạy **PoC-D1** trên `vietnam-latest.osm.pbf` (`Valhalla-VN` 3.9.2 + 50 tuyến VN khó + cắt 34 gói tỉnh + `Meilisearch CE` 500 truy vấn).
2. **`M0-U3` (`R3`):** Viết & đóng băng **`contracts/`** (`uwp-nav-v1`, `navi_core.udl`, `openapi-v1.yaml`, `device_profile.schema.json`, `error_catalog.json`, `design-tokens/`, `CONTRACTS_SHA256.txt`).
3. **`M0-U4` (`R2`):** Dựng 3 bộ **`sim-mock/`** (`navi-mock-phone`, `navi-mock-core`, `navi-mock-api`) + 5 bộ `tests/golden-traces/`.
4. **`M0-U5` (`R2`):** Viết `scripts/setup_worktrees.ps1`, gắn tag **`contracts-v1.0.0`**, kiểm pass 100% [docs/roadmap/M0_wave0/ACCEPTANCE.md](docs/roadmap/M0_wave0/ACCEPTANCE.md), rồi viết Detailed Plan `M1 / Wave 1` và mở bung 5–6 Antigravity!

## 4. Điểm Nghẽn / Rủi ro Phần cứng Đang Theo dõi
- Xem 6 mục đang mở tại [DEBT.md](DEBT.md) (`D-001`..`D-006`) — chủ yếu là các cổng xác minh thực máy `PoC-H1..H4` và hồ sơ **Huawei Enterprise Developer**.
- **Luật cắt bớt:** Khi chuyển sang `M1`, đẩy mục đã hoàn thành xuống [docs/history/SP_LOG.md](docs/history/SP_LOG.md) để luôn giữ file này `≤ 150 dòng`.
