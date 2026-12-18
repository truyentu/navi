# LANE_BACKEND Status — Wave 1 (Updated: 2026-12-18)
- **Owner / Scope:** `AG-1` — Backend & VN Data (`M09`)
- **Branch / Base:** `lane/backend` (from `contracts-v1.0.0` @ `f7acb7e`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-1` → **PASS (9/9, 0 violations)**
- **Completed Units:** `M1-B1` (`Risk: R3`, awaiting owner R3 sign-off)
  - `POST /v1/route` + `GET /healthz`: `backend/routing/{app.py,valhalla_client.py,anti_442.py,anti_zigzag.py}`, `backend/docker/docker-compose.yml`, `backend/README.md`, `backend/tests/test_routing_contract.py`
  - **Verification:** `pytest backend/tests/test_routing_contract.py -v` (**13/13 PASS**); `run_poc_d1.py --routes-url http://127.0.0.1:8002 --route-mode patched-vn` (**50/50 PASS**, `0` 442, `0` motorway/tunnel/elevated, `0` zigzag); direct `POST /v1/route` 50 VN routes (**50/50 PASS**, `0` 442, `0` violations, `min_traced_edges=25`, artifacts in `debug_output/m1_b1_{poc_d1,api_50}_routes.json`).
  - **R3 Reviews:** `brand-spec-reviewer` (**PASS**, 0 Blocker/Major/Minor) & `brand-code-reviewer` (**PASS**, 0 Blocker/Major/Minor); ready for owner R3 sign-off.
  - **Runtime Note:** Used `starlette==1.10.0` + `pydantic==2.13.4` + `httpx==0.28.1` + `uvicorn==0.34.0` (MIT/BSD) directly because local `fastapi 0.115.6` conflicts with `starlette 1.10.0` (`Router.__init__ on_startup`).
- **In Progress / Next:** Ready for `M1-B2` (`GET /v1/search`, Martin tiles, shared rate limit) after R3 sign-off on `M1-B1`.
- **Contract Change Requests (`CR` — for `AG-0` ADR review, `contracts/` untouched):**
  1. **`CR-B1-01` (`error_catalog.json` + `openapi-v1.yaml`):** Add canonical `INVALID_REQUEST` (`retryable: false, fallback_offline: false`) & `BadRequest400` response for schema/body validation errors (currently temporarily returns `NET_TLS_OR_HTTP_ERROR` with `retryable=false, fallback_offline=false` matching `sim-mock/navi-mock-api/server.py:132`).
  2. **`CR-B1-02` (`openapi-v1.yaml`):** Declare explicit `'401': Unauthorized401` on `POST /v1/route` (and other `deviceToken`-secured endpoints) + document `[Arrive(14), WalkLastMile(15)]` step ordering for `AG-2` parity.
- **Out-of-Scope Debt Spotted:** None (existing `D-007`/`D-008` remain tracked in `DEBT.md`).
