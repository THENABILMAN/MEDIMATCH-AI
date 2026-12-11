from functools import lru_cache
from typing import Any

import httpx
from postgrest import SyncPostgrestClient
from supabase import ClientOptions, create_client

from app.core.config import settings


def _options() -> ClientOptions:
    return ClientOptions(
        postgrest_client_timeout=settings.SUPABASE_TIMEOUT_SECONDS,
        storage_client_timeout=int(settings.SUPABASE_TIMEOUT_SECONDS * 3),
    )


def any_contains_filter(column: str, values: list[str]) -> str:
    """A PostgREST or() filter matching rows whose column contains any of the values."""
    return ",".join(f"{column}.ilike.{contains_pattern(v)}" for v in values)


MAX_SEARCH_WORDS = 5


def search_words(text: str | None) -> list[str]:
    """The words of a free-text search. Characters that would break a PostgREST or() go."""
    if not text:
        return []
    cleaned = "".join(" " if ch in ',()"' else ch for ch in text)
    return [w for w in cleaned.split() if w][:MAX_SEARCH_WORDS]


def contains_pattern(text: str) -> str:
    """Builds a case-insensitive "contains" pattern that matches user text literally.

    PostgREST turns every * into %, so an escaped * ends up matching a literal %.
    """
    escaped = text.strip()
    for char in ("\\", "%", "_", "*"):
        escaped = escaped.replace(char, f"\\{char}")
    return f"%{escaped}%"


@lru_cache
def get_supabase_client() -> Any:
    """Returns a Supabase client configured with the public anon key (respects RLS)."""
    if not settings.SUPABASE_URL or not settings.SUPABASE_ANON_KEY:
        return None
    return create_client(settings.SUPABASE_URL, settings.SUPABASE_ANON_KEY, _options())


def create_auth_client() -> Any:
    """A throwaway client for signing in. A shared one would keep that user's session."""
    if not settings.SUPABASE_URL or not settings.SUPABASE_ANON_KEY:
        return None
    return create_client(settings.SUPABASE_URL, settings.SUPABASE_ANON_KEY)


@lru_cache
def _shared_http() -> httpx.Client:
    """One pool of open connections to the database for every signed-in request.

    A new client for each request paid a fresh TLS handshake, several round trips to a database
    about 300 ms away. Each request still sends its own caller's token in its own headers.
    """
    return httpx.Client(
        base_url=f"{settings.SUPABASE_URL}/rest/v1",
        timeout=settings.SUPABASE_TIMEOUT_SECONDS,
        limits=httpx.Limits(max_connections=50, max_keepalive_connections=20),
        http2=False,
    )


def create_user_client(token: str) -> Any:
    """A database client acting as the caller, so their RLS policies apply. Close after use."""
    client = SyncPostgrestClient(
        f"{settings.SUPABASE_URL}/rest/v1",
        headers={"apikey": settings.SUPABASE_ANON_KEY, "Authorization": f"Bearer {token}"},
        http_client=_shared_http(),
    )
    # Closing this client must not close the shared pool
    client._owns_session = False
    return client


@lru_cache
def get_supabase_admin_client() -> Any:
    """Returns a Supabase client configured with the service role key (bypasses RLS).

    WARNING: Only use this on the backend for administrative operations,
    user creation, and trusted audit logging. Never expose service role key to clients.
    """
    if not settings.SUPABASE_URL or not settings.SUPABASE_SERVICE_ROLE_KEY:
        return None
    return create_client(settings.SUPABASE_URL, settings.SUPABASE_SERVICE_ROLE_KEY, _options())
