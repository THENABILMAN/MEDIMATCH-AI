"""The short memory of checked tokens and loaded profiles in app/core/cache.py."""

import base64
import json
import time
from unittest.mock import MagicMock

import pytest
from fastapi import HTTPException

from app.core import cache, security
from app.core.config import settings
from app.services import profile_service


def token_expiring_in(seconds: float) -> str:
    claims = base64.urlsafe_b64encode(json.dumps({"exp": time.time() + seconds}).encode()).decode()
    return f"header.{claims.rstrip('=')}.signature"


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    cache.forget_all()
    monkeypatch.setattr(settings, "TOKEN_CACHE_SECONDS", 60.0)
    monkeypatch.setattr(settings, "PROFILE_CACHE_SECONDS", 15.0)
    yield
    cache.forget_all()


def supabase_confirming(user_id: str) -> MagicMock:
    client = MagicMock()
    client.auth.get_user.return_value.user.id = user_id
    client.auth.get_user.return_value.user.email = "a@b.test"
    client.auth.get_user.return_value.user.user_metadata = {}
    client.auth.get_user.return_value.user.app_metadata = {}
    return client


def test_a_checked_token_is_not_checked_again(monkeypatch):
    client = supabase_confirming("u1")
    monkeypatch.setattr(security, "get_supabase_client", lambda: client)
    token = token_expiring_in(3600)
    assert security.verify_supabase_token(token)["sub"] == "u1"
    assert security.verify_supabase_token(token)["sub"] == "u1"
    assert client.auth.get_user.call_count == 1


def test_a_token_about_to_expire_is_not_remembered_past_its_expiry(monkeypatch):
    client = supabase_confirming("u1")
    monkeypatch.setattr(security, "get_supabase_client", lambda: client)
    token = token_expiring_in(-5)
    security.verify_supabase_token(token)
    security.verify_supabase_token(token)
    assert client.auth.get_user.call_count == 2


def test_a_rejected_token_is_never_remembered(monkeypatch):
    client = MagicMock()
    client.auth.get_user.return_value = None
    monkeypatch.setattr(security, "get_supabase_client", lambda: client)
    for _ in range(2):
        with pytest.raises(HTTPException):
            security.verify_supabase_token(token_expiring_in(3600))
    assert client.auth.get_user.call_count == 2


def test_a_profile_is_remembered_and_forgotten_after_a_change(monkeypatch):
    loads = []

    def load(user_id, email=None):
        loads.append(user_id)
        return profile_service.UserMeResponse(
            id=user_id, email=email, role="patient", full_name=f"v{len(loads)}"
        )

    monkeypatch.setattr(profile_service, "_load_user_profile", load)
    assert profile_service.get_user_profile("u1", "a@b.test").full_name == "v1"
    assert profile_service.get_user_profile("u1", "a@b.test").full_name == "v1"
    assert len(loads) == 1

    @cache.forgets_profiles
    def change_role():
        return None

    change_role()
    assert profile_service.get_user_profile("u1", "a@b.test").full_name == "v2"


def test_a_caller_cannot_change_the_remembered_profile(monkeypatch):
    monkeypatch.setattr(
        profile_service,
        "_load_user_profile",
        lambda user_id, email=None: profile_service.UserMeResponse(
            id=user_id, role="patient", full_name="Rima"
        ),
    )
    first = profile_service.get_user_profile("u1")
    first.full_name = "changed"
    assert profile_service.get_user_profile("u1").full_name == "Rima"


def test_a_shared_pool_is_not_closed_by_one_request(monkeypatch):
    from app.core.supabase import _shared_http, create_user_client

    monkeypatch.setattr(settings, "SUPABASE_URL", "http://db.test")
    _shared_http.cache_clear()
    try:
        first, second = create_user_client("A"), create_user_client("B")
        assert first.session is second.session
        assert first.headers["Authorization"] == "Bearer A"
        assert second.headers["Authorization"] == "Bearer B"
        first.aclose()
        assert not _shared_http().is_closed
    finally:
        _shared_http().close()
        _shared_http.cache_clear()
