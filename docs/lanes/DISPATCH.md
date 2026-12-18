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

### `AG-1` (`lane/backend` @ `50b0011` — **HOÀN TẤT `3/3` WAVE 1, MỞ PR NÚT #1 DAG**)
- **R3 Sign-Off & CR:** Chủ dự án **ĐÃ DUYỆT `M1-B1` (`R3`)**; `CR-B1-01/02` và `CR-B3-01` đã ghi nhận vào `ADR-006` & `DEBT.md` (`D-009`).
- **Hành động ngay:** `git fetch origin main && git rebase origin/main`, chạy lại `pytest backend/tests/ -v` + `python scripts/gate_local.py --strict --lane=AG-1`, cập nhật dòng `M1-B1` trong `LANE_BACKEND.md` (đã duyệt R3) và **mở PR Wave 1 vào `main`** để `AG-0` merge **Nút #1 của hàng đợi DAG**!

### `AG-2` (`lane/core-rust` @ `a9a1995` — Xong `3/4`: `M1-C1..C3`, còn `M1-C4`)
- **R3 Sign-Off:** `M1-C1` & `M1-C2` **ĐÃ DUYỆT R3**; **`M1-C3` (`map-packer` + `ble-v2-cleanroom`) đã PASS kiểm toán kỹ thuật `AG-0`** (`0` Blocker/Major, chờ chữ ký duyệt R3 cuối của chủ dự án).
- **Hành động ngay:** Hoàn tất **`M1-C4` (`R2`)** (`uniffi-sdk-producer` khớp 100% `navi_core.udl` + `core-rust/scripts/package_sdk.py` + `core-rust/CORE_SDK_SHA256.txt`), rebase `origin/main` (sau khi Nút #1 `backend` merge hoặc trên `origin/main` hiện tại), PASS `cargo test --workspace -j 4` + `cargo deny check licenses` + `gate_local --strict --lane=AG-2` và mở PR **Nút #2 DAG**.

### `AG-5` (`lane/watches-v1` @ `ec59b03` — Xong `2/3`: `M1-W1..W2`, còn `M1-W3`)
- **Trạng thái:** `M1-W1` **ĐÃ DUYỆT R3**; `M1-W2` (`huawei-shared-core` Zero-SDK + ES5.1 `acorn`) **PASS** (`50321513040`).
- **Hành động ngay:** Hoàn tất **`M1-W3` (`R3`)** (`watches/huawei-lite-js/` Anchor `Watch Fit 5` `408*480` + khung `466*466`), cập nhật đầy đủ `watches/WATCH_ARTIFACTS_SHA256.txt`, ghi rõ quy ước framing `vela_bridge.js` (`D-010`), PASS `gate_local --strict --lane=AG-5` + R3 review, rebase `origin/main` & mở PR **Nút #3 DAG**.

### `AG-3` (`lane/mobile-ios` @ `503f92b` — Xong `2/3`: `M1-I1..I2`, còn `M1-I3`)
- **Trạng thái:** `M1-I2` đã **XANH `macos-15` Run `50320536857` (`31/31` XCTest PASS)** + R2 PASS/GO!
- **Hành động ngay (`M1-I3` `R3` + khóa `D-010`):**
  1. Thay `deviceProfileJson` rút gọn trong `NaviApp.swift` bằng full JSON 11 trường khớp `profiles/xiaomi/band9.json` & đồng bộ `weakGnssAccuracyThresholdM = 30.0`.
  2. Triển khai 2 adapter tách rời `adapters/xiaomi-ios-blev2/` & `adapters/huawei-wearengine-ios/` (khớp framing `@system.interconnect` với `AG-5`), rebase `origin/main`, PASS `macos-15` `ios-build.yml` + `gate_local --strict --lane=AG-3` & mở PR **Nút #4a DAG**.

### `AG-4` (`lane/mobile-android` @ `7fcc016` — Xong `2/3`: `M1-A1..A2`, còn `M1-A3`)
- **Trạng thái:** `M1-A2` (`R2`, FGS 3DMA, Zalo/GMaps, OEM Wizard, WatchDashboard, RideJournal) **PASS** (`40/40` playStore + `37/37` directAppGallery, CI `50321345367`).
- **Hành động ngay (`M1-A3` `R3` + khóa `D-010`):**
  1. Thay `DEFAULT_PROFILE_JSON` rút gọn trong `NaviCoreGateway.kt` bằng full JSON 11 trường khớp `profiles/xiaomi/band9.json`.
  2. Triển khai 2 adapter tách rời `adapters/xiaomi-android-xms/` & `adapters/huawei-wearengine-android/` (khớp framing `@system.interconnect` với `AG-5`), rebase `origin/main`, PASS Gradle unit/assemble 2 flavor + `gate_local --strict --lane=AG-4` & mở PR **Nút #4b DAG**.
