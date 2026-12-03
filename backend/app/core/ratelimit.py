"""Tiny in-memory attempt limiter (single server process).

For several server processes/machines, replace with Redis later.
"""
import threading
import time
from collections import defaultdict, deque

from app.core.config import get_settings


class AttemptLimiter:
    def __init__(self, max_attempts: int, window_seconds: int) -> None:
        self.max_attempts = max_attempts
        self.window_seconds = window_seconds
        self._hits: dict[str, deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def _prune(self, key: str, now: float) -> deque[float]:
        q = self._hits[key]
        while q and now - q[0] > self.window_seconds:
            q.popleft()
        if not q:
            self._hits.pop(key, None)
            return deque()
        return q

    def is_blocked(self, key: str) -> bool:
        with self._lock:
            return len(self._prune(key, time.monotonic())) >= self.max_attempts

    def hit(self, key: str) -> None:
        with self._lock:
            now = time.monotonic()
            self._prune(key, now)
            self._hits[key].append(now)

    def reset(self, key: str | None = None) -> None:
        with self._lock:
            if key is None:
                self._hits.clear()
            else:
                self._hits.pop(key, None)


_s = get_settings()
login_limiter = AttemptLimiter(_s.login_max_attempts, _s.login_window_seconds)
register_limiter = AttemptLimiter(10, 3600)
