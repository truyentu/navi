# LANE_WATCHES (`AG-5`) — Ứng dụng Đồng hồ RTOS `v1.0` (Xiaomi Vela & Huawei Lite)

**Trạng thái:** `[READY AFTER M0]` • **Worktree:** `../wt-watches/` • **Nhánh:** `lane/watches-v1` *(tùy chọn tách `5A Xiaomi` + `5B Huawei`)* • **Modules:** `M12`, `M13`, `M15` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `watches/xiaomi-vela/**`, `watches/huawei-shared-core/**`, `watches/huawei-lite-js/**`, `watches/WATCH_ARTIFACTS_SHA256.txt`, `shared_status/LANE_WATCHES.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/uwp-nav-v1/**`, `contracts/design-tokens/**`, `sim-mock/navi-mock-phone/**`, `docs/research-anchor-models-porting-strategy.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-*`, `adapters/`, `watches/huawei-next-arkts/` (`M14`), `CURRENT_STATE.md`, `DEBT.md`.

## 2. Thứ tự Phát triển Bắt buộc theo Chiến lược Anchor Model (`ADR-004`)
1. **Xiaomi Vela (`M12` — 1 codebase `watches/xiaomi-vela/` → 3 `.rpk`):**
   - Hoàn thiện trước trên **Anchor `Smart Band 9`** (`192×490`, `designWidth: 192`, `capsule.rpk`) **+ Bench #2 `Smart Band 9 Pro`** (`336×480`, `DPR=2.1`, `designWidth: 336`, `band-pro.rpk`, Partial Viewport `≤ 220×220`), sau đó mới mở target `watch.rpk` (`designWidth: 466`).
   - Dùng **`conditional-compilation-webpack-plugin` + `cross-env` + `--enable-jsc`** (`<!-- if true: process.env.TARGET === ... -->`), `manifest.json` chỉ dùng `deviceTypeList: ["watch"]` + quyền `hapjs.permission.DEVICE_INFO`.
   - **Bất biến:** `Vela Safe-Boot < 50 ms` (0 decode PNG trong `onInit`), double-buffer `m0/m1.png`, **cấm** `@system.bluetooth.ble` & `vibrator.start` trên `capsule`/`bandpro`.
2. **Huawei Lite Wearable (`M15` + `M13` — 12 mẫu GT 4–7 & Fit 3–5):**
   - Viết lõi thuần `watches/huawei-shared-core/` (`M15`, 0 import SDK) biên dịch 2 đích (`tsc --target ES5 --noHelpers` + kiểm `acorn --ecma5` xuất vào `huawei-lite-js/shared/generated/`).
   - Hoàn thiện trước trên **Anchor `Watch Fit 5`** (`entry-rect`, `screenWindow: ["408*480"]`), build bằng **DevEco Studio 3.1 (`apiVersion.compatible: 6`)**, sau đó mở `entry-round` (`"466*466"`) trong cùng 1 `.app` App Pack.
   - **Bất biến:** `Non-Blocking Safe-Boot < 50 ms` (`setTimeout(..., 200)` mới đăng ký `P2pClient`), **chỉ vẽ Vector `<canvas>` 1 Hz (`< 20 KB` RAM)**, **cấm** `sendFile`, **cấm** ES6 / CSS `margin` âm / `"480*408"` / DevEco 6.x `60101024`, mỗi file JS `< 48 KB`.

## 3. Tính năng Watch Chung & Cổng Kiểm định
- Đủ 4 Style (`Map` / `HUD` / `3D Lane` / `Radar Tách Bạch`), xoay `0°/90°/180°/270°`, 4 chế độ Pin (`🍃 Auto Eco` + True-Black OLED Sleep), `Anti-Black-Screen Watch Guard (> 5s)`, `0x06 CallAlert` banner `35–40%`, thanh 3 nút đáy + Step List (ẩn khi Rain Lock), 1 dòng Âm lịch offline lúc Idle.
- Test độc lập ngày 1 bằng **`sim-mock/navi-mock-phone/`**; bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-5` (`WatchSafetyTokenScanGate` + `CrossVendorIsolationGate` + `LaneScopeGate`).
- **Nhiệm vụ Wave 1 cụ thể:** *(AG-0 sẽ điền chi tiết ngay khi M0 đóng băng `contracts-v1.0.0`.)*
