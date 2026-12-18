# LANE_BACKEND (`AG-1`) — Backend Hạ tầng, Dữ liệu VN & Pipeline 34 Tỉnh R2

**Trạng thái:** `[READY AFTER M0]` • **Worktree:** `../wt-backend/` • **Nhánh:** `lane/backend` • **Module:** `M09` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `backend/**`, `shared_status/LANE_BACKEND.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/api/openapi-v1.yaml`, `contracts/errors/error_catalog.json`, `docs/research-vietnam-navigation-core-best-suite.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-*`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:**
  1. `Valhalla-VN` (3.9.2/3.9.3) với 4 bản vá VN (`Lua`, `adminconstants`, `blacklist`, `speeds`), cấu hình `maneuver_penalty: 12`, `alternates: 2`, pipeline tuần tự động build `vietnam-latest.osm.pbf`.
  2. Pipeline cắt **34 gói Tỉnh/TP (`15–45 MB`)** + lưới ô tĩnh `0.25°` Valhalla + `SQLite FTS5` + `< 500 KB` SpeedCam ký SHA-256 đẩy lên **Cloudflare R2 (`0 USD` egress)**.
  3. Dịch vụ tìm kiếm **`Meilisearch CE`** (ETL OSM + Overture Places + `vietnamadminunits` 63→34 tỉnh + chuẩn hóa `đ→d` + hẻm nhiều xuyệt) với rate-limit **CGNAT-safe** theo device token.
  4. `maplibre/martin` vector tile server sau Cloudflare CDN Free + Backend Entitlement API (Non-IAP Trial 7 ngày, Refresh Token, đồng bộ tài khoản `3.1.3(b)`, xác nhận hóa đơn Apple IAP / Play Billing / Direct APK VietQR).
- **OUT:** Không viết logic đồng hồ `UWP-NAV`; **cấm tuyệt đối** cache/lưu dữ liệu geocoding Google Maps (TOS).

## 3. Đầu vào / Đầu ra & Cổng Kiểm định
- **Đầu vào (M0):** `contracts/api/openapi-v1.yaml`, kết quả benchmark **PoC-D1**, `contracts/errors/error_catalog.json`.
- **Đầu ra (M1):** Các service Docker Compose chạy xanh contract tests khớp 100% `openapi-v1.yaml`, 0 lỗi `442` & 0 lọt cao tốc trên bộ test 50 tuyến VN, thời gian autocomplete `< 120 ms`.
- **Trần & Cổng:** File code `≤ 300L`, DB schema `≤ 200L`, PR `2–5 files / ≤ 800 diff`; bắt buộc PASS `python scripts/gate_local.py --strict --lane=AG-1`.
- **Nhiệm vụ Wave 1 cụ thể:** *(AG-0 sẽ điền chi tiết ngay khi M0 đóng băng `contracts-v1.0.0`.)*
