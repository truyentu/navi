"""Unified ASGI gateway wiring all 9/9 endpoints of contracts/api/openapi-v1.yaml."""

from __future__ import annotations

import os
from contextlib import asynccontextmanager

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

from backend.api.auth_router import create_auth_routes
from backend.api.community_router import create_community_routes
from backend.api.entitlements_router import create_entitlements_routes
from backend.api.packs_router import create_packs_routes
from backend.api.rate_limit import DeviceTokenRateLimiter
from backend.api.signing import BackendStore, Ed25519Signer, api_error
from backend.routing.app import create_route_routes
from backend.routing.valhalla_client import ValhallaClient
from backend.search.meili_client import MeiliSearchClient
from backend.search.router import create_search_routes


def create_gateway_app(
    *, db_path: str | None = None, signer: Ed25519Signer | None = None,
    valhalla_client: ValhallaClient | None = None, meili_client: MeiliSearchClient | None = None,
    rate_limit_max: int | None = None, rate_limit_window_s: int | None = None, rate_limit_max_buckets: int = 10_000,
) -> Starlette:
    """Build unified navi2 API covering all 9 OpenAPI v1 endpoints + shared CGNAT limiter."""
    store = BackendStore(db_path or os.getenv("NAVI_DB_PATH") or ":memory:")
    ed_signer = signer or Ed25519Signer.from_env()
    owns_v, vclient = valhalla_client is None, valhalla_client or ValhallaClient()
    owns_m, mclient = meili_client is None, meili_client or MeiliSearchClient()
    max_req = rate_limit_max if rate_limit_max is not None else int(os.getenv("NAVI_RATE_LIMIT_MAX", "60"))
    win_s = rate_limit_window_s if rate_limit_window_s is not None else int(os.getenv("NAVI_RATE_LIMIT_WINDOW_S", "60"))
    limiter = DeviceTokenRateLimiter(max_requests=max_req, window_s=win_s, max_buckets=rate_limit_max_buckets)

    @asynccontextmanager
    async def _lifespan(_app: Starlette):
        try:
            yield
        finally:
            store.close()
            if owns_v:
                vclient.close()
            if owns_m:
                mclient.close()

    routes: list[Route] = [
        Route("/healthz", lambda _r: JSONResponse({"status": "ok"}), methods=["GET"]),
        *create_route_routes(vclient, limiter), *create_search_routes(mclient, limiter),
        *create_packs_routes(store, ed_signer, limiter), *create_auth_routes(store, limiter),
        *create_entitlements_routes(store, limiter), *create_community_routes(store, ed_signer, limiter),
    ]
    async def _unhandled(_req: Request, _exc: Exception) -> JSONResponse:
        return api_error(503, "NET_SERVER_ERROR", retryable=True, fallback_offline=True, retry_after_s=5)

    app_inst = Starlette(routes=routes, lifespan=_lifespan, exception_handlers={Exception: _unhandled})
    app_inst.state.rate_limiter, app_inst.state.store, app_inst.state.signer = limiter, store, ed_signer
    return app_inst


app = create_gateway_app()
