# LANE_CORE (`AG-2`) — Shared Rust Core, BLE V2 Clean-Room & UniFFI SDK Producer

**Trạng thái:** `[ACTIVE — WAVE 1 • contracts-v1.0.0]` • **Cập nhật:** 18/12/2026 • **Worktree:** `../wt-core/` • **Nhánh:** `lane/core-rust` • **Modules:** `M02..M08` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `core-rust/**`, `profiles/**`, `shared_status/LANE_CORE.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `tests/golden-traces/**`, `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`, `docs/design-spec-v1.md`.
- **CẤM CHẠM:** `contracts/`, `backend/`, `mobile-*`, `adapters/`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:** Toàn bộ logic dẫn đường VN (`M02`), GNSS Fusion ZUPT/Baro (`M03`), SpeedCam R-Tree `< 500 KB` & `P.131b/c` (`M04`), `UWP-NAV v1` + 3-Tier Latest-Only TX + `profiles/` (`M05`), Map Packer Vector/Partial PNG (`M06`), 100% Clean-Room Xiaomi BLE V2 (`M07`), và UniFFI SDK Producer (`M08`).
- **OUT:** **CẤM** `if model == "..."` trong `core-rust/` (mọi sai khác đọc từ `DeviceProfile`); **CẤM** mọi crate/mã `AGPL/GPL/NONE` (`cargo-deny` HARD FAIL); **CẤM** `app_capability = 0xFFFFFFFF`; không gọi CoreBluetooth/Android GATT trực tiếp.

## 3. Nhiệm vụ Wave 1 Cụ thể (Căn cứ `contracts-v1.0.0` — Chi tiết tại [M1 TASKS](../roadmap/M1_v1_anchors/TASKS.md))
1. **`M1-C1` (`R3` — Workspace, `M05 uwp-codec-scheduler` & 3 Anchor `profiles/`):**
   - Tạo `core-rust/{Cargo.toml,deny.toml}` và 3 profile bất biến `profiles/xiaomi/{band9.json,band9pro.json}`, `profiles/huawei/fit5.json` hợp lệ 100% `contracts/profiles/device_profile.schema.json`.
   - Implement `core-rust/uwp-codec-scheduler/` PASS 100% `7/7` valid & `9/9` invalid `.bin` trong `contracts/uwp-nav-v1/fixtures/`, 3-Tier Latest-Only TX, Haptic Matrix (cooldown `≥ 15s`), Zero-Spam Idle Silence.
2. **`M1-C2` (`R3` — `M02 nav-engine`, `M03 gnss-fusion`, `M04 speedcam-engine`):**
   - Implement Pure RAM Trip FSM (`Detach ≠ End Trip`, `trip_id` fencing, Arrival Hysteresis `< 25m` `≥ 3s` `< 5 km/h`), Anti-ZigZag, 3-Tier Anti-442, Online→Offline fallback `< 200 ms`, `parse_share_link` (`/maps/dir/...`), `normalize_vn_query` (`đ→d`).
   - Implement ZUPT bất biến góc xoay + Barometer + Dual-Stream (`10 Hz` UI / `1 Hz` Watch); R-Tree `< 500 KB` `0 ms` lọc 3 lớp, `check_route_regulations` (`P.131b/c` + khung giờ) & `add_personal_pin`.
3. **`M1-C3` (`R3` — `M06 map-packer` & `M07 ble-v2-cleanroom`):**
   - `map-packer`: Douglas-Peucker Int8 (`0x03`, `200–600 B`), Partial Viewport PNG 4–16 màu (`0x04`, `≤ 2,5 KB`, Long-Straight Freeze `> 800m`).
   - `ble-v2-cleanroom`: SPP v2, HKDF, Local Step-2 `HMAC-SHA256 < 1 ms`, `Least-Privilege app_capability`, AES-CCM/CTR, `Auto-Yield BLE 30s`, MASS install/uninstall.
4. **`M1-C4` (`R2` — `M08 uniffi-sdk-producer` & `CORE_SDK_SHA256.txt`):**
   - Implement đủ `NaviCoreSession` (24 method + 4 top-level fn + 17 `NaviError`) khớp 100% `contracts/uniffi/navi_core.udl`; tạo `core-rust/scripts/package_sdk.py` xuất `NaviCore.xcframework`, `navi-core.aar` & `core-rust/CORE_SDK_SHA256.txt`.

## 4. Cổng Kiểm định & Bàn giao Cuối Sóng
- **Trần & Tài nguyên:** File Rust `≤ 400L`; PR `2–5 files / ≤ 800 diff`; Windows đặt `-j 4` (tương đương `CARGO_BUILD_JOBS=4`).
- **Lệnh bắt buộc trước PR (tại repo root):** `cargo test --manifest-path core-rust/Cargo.toml --workspace -j 4`, `cargo deny --manifest-path core-rust/Cargo.toml check licenses`, và `python scripts/gate_local.py --strict --lane=AG-2`.
- **Báo cáo & CR:** Cập nhật `shared_status/LANE_CORE.md` (`≤ 100L`); phối hợp `AG-0` + `AG-5` ở Wave 2 để hoàn tất `PoC-H1` (`D-001`).
