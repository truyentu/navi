# LANE_WATCHES Status — Wave 1 (Updated: 2026-12-18)

- **Branch / Head:** `lane/watches-v1` (rebased/ff on `origin/main` @ `d6dedef`, `CR-AG5-001` closed)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-5` (diff `origin/main...HEAD` theo `.github/workflows/ci-gates.yml`) → **PASS (9/9, 0 violation)**
- **Completed Units:**
  - `- [x] M1-W1 (R3 — Xiaomi Vela Single-Codebase)`:
    - Khởi tạo `watches/xiaomi-vela/` (`quickapp.config.js`, `conditional-compilation-webpack-plugin`, `cross-env`, `aiot-toolkit@2.0.5`, `@aiot-toolkit/jsc@1.0.10`), lọc chép từ `debug_output/design-tokens` đúng `tokens_es5.js` + `icons-svg/` (22 SVG) + `asset_manifest.json` (`0` `.ets`/`.mc` M14).
    - Manifest Anchor `targets/capsule/manifest.json` (`designWidth: 192`) & `targets/band-pro/manifest.json` (`designWidth: 336`), đủ `deviceTypeList: ["watch"]` & `hapjs.permission.DEVICE_INFO`.
    - Core `shared/` (`uwp_decoder.js` 285L, `double_buffer.js` 237L async `Uint8Array` + `writeInFlight`, `countdown.js` 118L, `haptic_emul.js` 152L, `lunar.js` 94L clean-room UTC+7 2024–2035, `layout_tokens.js` 171L, `trip_state.js` 297L, `vela_bridge.js` 194L, `views/nav_page.js` 197L) & UI `src/{app.ux,pages/index/index.ux}` (203L, 4 Style, xoay `0/90/180/270°` `stageW×stageH`, safe-area `48px`/`21px`, `0x06 CallAlert` 38%, Rain Lock, Safe-Boot `< 50 ms`, `0` PNG trong `onInit`).
    - Build `--enable-jsc`: `dist/capsule.rpk` (33,373 B, SHA-256 `586bbf6f...`) & `dist/band-pro.rpk` (33,385 B, SHA-256 `a1fcd2fc...`), niêm phong trong `watches/WATCH_ARTIFACTS_SHA256.txt`.
    - Kiểm chứng: `npm test` → **29/29 PASS** (7/7 valid & 9/9 invalid UWP fixtures, replay `mock_phone.py --mode trip --encoding RAW_BINARY`, async `m0/m1.png`, Watchdog `5s/10s` `LinkLost`, Anti-Black-Screen `> 5s`, 4h soak `14.400` 1Hz / `72.000` 5Hz + 8h Idle, xác minh `.rpk`/`.jsc`); đã qua 2 vòng soát chéo `brand-spec-reviewer` & `brand-code-reviewer`.
- **In Progress / Blockers:**
  - `- [ ] M1-W2 (R2)`: `watches/huawei-shared-core/` (Unit kế tiếp).
  - `- [ ] M1-W3 (R3)`: `watches/huawei-lite-js/` (sau `M1-W2`).
- **Contract / Governance Change Requests (`CR`):**
  - `CR-AG5-001` (`scripts/gate_watch_safety.py:81`): **CLOSED** @ `d6dedef`.
- **Out-of-Scope Debt Spotted:**
  - Môi trường Python cục bộ chưa cài `pytest`; cần chốt định dạng chuỗi `@system.interconnect` (`hex` vs `base64`) với `AG-3`/`AG-4` (`vela_bridge.js` hiện nhận cả raw bytes, `ArrayBuffer`, `hex`, `base64`).
