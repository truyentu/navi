# LANE_BACKEND Status — Wave 1 (Updated: 2026-12-18)
- **Owner / Scope:** `AG-1` — Backend & VN Data (`M09`)
- **Branch / Base:** `lane/backend` (from `contracts-v1.0.0` @ `f7acb7e`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-1` → **PASS (9/9, 0 violations)**
- **Completed Units:**
  - **`M1-B1` (`Risk: R3` @ `d32a2e0`, awaiting owner R3 sign-off):** `POST /v1/route` + `GET /healthz`, `Valhalla-VN 3.9.2` Compose, Anti-ZigZag (`≤ 1.05×`), 3-Tier Anti-442 (`35m→150m→400m` + `WalkLastMile`). Verified `13/13` contract/soak tests, `50/50` VN routes (`0` 442, `0` motorway/tunnel/elevated, `min_traced_edges=25`), `brand-spec-reviewer` & `brand-code-reviewer` **PASS**.
  - **`M1-B2` (`Risk: R2`, R2 PASS):** `GET /v1/search` (`Meilisearch CE v1.60.2`, `đ/Đ/Ð/ð → d`, multi-slash alleys, `63↔34` `include_legacy_63`), shared CGNAT-safe `backend/api/rate_limit.py` (`X-Device-Token` blake2s LRU, `0` IPv4 ban), `backend/tiles/martin.yaml` (`0` Google Maps geocoding/cache).
    - **Verification:** `pytest backend/tests/ -v` (**24/24 PASS**); `run_poc_d1.py --meili-url http://127.0.0.1:7700` (**500q**, `Recall@5=90.2%`, `P95=60.7ms`); direct `GET /v1/search` 500q (**`Recall@5=90.2%`**, **`P50=14.6ms`**, **`P95=24.8ms < 120ms`**, `0` HTTP errors, `include_legacy_63=false` strips field, `Cho Ben Thanh` zero false legacy; artifacts in `debug_output/m1_b2_{poc_d1_meili,api_500_search}.json`); `brand-spec-reviewer` & `brand-code-reviewer` **PASS**.
- **Runtime Note:** Uses `starlette==1.10.0` + `pydantic==2.13.4` + `httpx==0.28.1` + `uvicorn==0.34.0` (MIT/BSD) because local `fastapi 0.115.6` conflicts with `starlette 1.10.0`.
- **In Progress / Next:** Ready for `M1-B3` (7 remaining OpenAPI endpoints, `backend/db/schema.sql`, unified 9/9 gateway wiring & shared `rate_limit.py` reuse).
- **Contract Change Requests (`CR` — for `AG-0` ADR review, `contracts/` untouched):**
  1. **`CR-B1-01` (`error_catalog.json` + `openapi-v1.yaml`):** Add canonical `INVALID_REQUEST` (`retryable: false, fallback_offline: false`) & `BadRequest400` for schema/query validation errors across `/v1/route`, `/v1/search`, and `M1-B3` endpoints.
  2. **`CR-B1-02` (`openapi-v1.yaml`):** Declare explicit `'401': Unauthorized401` on `deviceToken`-secured endpoints (`/v1/route`, `/v1/search`) + document `[Arrive(14), WalkLastMile(15)]` step ordering for `AG-2` parity.
- **Out-of-Scope Debt Spotted:** None (`D-007`/`D-008` remain tracked in `DEBT.md`).
