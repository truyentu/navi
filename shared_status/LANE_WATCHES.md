# LANE_WATCHES Status — Wave 1 (Updated: 2026-12-18)

- **Branch / Head:** `lane/watches-v1` (rebased/ff on `origin/main` @ `d6dedef`, `CR-AG5-001` closed)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-5` (diff `origin/main...HEAD` theo `.github/workflows/ci-gates.yml`) → **PASS (9/9, 0 violation)**
- **Completed Units:**
  - `- [x] M1-W1 (R3 — Xiaomi Vela Single-Codebase)`:
    - Khởi tạo `watches/xiaomi-vela/` (`quickapp.config.js`, `conditional-compilation-webpack-plugin`, `cross-env`, `aiot-toolkit@2.0.5`, `@aiot-toolkit/jsc@1.0.10`), lọc chép từ `debug_output/design-tokens` đúng `tokens_es5.js` + `icons-svg/` (22 SVG) + `asset_manifest.json` (`0` `.ets`/`.mc` M14).
    - Manifest Anchor `targets/capsule/manifest.json` (`designWidth: 192`) & `targets/band-pro/manifest.json` (`designWidth: 336`), đủ `deviceTypeList: ["watch"]` & `hapjs.permission.DEVICE_INFO`.
    - Core `shared/` (`uwp_decoder.js`, `double_buffer.js`, `countdown.js`, `haptic_emul.js`, `lunar.js`, `layout_tokens.js`, `trip_state.js`, `vela_bridge.js`, `views/nav_page.js`) & UI `src/{app.ux,pages/index/index.ux}` (Safe-Boot `< 50 ms`, `0` PNG trong `onInit`).
    - Build `--enable-jsc`: `dist/capsule.rpk` (33,373 B, SHA-256 `586bbf6f...`) & `dist/band-pro.rpk` (33,385 B, SHA-256 `a1fcd2fc...`), niêm phong trong `watches/WATCH_ARTIFACTS_SHA256.txt`; `npm test` **29/29 PASS**; 2 vòng R3 review PASS.
  - `- [x] M1-W2 (R2 — Huawei Zero-SDK Shared Core M15 → ES5.1)`:
    - Triển khai `watches/huawei-shared-core/` (Zero-SDK TypeScript chuẩn ArkTS strict + `lib: ["ES5"]`, `0` import nền tảng): `src/{uwp_wire,uwp,safe_area,haptic,lunar,countdown,fsm_helpers,fsm}.ts` (mọi file `≤ 275L`).
    - `scripts/emit-dual.mjs` (`tsc -p tsconfig.es5.json` với `target=ES5`, `lib=["ES5"]`, `noEmitHelpers=true`, `importHelpers=false`) xuất 8/8 file vào `watches/huawei-lite-js/shared/generated/` (`countdown.js` 83L, `fsm.js` 259L, `fsm_helpers.js` 98L, `haptic.js` 143L, `lunar.js` 81L, `safe_area.js` 146L, `uwp.js` 252L, `uwp_wire.js` 160L; lớn nhất `12,973 B < 48 KB`, **100% PASS `acorn --ecma5`**, `0` TS helpers, `0` ES6 stdlib, `0` SDK/cross-vendor tokens).
    - Kiểm chứng: `npm test` → **18/18 PASS** (7/7 valid & 9/9 invalid UWP fixtures, `buildFit5Capabilities` `capFlags=0xF9`, replay `mock_phone.py --mode trip --encoding BASE64_WRAP`, Watch Fit 5 `408×480` + Round `466×466` inscribed box + isotropic 45-pt vector, clock rollback safety, 60p Lite Vector soak `3.600` ticks + 8h Idle silence, eco-freeze/styles/rotations/Rain Lock/Detach/Resync); đã qua 2 vòng R2 review (`brand-spec-reviewer` PASS & `brand-code-reviewer` APPROVED, 0 BLOCKER, 0 MAJOR).
- **In Progress / Blockers:**
  - `- [ ] M1-W3 (R3)`: `watches/huawei-lite-js/` (Unit kế tiếp — Huawei LiteOS JS App dùng `shared/generated/*.js` + `mock_phone.py BASE64_WRAP` + Watch Fit 5 / GT 5 Lite canvas 1 Hz).
- **Contract / Governance Change Requests (`CR`):**
  - `CR-AG5-001` (`scripts/gate_watch_safety.py:81`): **CLOSED** @ `d6dedef`.
- **Out-of-Scope Debt Spotted:**
  - Môi trường Python cục bộ chưa cài `pytest`; cần chốt định dạng chuỗi `@system.interconnect` (`hex` vs `base64`) với `AG-3`/`AG-4` (`vela_bridge.js` hiện nhận cả raw bytes, `ArrayBuffer`, `hex`, `base64`).
