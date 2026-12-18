"""Shared CGNAT-safe per-device-token rate limiter (NEVER bans by IPv4/X-Forwarded-For)."""

from __future__ import annotations

import hashlib
import math
import threading
import time
from collections import OrderedDict, deque
from typing import Mapping

MAX_DEVICE_TOKEN_LEN = 256


def extract_device_token(headers: Mapping[str, str]) -> str | None:
    """Return validated X-Device-Token (1..256 chars) case-insensitively, or None."""
    raw = headers.get("X-Device-Token") or headers.get("x-device-token")
    if raw is None:
        raw = next((v for k, v in headers.items() if k.lower() == "x-device-token"), "")
    token = raw.strip()
    if not token or len(token) > MAX_DEVICE_TOKEN_LEN:
        return None
    return token


class DeviceTokenRateLimiter:
    """CGNAT-safe O(1) LRU-bounded sliding-window limiter keyed by X-Device-Token blake2s hash."""

    def __init__(self, max_requests: int = 60, window_s: int = 60, max_buckets: int = 10_000) -> None:
        self.max_requests = max(1, int(max_requests))
        self.window_s = max(1, int(window_s))
        self.max_buckets = max(1, int(max_buckets))
        self._buckets: OrderedDict[bytes, deque[float]] = OrderedDict()
        self._lock = threading.Lock()

    def allow(self, device_token: str) -> tuple[bool, int]:
        """Return (allowed, retry_after_s) strictly scoped to the given device token."""
        key = hashlib.blake2s(device_token.encode("utf-8"), digest_size=16).digest()
        with self._lock:
            now = time.monotonic()
            cutoff = now - self.window_s
            bucket = self._buckets.get(key)
            if bucket is None:
                while len(self._buckets) >= self.max_buckets:
                    self._buckets.popitem(last=False)
                bucket = self._buckets[key] = deque()
            else:
                self._buckets.move_to_end(key)
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()
            if len(bucket) >= self.max_requests:
                return False, max(1, int(math.ceil(self.window_s - (now - bucket[0]))))
            bucket.append(now)
            return True, 0
