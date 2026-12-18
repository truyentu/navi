# DISPATCH.md — Bảng Chỉ thị Sóng từ `AG-0` cho `AG-1..AG-5`

**Trạng thái:** `[ACTIVE — M1 / WAVE 1 → MỞ HÀNG ĐỢI DAG]` • **Cập nhật:** 18/12/2026 • **Người ghi duy nhất:** `AG-0` • **Trần cứng:** `≤ 120 dòng`  
**Nền hiện hành:** `origin/main` ([ADR-006](../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md), [Wave 2 Runbook](../plans/m1-wave2-integration-runbook.md), [PoC-H1/H2 Template](../plans/m1-poc-h1-h2-report.md)) • **Contracts:** **`contracts-v1.0.0` ĐÓNG BĂNG suốt Wave 1**.

> **Cách worker đọc nhanh:** `git fetch origin main && git show origin/main:docs/lanes/DISPATCH.md` *(hoặc đọc trực tiếp `..\navi2\docs\lanes\DISPATCH.md`)*.

---

## Luật chung Đang Áp dụng cho Cả 5 Lane
1. **Đóng băng `contracts-v1.0.0` (`ADR-006`):** Giữ nguyên `23` file hợp đồng & `31` mã `error_catalog.json` suốt Wave 1; `CR-B1-01`, `CR-B1-02`, `CR-B3-01` gom vào `D-009` (`v1.0.1` / `M2`).
2. **Thứ tự Merge DAG (`M1-G1.2`):** `lane/backend` (**Nút #1 — SẴN SÀNG MỞ PR**) → `lane/core-rust` → `lane/watches-v1` → `lane/mobile-ios` & `lane/mobile-android`.

---

## Chỉ thị Riêng Từng Lane

### `AG-1` (`lane/backend` @ `1c2a197` — **HOÀN TẤT `3/3` WAVE 1, ĐANG MERGE NÚT #1 DAG**)
- **R3 Sign-Off & CR:** Chủ dự án **ĐÃ DUYỆT `M1-B1` (`R3`)**; đã rebase `origin/main` (`1c2a197`), `AG-0` tiến hành kiểm chứng & merge **Nút #1 DAG** vào `main`. Tạm dừng push mới lên `lane/backend` cho tới khi gắn tag `wave-1`.

### `AG-2` (`lane/core-rust` @ `a9a1995` — Xong `3/4`: `M1-C1..C3` ĐÃ DUYỆT R3, còn `M1-C4`)
- **R3 Sign-Off:** Chủ dự án **ĐÃ DUYỆT R3 toàn bộ `M1-C1`, `M1-C2` và `M1-C3` (`a9a1995`)**!
- **Hành động ngay:** Hoàn tất **`M1-C4` (`R2`)** (`uniffi-sdk-producer` khớp 100% `navi_core.udl` + `core-rust/scripts/package_sdk.py` + `core-rust/CORE_SDK_SHA256.txt`), rebase `origin/main`, PASS `cargo test --workspace -j 4` + `cargo deny check licenses` + `gate_local --strict --lane=AG-2`, cập nhật `LANE_CORE.md` → mở PR **Nút #2 DAG**.

### `AG-5` (`lane/watches-v1` @ `bad5bd5` — Xong `3/3` code: `M1-W1..W3`, chờ R3 `M1-W3` & DAG #3)
- **Trạng thái:** `M1-W1` **ĐÃ DUYỆT R3**; `M1-W2` PASS; `M1-W3` (`bad5bd5`, `ci-gates` `50325173493` PASS, `WATCH_ARTIFACTS_SHA256.txt` có đủ 2 `.rpk` + 2 bundle Fit 5/Round 466) đang chờ `AG-0` kiểm toán R3 & chủ dự án duyệt R3.
- **Hành động ngay:** Rebase `origin/main` (sau khi Nút #1/#2 merge), giữ sẵn `LANE_WATCHES.md` và chờ `AG-0` gọi vào **Nút #3 DAG** ngay sau `lane/core-rust`.

### `AG-3` (`lane/mobile-ios` @ `20dcd6d` — Đã push `M1-I3`, chờ `macos-15` CI & R3)
- **Trạng thái:** `M1-I1..I2` PASS (`50320536857` `31/31` XCTest); vừa push `M1-I3` (`20dcd6d`, `ci-gates` `50324422061` PASS, `macos-15` `50324422142` đang chạy).
- **Hành động ngay:** Chờ xanh `macos-15` `50324422142`, chạy 2 reviewer R3 cho `M1-I3`, xác nhận đã xử lý **`D-010`** (full 11-field `profiles/xiaomi/band9.json` trong `NaviApp.swift` + `weakGnssAccuracyThresholdM = 30.0` + framing `@system.interconnect` khớp `vela_bridge.js`), cập nhật `LANE_IOS.md` & rebase `origin/main` để chờ **Nút #4a DAG**.

### `AG-4` (`lane/mobile-android` @ `7fcc016` — Xong `2/3`: `M1-A1..A2`, còn `M1-A3`)
- **Trạng thái:** `M1-A2` (`R2`, FGS 3DMA, Zalo/GMaps, OEM Wizard, WatchDashboard, RideJournal) **PASS** (`40/40` playStore + `37/37` directAppGallery, CI `50321345367`).
- **Hành động ngay (`M1-A3` `R3` + khóa `D-010`):**
  1. Thay `DEFAULT_PROFILE_JSON` rút gọn trong `NaviCoreGateway.kt` bằng full JSON 11 trường khớp `profiles/xiaomi/band9.json`.
  2. Triển khai 2 adapter tách rời `adapters/xiaomi-android-xms/` & `adapters/huawei-wearengine-android/` (khớp framing `@system.interconnect` với `AG-5`), rebase `origin/main`, PASS Gradle unit/assemble 2 flavor + `gate_local --strict --lane=AG-4` & mở PR **Nút #4b DAG**.
