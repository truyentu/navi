"""Self-hosted Meilisearch CE v1.60.2 client for VN search (zero external geocoding cache)."""

from __future__ import annotations

import json
import math
import os
from typing import Any

import httpx

from backend.search.vn_normalizer import (
    NormalizedQuery,
    normalize_search_query,
    resolve_legacy_province,
    rewrite_legacy_to_34,
)

DEFAULT_MEILI_URL = "http://127.0.0.1:7700"
DEFAULT_MEILI_INDEX = "vn_places"
ATTRIBUTES_34_ONLY = ["name_ascii", "name", "street", "province_new"]


class SearchUnavailableError(Exception):
    """Raised when Meilisearch times out, returns non-200, or emits malformed payloads."""

    def __init__(self, error_code: str = "NET_SERVER_ERROR", retry_after_s: int = 5) -> None:
        super().__init__(f"Search unavailable ({error_code})")
        self.error_code, self.retry_after_s = error_code, retry_after_s


def _reject_non_finite(token: str) -> None:
    raise ValueError(f"Non-finite JSON constant: {token}")


def _as_str(val: Any) -> str:
    if isinstance(val, str):
        return val.strip()
    if isinstance(val, int) and not isinstance(val, bool):
        return str(val)
    return ""


def _finite_coord(val: Any, lo: float, hi: float) -> float | None:
    if isinstance(val, bool) or val is None or val == "":
        return None
    try:
        num = float(val)
    except (TypeError, ValueError):
        return None
    return num if (math.isfinite(num) and lo <= num <= hi) else None


def _hit_to_search_item(hit: dict[str, Any], norm: NormalizedQuery, include_legacy_63: bool) -> dict[str, Any] | None:
    doc_id = _as_str(hit.get("id"))
    name = _as_str(hit.get("name"))
    if not name:
        name = " ".join(s for s in (_as_str(hit.get("housenumber")), _as_str(hit.get("street"))) if s).strip()
    prov_34 = _as_str(hit.get("province_new")) or _as_str(hit.get("province_34"))
    geo = hit.get("_geo") if isinstance(hit.get("_geo"), dict) else {}
    lat = _finite_coord(hit.get("lat"), -90.0, 90.0)
    if lat is None:
        lat = _finite_coord(geo.get("lat"), -90.0, 90.0)
    lon = _finite_coord(hit.get("lon"), -180.0, 180.0)
    if lon is None:
        lon = _finite_coord(geo.get("lng"), -180.0, 180.0)
    if not doc_id or not name or not prov_34 or lat is None or lon is None:
        return None
    item: dict[str, Any] = {"id": doc_id, "name": name, "province_34": prov_34, "lat": round(lat, 6), "lon": round(lon, 6)}
    raw_legacy = _as_str(hit.get("province_legacy")) or None
    legacy = resolve_legacy_province(
        prov_34, raw_legacy,
        matched_legacy_63=norm.matched_legacy_63,
        mapped_province_34=norm.mapped_province_34,
        include_legacy_63=include_legacy_63,
    )
    if legacy:
        item["legacy_province_63"] = legacy
    return item


class MeiliSearchClient:
    """Thin HTTP client for self-hosted Meilisearch CE VN places index."""

    def __init__(
        self,
        base_url: str | None = None,
        index_name: str | None = None,
        api_key: str | None = None,
        timeout_s: float = 3.0,
        transport: httpx.BaseTransport | None = None,
    ) -> None:
        self.base_url = (base_url or os.getenv("MEILI_URL") or DEFAULT_MEILI_URL).rstrip("/")
        self.index_name = index_name or os.getenv("MEILI_INDEX") or DEFAULT_MEILI_INDEX
        key = api_key if api_key is not None else (os.getenv("MEILI_API_KEY") or "")
        headers = {"Authorization": f"Bearer {key}"} if key else {}
        self._client = httpx.Client(base_url=self.base_url, headers=headers, timeout=timeout_s, transport=transport)

    def close(self) -> None:
        self._client.close()

    def _post_search(self, body: dict[str, Any]) -> list[dict[str, Any]]:
        try:
            resp = self._client.post(f"/indexes/{self.index_name}/search", json=body)
        except httpx.TimeoutException as exc:
            raise SearchUnavailableError("NET_TIMEOUT", retry_after_s=3) from exc
        except httpx.HTTPError as exc:
            raise SearchUnavailableError("NET_SERVER_ERROR", retry_after_s=5) from exc
        if resp.status_code != 200:
            raise SearchUnavailableError("NET_SERVER_ERROR", retry_after_s=5)
        try:
            data = json.loads(resp.text, parse_constant=_reject_non_finite)
        except ValueError as exc:
            raise SearchUnavailableError("NET_SERVER_ERROR", retry_after_s=5) from exc
        if not isinstance(data, dict) or not isinstance(data.get("hits"), list):
            raise SearchUnavailableError("NET_SERVER_ERROR", retry_after_s=5)
        return data["hits"]

    def search(
        self,
        raw_q: str,
        *,
        lat: float | None = None,
        lon: float | None = None,
        limit: int = 5,
        include_legacy_63: bool = True,
    ) -> dict[str, Any]:
        """Execute Vietnamese search against Meilisearch and map results to SearchResponse."""
        norm = normalize_search_query(raw_q, include_legacy_63=include_legacy_63)
        payload: dict[str, Any] = {"q": norm.search_q, "limit": int(limit)}
        if lat is not None and lon is not None:
            payload["sort"] = [f"_geoPoint({lat},{lon}):asc"]
        if not include_legacy_63:
            payload["attributesToSearchOn"] = list(ATTRIBUTES_34_ONLY)
        hits = self._post_search(payload)
        if not hits and include_legacy_63 and norm.matched_legacy_63 and norm.mapped_province_34:
            rewritten = rewrite_legacy_to_34(norm.search_q, norm.matched_legacy_63, norm.mapped_province_34)
            if rewritten != norm.search_q:
                hits = self._post_search({**payload, "q": rewritten})
        items: list[dict[str, Any]] = []
        for raw_hit in hits:
            if not isinstance(raw_hit, dict):
                continue
            mapped = _hit_to_search_item(raw_hit, norm, include_legacy_63)
            if mapped is not None:
                items.append(mapped)
        return {"items": items[: int(limit)]}
