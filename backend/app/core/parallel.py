"""Runs independent database reads at the same time.

The database is about 300 ms away, so five reads one after another take a second and a half.
Started together they take about as long as the slowest one.
"""

import threading
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any

# Calls made from a request use the first pool, and calls made inside those use the second.
# A pool never waits on its own threads, so it can never block itself.
_pools = (
    ThreadPoolExecutor(max_workers=32, thread_name_prefix="db"),
    ThreadPoolExecutor(max_workers=32, thread_name_prefix="db-inner"),
)
_depth = threading.local()


def _at(depth: int, call: Callable[[], Any]) -> Any:
    _depth.value = depth
    try:
        return call()
    finally:
        _depth.value = 0


def together(*calls: Callable[[], Any]) -> list[Any]:
    """Each call's result, in order. The first error is raised once every call has finished."""
    depth = getattr(_depth, "value", 0)
    if len(calls) < 2 or depth >= len(_pools):
        return [call() for call in calls]
    futures = [_pools[depth].submit(_at, depth + 1, call) for call in calls]
    for future in futures:
        error = future.exception()
        if error is not None:
            raise error
    return [f.result() for f in futures]
