# DISPATCH.md — Bảng Chỉ thị Sóng từ `AG-0` cho `AG-1..AG-5`

**Trạng thái:** `[ACTIVE — DAG M1-G1.2: 4/5 NÚT ĐÃ MERGE • CÒN DUY NHẤT AG-3 VÁ R3]` • **Cập nhật:** 19/12/2026 • **Trần:** `≤ 120L`  
**Nền hiện hành:** `origin/main` ([ADR-006](../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md), [Wave 2 Runbook](../plans/m1-wave2-integration-runbook.md)) • **Contracts:** **`contracts-v1.0.0` ĐÓNG BĂNG suốt Wave 1**.

> **Cách worker đọc nhanh:** `git fetch origin main && git show origin/main:docs/lanes/DISPATCH.md` *(hoặc `..\navi2\docs\lanes\DISPATCH.md`)*.

---

## Trạng thái Hàng đợi Merge DAG (`M1-G1.2`)
- **`[x]` Nút #1 `lane/backend` (`AG-1`):** **ĐÃ MERGE** (`238fb39`, CI `50326538597` PASS) → **Nghỉ chờ `tag wave-1`**.
- **`[x]` Nút #2 `lane/core-rust` (`AG-2`):** **ĐÃ MERGE** (`947550b`, `68/68` cargo test, CI `50354658200` PASS) → **Nghỉ chờ `tag wave-1`**.
- **`[x]` Nút #3 `lane/watches-v1` (`AG-5`):** **ĐÃ MERGE** (`9064f42`, `WATCH_ARTIFACTS_SHA256.txt` 4 hash, CI `50354862376` PASS) → **Nghỉ chờ `tag wave-1`**.
- **`[x]` Nút #4b `lane/mobile-android` (`AG-4`):** **ĐÃ MERGE** (`4f18916`, `153/153` test, `gate_local 9/9` PASS) → **Nghỉ chờ `tag wave-1`**.
- **`[ ]` Nút #4a `lane/mobile-ios` (`AG-3`):** **CHẶN FAIL-CLOSED** — `macos-15` Run `50348894239` PASS & `brand-spec-reviewer` **PASS**, nhưng **`brand-code-reviewer` REJECTED (`1` Blocker + `2` Major)**. Chỉ cần `AG-3` vá sạch 3 lỗi dưới đây là `AG-0` re-verify → merge #4a → gắn **`tag wave-1`**!

---

## Chỉ thị Vá Bắt buộc R3 cho `AG-3` (`lane/mobile-ios` @ `86ea8703`)

### Bắt buộc sửa (`1` Blocker + `2` Major — kèm 3 unit test hồi quy)
1. **`[B-1]` Self-deadlock tái nhập trên `txWriteLock` (`BleV2Transport.swift:9,93-95`, `BleV2TransportTx.swift:57-65,90-105`, `CoreBluetoothCentralClient.swift:160-169`):**
   - `txWriteLock` (`NSLock` không đệ quy) đang bị giữ xuyên qua `central.writeChunkTo005E(chunk)`. Trên `LiveCoreBluetoothCentralClient` `.withoutResponse` khi `canSendWriteWithoutResponse == true`, callback `_onDidCompleteWrite005E` chạy đồng bộ trên cùng thread → `handleWriteCompleted` gọi `onWriteCapacityAvailable?()` khi `txWriteLock` vẫn khóa → caller bơm frame kế bị **deadlock vĩnh viễn** (và bắn capacity sớm giữa frame đa chunk).
   - **Sửa:** Không gọi `onWriteCapacityAvailable` bên trong `txWriteLock` (ghi cờ/dispatch sau khi `txWriteLock.unlock()`), thêm regression test re-entrant `onWriteCapacityAvailable` với `syncAckWrites = true`.
2. **`[M-1]` CoreBluetooth `willRestoreState` API MISUSE & xóa peripheral khi chưa `.poweredOn` (`CoreBluetoothCentralClient.swift:187-226`):**
   - `willRestoreState` chạy trước `.poweredOn` (thường ở `.unknown`) nhưng lại gọi ngay `setNotifyValue`/`discoverServices`; đồng thời `centralManagerDidUpdateState` xóa sạch `activePeripheral` ở trạng thái `.unknown` và không chạy lại discovery khi lên `.poweredOn`.
   - **Sửa:** Chỉ `clearActivePeripheralLocked()` ở `.poweredOff`/`.unauthorized`/`.unsupported`/`.resetting` (không xóa ở `.unknown`); lưu `pendingRestoreDiscovery` và chỉ chạy `discoverServices`/`setNotifyValue` khi `central.state == .poweredOn`; thêm regression test chuỗi `willRestoreState → didUpdateState(.unknown) → didUpdateState(.poweredOn)`.
3. **`[M-2]` Lệch AES-CCM TX nonce & gãy framing SPP khi drop/abort sau `bleV2EncryptFrame` (`BleV2TransportTx.swift:90-114,128-149`):**
   - Gọi `core.bleV2EncryptFrame` (tăng TX nonce trong Rust Core) trước khi chắc chắn `split.count` (gồm overhead tag/header) vừa `maxPendingChunks` hoặc gửi trọn vẹn; nếu ném `.queueFull` giữa chừng mà vẫn giữ `_state == .authenticated` → lệch nonce AES-CCM vĩnh viễn.
   - **Sửa:** Dự phòng overhead mã hóa trước khi gọi `bleV2EncryptFrame` (nhánh non-blocking), và nếu lỗi/abort sau khi đã encrypt (hoặc đã ghi `written > 0` chunk) thì chuyển phiên sang `.linkLost` yêu cầu re-handshake; thêm regression test xác nhận `.linkLost` khi drop/abort sau encrypt.

### Khuyến nghị tiện tay sửa cùng đợt (Minor)
- `m-1`: Cập nhật `_state` handshake trước/nguyên tử với write & kiểm tra `error != nil` từ `onDidCompleteWrite005E` (`BleV2Transport.swift:93,195,243`).
- `m-2`: Gọi `stopScan()` khi `didConnect` & disconnect rõ nếu thiếu `0xFE95`/`005E`/`005F` (`CoreBluetoothPeripheralDelegate.swift:14-47`).
- `m-3`: Ưu tiên `sawMaskedInStructuredColumn` khi JSON chứa `authKey: "****"` & bỏ qua virtual table khi quét SQLite (`MiFitnessSqlitePicker.swift:147-197`).
- `m-4` + `Spec Minor`: Đồng bộ `defaultForceUnlockMs = 1_500` & trần `maxBase64Chars <= 1_024` (`WearEngineBridge.swift:18,81`), tránh trộn clock `nowMsProvider()` với `nowMs` caller (`WearEngineBridge.swift:229`), và cập nhật `shared_status/LANE_IOS.md` khớp HEAD + Run CI xanh mới nhất.

### Xác nhận sau khi sửa (`AG-3`)
- Push `origin/lane/mobile-ios`, xác nhận xanh cả `ci-gates.yml` (`gate_local --strict --lane=AG-3`) lẫn `macos-15` `ios-build.yml` (`xcodebuild test`), rồi báo `AG-0` re-verify & chốt **`tag wave-1`**!
