# ADR-003: Giao thức `UWP-NAV v1` (`0x01–0x06`) & Tường lửa Bản quyền Clean-Room

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không)* • **Risk Tier:** `R3`

## Bối cảnh
Dự án hỗ trợ 38+ mẫu đồng hồ RTOS của 4 hãng với trần MTU/RAM/SDK hoàn toàn khác nhau, trong khi nhiều repo mã nguồn mở tham khảo trên GitHub mang giấy phép **AGPL-3.0 (`AstroBox-NG`, `Gadgetbridge`), GPL-3.0 (`WatchNav`, `NavigationIQ`) hoặc không có license** — nếu copy mã vào app thương mại sẽ gây rủi ro pháp lý nghiêm trọng và bị gỡ khỏi App Store.

## Quyết định
1. **Giao thức nhị phân thống nhất `UWP-NAV v1`** (`contracts/uwp-nav-v1/`, Little-Endian, header 4B `[0xA1, msg_type, seq, flags]`, CRC-8):
   - `0x01 DeviceCapabilities` (`24 B`, kiểm `watch_app_ver` vs `min_map_app_ver`).
   - `0x02 NavTelemetry` (**`≤ 64 B`**, 1 Hz + MCU đếm ngược 4–5 Hz, kèm `zone_flags` tại offset `28`).
   - `0x03 VectorPolylineFrame` (`200–600 B`, Int8 Douglas-Peucker).
   - `0x04 MicroBitmapChunk` (`1,2–2,5 KB`, Partial Viewport PNG, double-buffer `m0/m1.png`, freeze `> 800m`).
   - `0x05 WatchEvent` (`14 B`, `trip_id` fenced, mã `1..19`).
   - `0x06 CallAlert` (`≤ 56 B`, P0 `< 200 ms`, `RINGING_LOOP` `1,5s`, `Strict Incoming-Only`).
2. **Tường lửa Bản quyền (Clean-Room Firewall):** Toàn bộ `ble-v2-cleanroom` (`M07`) và tầng Watch phải viết mới 100% từ đặc tả kỹ thuật. Chỉ dùng dependency giấy phép mở thân thiện thương mại (**MIT / Apache-2.0 / BSD / MPL-2.0 / OFL-1.1**).
3. **10 Bất biến Độ tin cậy:** Đóng đinh `Pure RAM Trip FSM` (`Detach ≠ End Trip`), `3-Tier Latest-Only TX`, `Non-Blocking Safe-Boot < 50 ms`, `Anti-Black-Screen Watch Guard > 5s`, `Strict Zero-Spam Idle Silence` và `Least-Privilege app_capability`.

## Hệ quả & Ràng buộc Bất biến
- Mọi thay đổi schema `0x01–0x06` chỉ được **append-only** qua bit `flags` hoặc `msg_type 0x07+` kèm ADR mới + golden/negative fixtures.
- `StoreComplianceGate` (`cargo-deny` / Gradle / SPM) **HARD FAIL** mọi dependency AGPL/GPL.
