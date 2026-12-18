# navi2 Backend (`M09` — Lane `AG-1`)

Dịch vụ backend dẫn đường Việt Nam phủ đủ **9/9 endpoint** đóng băng trong `contracts/api/openapi-v1.yaml` và `contracts/errors/error_catalog.json`.

## Kiến trúc 3 Unit Wave 1
- **`M1-B1` (Routing `POST /v1/route`):** `backend/routing/{app.py,valhalla_client.py,anti_442.py,anti_zigzag.py}` bọc `Valhalla-VN 3.9.2` (3-Tier Anti-442 `35m→150m→400m` + `WalkLastMile`, Anti-ZigZag `≤ 1.05×`, `costing: motorcycle` thuần).
- **`M1-B2` (Search `GET /v1/search`, Tiles & Rate Limit):** `backend/search/{vn_normalizer.py,meili_client.py,router.py}` bọc `Meilisearch CE v1.60.2` (`đ/Đ/Ð/ð → d`, hẻm nhiều xuyệt, `63↔34` tỉnh), `backend/api/rate_limit.py` (CGNAT-safe theo `X-Device-Token`), `backend/tiles/martin.yaml`.
- **`M1-B3` (7 Endpoint Còn lại & Unified Gateway 9/9):** `backend/db/schema.sql`, `backend/api/{signing.py,auth_router.py,entitlements_router.py,packs_router.py,community_router.py,app.py}` phủ `/v1/packs/manifest` (34 tỉnh R2), `/v1/auth/{trial,refresh}`, `/v1/entitlements` (`3.1.3(b)`), `/v1/pins`, `/v1/speedcams/delta`, `/v1/config/device-overrides` (SHA-256 + Ed25519).

## Lệnh chạy & Kiểm định
```bash
docker compose -f backend/docker/docker-compose.yml up -d valhalla-vn meilisearch
uvicorn backend.api.app:app --host 127.0.0.1 --port 8000
pytest backend/tests/ -v
python scripts/gate_local.py --strict --lane=AG-1
```
