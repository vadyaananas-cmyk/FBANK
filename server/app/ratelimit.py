"""Простейшая защита от подбора паролей (в памяти процесса)."""
import time
from collections import defaultdict, deque
from fastapi import HTTPException

_events: dict[str, deque] = defaultdict(deque)


def _prune(q: deque, window: float) -> None:
    cutoff = time.monotonic() - window
    while q and q[0] < cutoff:
        q.popleft()


def hit(key: str, limit: int, window: float) -> None:
    """Засчитывает попытку; если лимит превышен — ошибка 429."""
    q = _events[key]
    _prune(q, window)
    if len(q) >= limit:
        raise HTTPException(429, "Too many attempts. Try again later.")
    q.append(time.monotonic())


def count(key: str, window: float) -> int:
    q = _events[key]
    _prune(q, window)
    return len(q)


def add(key: str) -> None:
    _events[key].append(time.monotonic())


def reset(key: str) -> None:
    _events.pop(key, None)
