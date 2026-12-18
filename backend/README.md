# navi2 Backend (`M09` — Lane `AG-1`)

Dịch vụ backend dẫn đường Việt Nam khớp đóng băng `contracts/api/openapi-v1.yaml` và `contracts/errors/error_catalog.json`.

## Unit `M1-B1` — Routing API (`POST /v1/route`)
- `backend/routing/app.py`: ASGI service (`POST /v1/route`, `GET /healthz`), validation Pydantic v2 và CGNAT-safe rate limiter theo `X-Device-Token` (không ban IPv4).
- `backend/routing/valhalla_client.py`: Client bọc `Valhalla-VN 3.9.2`, polyline6 decode/stitch, ánh xạ `maneuver_id` (`0..15`) và lớp bảo vệ cấm hầm/cầu cạn xe máy.
- `backend/routing/anti_442.py`: Leo thang 3 tầng (`35m → 150m → 400m` + `WalkLastMile` `maneuver_id=15`) bằng `costing: motorcycle` thuần (cấm bypass `motor_scooter`).
- `backend/routing/anti_zigzag.py`: Xếp hạng ứng viên ít khúc rẽ nhất trong trần `≤ 1.05 × fastest_time`.
- `backend/docker/docker-compose.yml`: Stack `valhalla-vn` (`127.0.0.1:8002`, tái sử dụng bản vá `M0-U2` & volume `navi2_poc_d1`) và `routing-api` (`127.0.0.1:8000`).

## Lệnh chạy & Kiểm định
```bash
docker compose -f backend/docker/docker-compose.yml up -d valhalla-vn
uvicorn backend.routing.app:app --host 127.0.0.1 --port 8000
pytest backend/tests/test_routing_contract.py -v
python scripts/poc_d1/run_poc_d1.py --routes-url http://127.0.0.1:8002 --route-mode patched-vn
python scripts/gate_local.py --strict --lane=AG-1
```
