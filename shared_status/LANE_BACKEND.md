# LANE_BACKEND Status — Wave 1 (Updated: 2026-12-18)
- **Owner / Scope:** `AG-1` — Backend & VN Data (`M09`)
- **Branch / Base:** `lane/backend` (from `contracts-v1.0.0` @ `f7acb7e`)
- **Gate Result:** `python scripts/gate_local.py --strict --lane=AG-1` → **PASS (9/9, 0 violations)**
- **Completed Units (3/3 Wave 1):**
  - **`M1-B1` (`Risk: R3` @ `d32a2e0`, awaiting owner R3 sign-off):** `POST /v1/route` + `GET /healthz`, `Valhalla-VN 3.9.2` Compose, Anti-ZigZag (`≤ 1.05×`), 3-Tier Anti-442 (`35m→150m→400m` + `WalkLastMile`). Verified `13/13` tests, `50/50` VN routes (`0` 442, `0` motorway/tunnel/elevated, `min_traced_edges=25`), R3 reviewers **PASS**.
  - **`M1-B2` (`Risk: R2` @ `c3cf4ec`, R2 PASS):** `GET /v1/search` (`Meilisearch CE v1.60.2`, `đ/Đ/Ð/ð → d`, multi-slash alleys, `63↔34` `include_legacy_63`), shared CGNAT-safe `backend/api/rate_limit.py`, `backend/tiles/martin.yaml` (`0` Google Maps geocoding/cache). Verified `500q` live (`Recall@5=90.2%`, `P50=14.6ms`, `P95=24.8ms < 120ms`), R2 reviewers **PASS**.
  - **`M1-B3` (`Risk: R2`, R2 PASS):** `backend/db/schema.sql` (`76L ≤ 200L`), `backend/api/{signing.py,auth_router.py,entitlements_router.py,packs_router.py,community_router.py,app.py}` phủ đủ **9/9 endpoint** `openapi-v1.yaml` (34-province R2 manifest, 7-day non-IAP trial without Play Integrity + anti-takeover/anti-reset guards, silent refresh rotation + replay family revocation, `3.1.3(b)` entitlements, pins, `<500KB` speedcam delta, device overrides ký SHA-256 + Ed25519 thật); refactored `backend/routing/app.py` dùng chung `rate_limit.py`. Verified `pytest backend/tests/ -v` (**29/29 PASS**), `brand-spec-reviewer` & `brand-code-reviewer` **PASS**.
- **Runtime Note:** Uses `starlette==1.10.0`, `pydantic==2.13.4`, `httpx==0.28.1`, `uvicorn==0.34.0`, `cryptography==44.0.0` (MIT/BSD/Apache-2.0) because local `fastapi 0.115.6` conflicts with `starlette 1.10.0`.
- **In Progress / Next:** **AG-1 Wave 1 COMPLETE (3/3 units, 9/9 OpenAPI v1 endpoints)** — ready to open Wave 1 PR to `AG-0` (pending owner R3 sign-off on `M1-B1`).
- **Contract Change Requests (`CR` — for `AG-0` ADR review, `contracts/` untouched):**
  1. **`CR-B1-01` (`error_catalog.json` + `openapi-v1.yaml`):** Add canonical `INVALID_REQUEST` (`retryable: false, fallback_offline: false`) & `BadRequest400` for schema/query validation across all endpoints.
  2. **`CR-B1-02` (`openapi-v1.yaml`):** Declare explicit `'401'`/`'429'`/`'503'` responses on all `deviceToken`-secured endpoints, clarify opaque bearer token (clients should not decode JWT locally), and document `[Arrive(14), WalkLastMile(15)]` step order for `AG-2`.
  3. **`CR-B3-01` (`openapi-v1.yaml`, M2 hardening):** Require verifiable IdP token (Sign in with Apple / Google / Huawei) on multi-device `3.1.3(b)` account linking; current `v1.0.0` fails closed (`401`) if a second `device_id` claims an existing `account_id`.
- **Out-of-Scope Debt Spotted:** None (`D-007`/`D-008` remain tracked in `DEBT.md`).
