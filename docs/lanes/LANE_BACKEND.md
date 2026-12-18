# LANE_BACKEND (`AG-1`) — Backend Hạ tầng, Dữ liệu VN & Pipeline 34 Tỉnh R2

**Trạng thái:** `[ACTIVE — WAVE 1 • contracts-v1.0.0]` • **Cập nhật:** 18/12/2026 • **Worktree:** `../wt-backend/` • **Nhánh:** `lane/backend` • **Module:** `M09` (`Risk: R3`)

## 1. Phạm vi Quyền Ghi (`Write Scope` — `LaneScopeGate` HARD FAIL nếu vượt biên)
- **ĐƯỢC GHI:** `backend/**`, `shared_status/LANE_BACKEND.md`.
- **CHỈ ĐỌC:** `AGENTS.md`, `contracts/api/openapi-v1.yaml`, `contracts/errors/error_catalog.json`, `docs/roadmap/M1_v1_anchors/{PLAN,TASKS,ACCEPTANCE}.md`, `docs/plans/m0-u2-poc-d1-report.md`.
- **CẤM CHẠM:** `contracts/`, `core-rust/`, `mobile-*`, `adapters/`, `watches/`, `CURRENT_STATE.md`, `DEBT.md`.

## 2. Trách nhiệm Cốt lõi (`responsibility_in` & `scope_out`)
- **IN:**
  1. `Valhalla-VN` (3.9.2) với 4 bản vá VN (`Lua`, `adminconstants`, `blacklist`, `speeds`), `maneuver_penalty: 12`, `alternates: 2`, Anti-ZigZag Ranker & 3-Tier Anti-442 (`35m→150m→400m` + `WalkLastMile`).
  2. Dịch vụ tìm kiếm `Meilisearch CE v1.60.2` (chuẩn hóa `đ→d`, hẻm nhiều xuyệt, song song `63↔34` tỉnh) + `maplibre/martin` `.mvt` + rate-limit **CGNAT-safe** theo `X-Device-Token` (**cấm ban cứng IPv4**).
  3. API Manifest 34 tỉnh R2 (`0 USD` egress), Non-IAP Trial 7 ngày (không khóa Play Integrity), Refresh Token, Entitlements `3.1.3(b)`, Personal Pins & Signed Deltas (SHA-256 + Ed25519).
- **OUT:** Không viết logic đồng hồ `UWP-NAV`; **cấm tuyệt đối** lưu/cache geocoding Google Maps (TOS); chưa chạy ETL `Planetiler`/Overture (`D-007`/`D-008` thuộc `M2`).

## 3. Nhiệm vụ Wave 1 Cụ thể (Căn cứ `contracts-v1.0.0` — Chi tiết tại [M1 TASKS](../roadmap/M1_v1_anchors/TASKS.md))
1. **`M1-B1` (`R3` — Routing API `POST /v1/route`):**
   - Viết failing contract tests `backend/tests/test_routing_contract.py` (`200`, `400/ROUTE_NO_PATH`, `429`, `503`) → implement `backend/routing/{app.py,valhalla_client.py,anti_zigzag.py,anti_442.py}` (`≤ 300L`) + `backend/docker/docker-compose.yml`.
   - Đối chiếu 50 tuyến VN (`tests/poc_d1/vn_50_routes.json`): **`0` lỗi `442`**, **`0` lọt cao tốc/hầm cấm**, Thẻ #1 không zig-zag.
2. **`M1-B2` (`R2` — Search `GET /v1/search`, Martin & Rate Limit):**
   - Viết failing tests `backend/tests/test_search_and_ratelimit.py` → implement `backend/search/{meili_client.py,vn_normalizer.py,router.py}`, `backend/api/rate_limit.py` (`X-Device-Token`), `backend/tiles/martin.yaml`.
   - Xác nhận `đ→d`, hẻm nhiều xuyệt, `include_legacy_63`, autocomplete `P95 < 120 ms`.
3. **`M1-B3` (`R2` — 7 Endpoint Còn lại của `openapi-v1.yaml`):**
   - Tạo `backend/db/schema.sql` (`≤ 200L`) + `backend/api/{auth_router.py,entitlements_router.py,packs_router.py,community_router.py,signing.py}` (`≤ 300L`) phủ `/v1/packs/manifest`, `/v1/auth/{trial,refresh}`, `/v1/entitlements`, `/v1/pins`, `/v1/speedcams/delta`, `/v1/config/device-overrides`.
   - Viết `backend/tests/test_api_contracts.py` phủ đủ **9/9 endpoint** + `ApiError` khớp `error_catalog.json`.

## 4. Cổng Kiểm định & Bàn giao Cuối Sóng
- **Trần:** File code `≤ 300L`, DB schema `≤ 200L`, PR `2–5 files / ≤ 800 diff`.
- **Lệnh bắt buộc trước PR:** `pytest backend/tests/ -v` && `python scripts/gate_local.py --strict --lane=AG-1`.
- **Báo cáo & CR:** Cập nhật `shared_status/LANE_BACKEND.md` (`≤ 100L`); nếu cần đổi `openapi-v1.yaml`, ghi mục `CR` để `AG-0` duyệt ADR.
