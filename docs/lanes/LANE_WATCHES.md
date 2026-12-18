# LANE_WATCHES (`AG-5`) — Ứng dụng Đồng hồ RTOS `v1.0` (Xiaomi Vela & Huawei Lite)

**Trạng thái:** `[ACTIVE — WAVE 1 • contracts-v1.0.0]` • **Cập nhật:** 18/12/2026 • **Worktree:** `../wt-watches/` • **Nhánh:** `lane/watches-v1` • **Modules:** `M12`, `M13`, `M15` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `watches/xiaomi-vela/**`, `watches/huawei-shared-core/**`, `watches/huawei-lite-js/**`, `watches/WATCH_ARTIFACTS_SHA256.txt`, `shared_status/LANE_WATCHES.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/uwp-nav-v1/**`, `contracts/design-tokens/**`, `sim-mock/navi-mock-phone/**`, `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-*`, `adapters/`, `watches/huawei-next-arkts/` (`M14`), `CURRENT_STATE.md`, `DEBT.md`.

## 2. Thứ tự Phát triển Bắt buộc theo Chiến lược Anchor Model (`ADR-004`)
- **Xiaomi Vela (`M12`):** Hoàn thiện trước trên **Anchor `Smart Band 9`** (`192×490`, `capsule.rpk`) **+ `Smart Band 9 Pro`** (`336×480`, `DPR=2.1`, `band-pro.rpk`, Partial Viewport `≤ 220×220`); chưa mở rộng `watch.rpk` (làm ở `M2`).
- **Huawei Lite (`M15` + `M13`):** Hoàn thiện lõi Zero-SDK `huawei-shared-core` (`M15`) → **Anchor `Watch Fit 5`** (`entry-rect`, `screenWindow: ["408*480"]`, DevEco 3.1 `apiVersion.compatible: 6`) + khung `entry-round` (`"466*466"`).
- **Tính năng chung:** 4 Style (`Map` / `HUD` / `3D Lane` / `Radar Tách Bạch`), xoay `0°/90°/180°/270°`, 4 chế độ Pin (`Auto Eco` + True-Black OLED), `Anti-Black-Screen > 5s`, `0x06 CallAlert` banner `35–40%`, 3 nút đáy + Step List (ẩn khi Rain Lock), 1 dòng Âm lịch offline lúc Idle.

## 3. Nhiệm vụ Wave 1 Cụ thể (Căn cứ `contracts-v1.0.0` — Chi tiết tại [M1 TASKS](../roadmap/M1_v1_anchors/TASKS.md))
1. **`M1-W1` (`R3` — Xiaomi Vela Single-Codebase: `capsule.rpk` & `band-pro.rpk`):**
   - Khởi tạo `watches/xiaomi-vela/` (`quickapp.config.js` dùng `conditional-compilation-webpack-plugin` + `cross-env` + `--enable-jsc`), xuất tạm `node contracts/design-tokens/build-assets.mjs --out-dir debug_output/design-tokens` rồi chỉ chép `tokens_es5.js`, `icons-svg/`, `asset_manifest.json` vào `watches/xiaomi-vela/shared/generated/` (không đưa `.ets`/`.mc` `M14` vào `M12`); lập manifest `capsule` (`designWidth: 192`) & `band-pro` (`designWidth: 336`, `deviceTypeList: ["watch"]`, `hapjs.permission.DEVICE_INFO`).
   - Implement `shared/` tuân thủ **`Vela Safe-Boot < 50 ms`** (0 decode PNG trong `onInit`), double-buffer `m0/m1.png`, decoder `0x01..0x06` + MCU countdown `4–5 Hz` + Watchdog `5s/10s`, **cấm** `@system.bluetooth.ble` & `vibrator.start` trên `capsule`/`band-pro`.
   - Test ngày 1 với `python sim-mock/navi-mock-phone/mock_phone.py --mode trip --encoding RAW_BINARY` (và `--encoding BASE64_WRAP` cho Huawei Lite) và xuất 2 `.rpk`.
2. **`M1-W2` (`R2` — Huawei Zero-SDK Shared Core `M15`):**
   - Implement `watches/huawei-shared-core/src/{uwp.ts,fsm.ts,safe_area.ts,haptic.ts,lunar.ts}` (**0 import SDK**) + `scripts/emit-dual.mjs` (`tsc --target ES5 --noHelpers` + kiểm `npx acorn --ecma5` xuất sang `watches/huawei-lite-js/shared/generated/`).
3. **`M1-W3` (`R3` — Huawei Lite Wearable `M13`: Anchor `Watch Fit 5`):**
   - Implement `watches/huawei-lite-js/` bằng **DevEco Studio 3.1 (`apiVersion.compatible: 6`)**, `entry-rect` (`"408*480"`) + khung `entry-round` (`"466*466"`), dùng chung `tokens_es5.js`/SVG đã lọc từ `debug_output/design-tokens`, **`Non-Blocking Safe-Boot < 50 ms`** (`setTimeout(..., 200)` đăng ký `P2pClient`), chỉ vẽ Vector `<canvas>` 1 Hz (`< 20 KB` RAM), **cấm** `sendFile`/ES6/CSS `margin` âm/`"480*408"`/DevEco 6.x, mỗi JS `< 48 KB`.
   - Niêm phong `watches/WATCH_ARTIFACTS_SHA256.txt`.

## 4. Cổng Kiểm định & Bàn giao Cuối Sóng
- **Trần:** Watch logic `≤ 300L`, UI (`.ux`/`.hml`/`.css`) `≤ 280L`, Huawei Lite JS `< 48 KB`/file; PR `2–5 files / ≤ 800 diff`.
- **Lệnh bắt buộc trước PR:** `python scripts/gate_local.py --strict --lane=AG-5` (`WatchSafetyTokenScanGate` + `CrossVendorIsolationGate` + `LaneScopeGate`).
- **Báo cáo & CR:** Cập nhật `shared_status/LANE_WATCHES.md` (`≤ 100L`); phối hợp `AG-0` ở Wave 2 hoàn tất `PoC-H1` (`D-001`) & `PoC-H2` (`D-002`).
