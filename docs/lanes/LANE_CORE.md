# LANE_CORE (`AG-2`) — Shared Rust Core, BLE V2 Clean-Room & UniFFI SDK Producer

**Trạng thái:** `[READY AFTER M0]` • **Worktree:** `../wt-core/` • **Nhánh:** `lane/core-rust` • **Modules:** `M02..M08` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `core-rust/**`, `profiles/**`, `shared_status/LANE_CORE.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/**`, `tests/golden-traces/**`, `docs/design-spec-v1.md`, `docs/research-rtos-watch-protocols.md`.
- **CẤM CHẠM:** `contracts/`, `backend/`, `mobile-*`, `adapters/`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:**
  1. `M02 nav-engine`: Bọc `Ferrostar v0.61`, **Pure RAM Trip FSM** (`Detach ≠ End Trip`), Arrival Hysteresis, Anti-ZigZag Ranker, 3-Tier Anti-442, tự động fallback Online→Offline (`valhalla-mobile`) `< 200 ms`, tách bạch lỗi mạng/server khỏi `442`.
  2. `M03 gnss-fusion`: ZUPT bất biến góc xoay, Barometer phân tầng cầu vượt/hầm, Doppler speed, Dual-Stream (10 Hz UI / 1 Hz Watch).
  3. `M04 speedcam-engine`: R-Tree cục bộ `< 500 KB` (`0 ms`), lọc 3 lớp, kiểm tra chẵn/lẻ `P.131b/c` & khung giờ cấm hoàn toàn offline + Personal Pin có hiệu lực ngay.
  4. `M05 uwp-codec-scheduler` + `profiles/`: Implement `UWP-NAV v1` (`0x01–0x06`, CRC-8), 3-Tier Latest-Only TX, `Haptic Settings Matrix`, `Zero-Spam Idle Silence`, nạp hồ sơ bất biến `profiles/**/*.json` + Remote Config Ed25519.
  5. `M06 map-packer`: Int8 Douglas-Peucker (`200–600 B`), Partial Viewport PNG 4–16 màu (`≤ 2,5 KB`), Long-Straight Freeze `> 800m`.
  6. `M07 ble-v2-cleanroom`: **100% Clean-Room** Xiaomi BLE V2 (SPP v2, HKDF, Local Step-2 `HMAC-SHA256 < 1ms`, AES-CCM/CTR, `Least-Privilege app_capability`, `Auto-Yield BLE 30s`, MASS install/uninstall).
  7. `M08 uniffi-sdk-producer`: Xuất `NaviCore.xcframework` + `navi-core.aar` + `CORE_SDK_SHA256.txt` khớp `contracts/uniffi/navi_core.udl`.
- **OUT:** **CẤM** `if model == "..."` trong `core-rust/` (mọi sai khác model phải đọc từ `DeviceProfile`); **CẤM** mọi dòng mã/crate giấy phép AGPL/GPL (`cargo-deny` HARD FAIL); không gọi API CoreBluetooth/Android GATT trực tiếp.

## 3. Trần & Cổng Kiểm định
- File Rust `≤ 400L`; PR `2–5 files / ≤ 800 diff`; PC Windows giới hạn `CARGO_BUILD_JOBS=4`.
- Bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-2` + 100% golden/negative fixtures `contracts/uwp-nav-v1/` + 5 bộ Golden Traces.
- **Nhiệm vụ Wave 1 cụ thể:** *(AG-0 sẽ điền chi tiết ngay khi M0 đóng băng `contracts-v1.0.0`.)*
