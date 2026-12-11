"""Short-lived memory of signed-in users, so each request does not ask Supabase again.

The database is about 300 ms away. Without this, every signed-in request first checked its token
with Supabase Auth and then loaded the profile, before doing any work. Chats refresh every few
seconds, so that overhead was most of the wait. Anything that changes a profile forgets it here.
"""

import threading
import time
from typing import Any

_lock = threading.Lock()
_tokens: dict[str, tuple[float, dict[str, Any]]] = {}
_profiles: dict[str, tuple[float, Any]] = {}
MAX_ENTRIES = 5000


def _get(store: dict[str, tuple[float, Any]], key: str) -> Any | None:
    with _lock:
        hit = store.get(key)
        if hit is None:
            return None
        if hit[0] < time.monotonic():
            store.pop(key, None)
            return None
        return hit[1]


def _put(store: dict[str, tuple[float, Any]], key: str, value: Any, seconds: float) -> None:
    if seconds <= 0:
        return
    with _lock:
        if len(store) >= MAX_ENTRIES:
            now = time.monotonic()
            for stale in [k for k, (until, _v) in store.items() if until < now]:
                store.pop(stale, None)
            if len(store) >= MAX_ENTRIES:
                store.clear()
        store[key] = (time.monotonic() + seconds, value)


def cached_token(token: str) -> dict[str, Any] | None:
    return _get(_tokens, token)


def remember_token(token: str, payload: dict[str, Any], seconds: float) -> None:
    _put(_tokens, token, payload, seconds)


def cached_profile(user_id: str) -> Any | None:
    return _get(_profiles, user_id)


def remember_profile(user_id: str, profile: Any, seconds: float) -> None:
    _put(_profiles, user_id, profile, seconds)


def forget_profile(user_id: str | None = None) -> None:
    """Forgets one user's profile, or everyone's when no user is given."""
    with _lock:
        if user_id is None:
            _profiles.clear()
        else:
            _profiles.pop(str(user_id), None)


def forget_all() -> None:
    with _lock:
        _tokens.clear()
        _profiles.clear()


def forgets_profiles(func: Any) -> Any:
    """Marks a function that changes profiles, roles or doctor details. Afterwards, every
    remembered profile is dropped, so the next request reads the change."""
    import functools

    @functools.wraps(func)
    def wrapper(*args: Any, **kwargs: Any) -> Any:
        try:
            return func(*args, **kwargs)
        finally:
            forget_profile()

    return wrapper
