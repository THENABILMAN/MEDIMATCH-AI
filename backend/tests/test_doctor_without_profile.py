"""A doctor who has signed up but not filled in a profile sees empty lists, not errors."""

from unittest.mock import MagicMock

from fastapi import HTTPException

from app.models.enums import UserRole
from app.services import appointment_service, doctor_service


def no_profile(_user_id: str):
    raise HTTPException(status_code=404, detail="Doctor profile not found for this user")


def test_appointments_are_empty_before_the_profile_exists(monkeypatch):
    monkeypatch.setattr(appointment_service, "get_doctor_profile_by_user_id", no_profile)
    monkeypatch.setattr(appointment_service, "release_expired_holds", lambda: None)
    db = MagicMock()
    assert appointment_service.get_user_appointments("u1", UserRole.DOCTOR, None, db) == []
    db.table.return_value.select.return_value.range.assert_not_called()


def test_verification_history_is_empty_before_the_profile_exists(monkeypatch):
    monkeypatch.setattr(doctor_service, "get_doctor_profile_by_user_id", no_profile)
    assert doctor_service.get_verification_history("u1") == []


def test_other_errors_still_reach_the_caller(monkeypatch):
    def down(_user_id: str):
        raise HTTPException(status_code=503, detail="Database service unavailable")

    monkeypatch.setattr(doctor_service, "get_doctor_profile_by_user_id", down)
    try:
        doctor_service.get_verification_history("u1")
    except HTTPException as e:
        assert e.status_code == 503
    else:
        raise AssertionError("expected 503")


def test_credentials_are_empty_before_the_profile_exists(monkeypatch):
    monkeypatch.setattr(doctor_service, "get_doctor_profile_by_user_id", no_profile)
    assert doctor_service.list_my_credentials("u1", MagicMock()) == []
