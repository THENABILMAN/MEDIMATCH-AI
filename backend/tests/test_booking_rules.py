"""Booking rules, database integrity and timezone handling."""

import concurrent.futures
import uuid
from datetime import date
from pathlib import Path

import psycopg2
import pytest
from conftest import (
    STACK,
    confirm_appointment,
    create_mock_jwt,
    dhaka_day,
    next_serial_day,
    open_chamber_now,
)

from app.core.config import settings
from app.models.enums import UserRole
from app.run_migrations import apply_migrations
from app.search.recommend import _generate_safe_explanation

DOCTOR_USER = "a0000000-0000-0000-0000-000000000003"
DOCTOR_ID = "d0000000-0000-0000-0000-000000000000"
SUSPENDED = "d2000000-0000-0000-0000-000000000009"


def sql(query: str, params: tuple = ()):
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def headers(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def doctor_headers() -> dict:
    return headers(
        create_mock_jwt(DOCTOR_USER, "d@tests.invalid", UserRole.DOCTOR, "Dr. Tanvir Hasan")
    )


@pytest.fixture
def patient() -> dict:
    user_id = str(uuid.uuid4())
    return {
        "id": user_id,
        "headers": headers(create_mock_jwt(user_id, "p@tests.invalid", UserRole.PATIENT, "Pat")),
    }


def book(client, who: dict, doctor_id: str = DOCTOR_ID, day: str | None = None):
    return client.post(
        "/appointments",
        headers=who["headers"],
        json={"doctor_id": doctor_id, "visit_date": day or next_serial_day()},
    )


def other_doctor() -> dict:
    other_id = str(uuid.uuid4())
    token = create_mock_jwt(other_id, "o@tests.invalid", UserRole.DOCTOR, "Dr. Other")
    sql("INSERT INTO public.doctor_profiles (user_id, city) VALUES (%s, 'Dhaka')", (other_id,))
    return headers(token)


def test_cannot_complete_an_appointment_before_the_chamber_opens(client, doctor_headers, patient):
    appointment = book(client, patient).json()
    confirm_appointment(client, appointment["id"], patient["headers"])
    res = client.post(f"/appointments/{appointment['id']}/complete", headers=doctor_headers)
    assert res.status_code == 400


def test_cannot_complete_twice(client, doctor_headers, patient):
    appointment = book(client, patient).json()
    confirm_appointment(client, appointment["id"], patient["headers"])
    open_chamber_now(appointment["id"])
    url = f"/appointments/{appointment['id']}/complete"
    assert client.post(url, headers=doctor_headers).status_code == 200
    assert client.post(url, headers=doctor_headers).status_code == 400


def test_cannot_cancel_once_the_chamber_has_opened(client, patient):
    appointment = book(client, patient).json()
    open_chamber_now(appointment["id"])
    res = client.post(
        f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={}
    )
    assert res.status_code == 400


def test_stranger_learns_nothing_from_a_finished_appointment(client, doctor_headers, patient):
    appointment = book(client, patient).json()
    confirm_appointment(client, appointment["id"], patient["headers"])
    open_chamber_now(appointment["id"])
    client.post(f"/appointments/{appointment['id']}/complete", headers=doctor_headers)

    stranger = headers(
        create_mock_jwt(str(uuid.uuid4()), "s@tests.invalid", UserRole.PATIENT, "Str")
    )
    res = client.post(f"/appointments/{appointment['id']}/cancel", headers=stranger, json={})
    assert res.status_code == 403


def test_simultaneous_cancels_succeed_only_once(patient):
    from fastapi.testclient import TestClient

    from app.main import app

    client = TestClient(app)
    appointment = book(client, patient).json()
    url = f"/appointments/{appointment['id']}/cancel"
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        codes = list(
            pool.map(
                lambda _: client.post(url, headers=patient["headers"], json={}).status_code,
                range(8),
            )
        )
    assert codes.count(200) == 1
    assert set(codes) == {200, 400}


def test_after_cancelling_the_patient_can_take_a_new_serial_that_day(client, patient):
    day = next_serial_day()
    first = book(client, patient, day=day).json()
    client.post(f"/appointments/{first['id']}/cancel", headers=patient["headers"], json={})
    again = book(client, patient, day=day)
    assert again.status_code == 201
    assert again.json()["serial_no"] > first["serial_no"]


def test_active_bookings_are_limited_per_patient(client, patient):
    codes = [book(client, patient).status_code for _ in range(settings.MAX_ACTIVE_BOOKINGS + 1)]
    assert codes[:-1] == [201] * settings.MAX_ACTIVE_BOOKINGS
    assert codes[-1] == 409


def test_a_cancelled_visit_keeps_its_serial_and_time(client, patient):
    appointment = book(client, patient).json()
    client.post(f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={})
    listed = client.get("/appointments/me", headers=patient["headers"]).json()
    match = next(row for row in listed if row["id"] == appointment["id"])
    assert match["serial_no"] == appointment["serial_no"]
    assert match["start_time"] == appointment["start_time"]


def test_a_plan_keeps_dhaka_times_as_given(client):
    doctor = other_doctor()
    res = client.put(
        "/doctors/me/schedule",
        headers=doctor,
        json={"days": [{"weekday": 0, "start_time": "16:30", "max_serials": 10}]},
    )
    assert res.status_code == 200
    assert res.json()["days"][0]["start_time"].startswith("16:30")


def test_match_reasons_state_the_specialty_and_experience_only():
    text = _generate_safe_explanation(["Neurology"], 10)
    assert text == "Specializes in Neurology, with 10 years of clinical experience."


def test_audit_logs_cannot_be_changed_even_by_the_service_role():
    row = sql("INSERT INTO public.audit_logs (action, target_type) VALUES ('T', 't') RETURNING id")[
        0
    ][0]
    with pytest.raises(psycopg2.Error):
        sql("UPDATE public.audit_logs SET action = 'X' WHERE id = %s", (row,))
    with pytest.raises(psycopg2.Error):
        sql("DELETE FROM public.audit_logs WHERE id = %s", (row,))


def test_a_patient_with_appointments_cannot_be_hard_deleted(client, patient):
    book(client, patient)
    with pytest.raises(psycopg2.Error):
        sql("DELETE FROM auth.users WHERE id = %s", (patient["id"],))


def test_updated_at_moves_when_a_row_changes(client, patient):
    appointment = book(client, patient).json()
    client.post(f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={})
    created, updated = sql(
        "SELECT created_at, updated_at FROM public.appointments WHERE id = %s", (appointment["id"],)
    )[0]
    assert updated > created


@pytest.fixture
def scratch_db():
    name = f"migrations_{uuid.uuid4().hex[:8]}"
    admin = psycopg2.connect(STACK["DB_URL"])
    admin.autocommit = True
    admin.cursor().execute(f"CREATE DATABASE {name}")
    yield STACK["DB_URL"].rsplit("/", 1)[0] + f"/{name}"
    admin.cursor().execute(f"DROP DATABASE {name} WITH (FORCE)")
    admin.close()


def write(folder: Path, name: str, content: str) -> None:
    (folder / name).write_text(content, encoding="utf-8")


def versions(url: str) -> list:
    conn = psycopg2.connect(url)
    with conn, conn.cursor() as cur:
        cur.execute("SELECT version FROM public.schema_migrations ORDER BY version")
        rows = [r[0] for r in cur.fetchall()]
    conn.close()
    return rows


def test_each_migration_runs_once(scratch_db, tmp_path):
    write(tmp_path, "00001_a.sql", "CREATE TABLE a (id int);")
    write(tmp_path, "00002_b.sql", "CREATE TABLE b (id int);")
    assert apply_migrations(scratch_db, tmp_path) == ["00001_a.sql", "00002_b.sql"]
    assert apply_migrations(scratch_db, tmp_path) == []

    write(tmp_path, "00003_c.sql", "CREATE TABLE c (id int);")
    assert apply_migrations(scratch_db, tmp_path) == ["00003_c.sql"]
    assert versions(scratch_db) == ["00001_a.sql", "00002_b.sql", "00003_c.sql"]


def test_a_failed_migration_leaves_nothing_behind(scratch_db, tmp_path):
    write(tmp_path, "00001_good.sql", "CREATE TABLE good (id int);")
    write(tmp_path, "00002_bad.sql", "CREATE TABLE half (id int); SELECT broken FROM nowhere;")
    with pytest.raises(psycopg2.Error):
        apply_migrations(scratch_db, tmp_path)

    assert versions(scratch_db) == ["00001_good.sql"]
    conn = psycopg2.connect(scratch_db)
    with conn, conn.cursor() as cur:
        cur.execute("SELECT to_regclass('public.half')")
        assert cur.fetchone()[0] is None
    conn.close()


def test_baseline_marks_old_files_without_running_them(scratch_db, tmp_path):
    write(tmp_path, "00001_old.sql", "SELECT broken FROM nowhere;")
    write(tmp_path, "00002_new.sql", "CREATE TABLE fresh (id int);")
    assert apply_migrations(scratch_db, tmp_path, baseline="00001") == ["00002_new.sql"]
    assert versions(scratch_db) == ["00001_old.sql", "00002_new.sql"]


def test_an_existing_database_needs_a_baseline(scratch_db, tmp_path):
    conn = psycopg2.connect(scratch_db)
    with conn, conn.cursor() as cur:
        cur.execute("CREATE TABLE public.profiles (id int)")
    conn.close()
    write(tmp_path, "00001_a.sql", "CREATE TABLE a (id int);")
    with pytest.raises(RuntimeError):
        apply_migrations(scratch_db, tmp_path)


MISSING = "00000000-0000-0000-0000-000000000000"


def test_booking_a_missing_doctor_is_refused(client, patient):
    assert book(client, patient, doctor_id=MISSING).status_code == 400


def test_booking_a_past_day_is_refused(client, patient):
    assert book(client, patient, day=dhaka_day(-3)).status_code == 400


def test_booking_an_unapproved_doctor_is_refused(client, patient):
    assert book(client, patient, doctor_id=SUSPENDED).status_code == 400


def test_the_unique_index_answers_409_if_the_lock_is_ever_bypassed(monkeypatch):
    from unittest.mock import MagicMock

    from fastapi import HTTPException
    from postgrest import APIError

    from app.services import appointment_service

    broken = MagicMock()
    broken.rpc.return_value.execute.side_effect = APIError(
        {"code": "23505", "message": "duplicate"}
    )
    monkeypatch.setattr(appointment_service, "_get_client", lambda: broken)

    with pytest.raises(HTTPException) as exc:
        appointment_service.book_serial("p", "d", date.today())
    assert exc.value.status_code == 409


def test_other_database_errors_are_not_reported_as_conflicts(monkeypatch):
    from unittest.mock import MagicMock

    from postgrest import APIError

    from app.services import appointment_service

    broken = MagicMock()
    broken.rpc.return_value.execute.side_effect = APIError({"code": "XX000", "message": "boom"})
    monkeypatch.setattr(appointment_service, "_get_client", lambda: broken)

    with pytest.raises(APIError):
        appointment_service.book_serial("p", "d", date.today())


def test_an_empty_procedure_result_is_an_error(monkeypatch):
    from unittest.mock import MagicMock

    from fastapi import HTTPException

    from app.services import appointment_service

    empty = MagicMock()
    empty.rpc.return_value.execute.return_value.data = None
    monkeypatch.setattr(appointment_service, "_get_client", lambda: empty)

    with pytest.raises(HTTPException) as exc:
        appointment_service.book_serial("p", "d", date.today())
    assert exc.value.status_code == 500


def test_cancelling_a_missing_appointment_is_404(client, patient):
    res = client.post(f"/appointments/{MISSING}/cancel", headers=patient["headers"], json={})
    assert res.status_code == 404


def test_completing_a_missing_appointment_is_404(client, doctor_headers):
    assert (
        client.post(f"/appointments/{MISSING}/complete", headers=doctor_headers).status_code == 404
    )


def test_only_the_assigned_doctor_can_complete(client, patient):
    appointment = book(client, patient).json()
    open_chamber_now(appointment["id"])
    res = client.post(f"/appointments/{appointment['id']}/complete", headers=other_doctor())
    assert res.status_code == 403


def test_the_doctor_can_cancel_their_appointment(client, doctor_headers, patient):
    appointment = book(client, patient).json()
    res = client.post(
        f"/appointments/{appointment['id']}/cancel", headers=doctor_headers, json={"reason": "Away"}
    )
    assert res.status_code == 200
    assert res.json()["status"] == "cancelled"


def test_another_doctor_cannot_cancel(client, patient):
    appointment = book(client, patient).json()
    res = client.post(f"/appointments/{appointment['id']}/cancel", headers=other_doctor(), json={})
    assert res.status_code == 403


def test_an_admin_can_cancel_any_appointment(client, admin_token, patient):
    appointment = book(client, patient).json()
    res = client.post(
        f"/appointments/{appointment['id']}/cancel", headers=headers(admin_token), json={}
    )
    assert res.status_code == 200


def test_cancelling_twice_is_refused(client, patient):
    appointment = book(client, patient).json()
    url = f"/appointments/{appointment['id']}/cancel"
    assert client.post(url, headers=patient["headers"], json={}).status_code == 200
    assert client.post(url, headers=patient["headers"], json={}).status_code == 400


def test_public_days_of_an_unapproved_doctor_are_hidden(client):
    assert client.get(f"/doctors/{SUSPENDED}/days").status_code == 404


def test_a_doctor_reads_their_plan(client, doctor_headers):
    res = client.get("/doctors/me/schedule", headers=doctor_headers)
    assert res.status_code == 200
    assert len(res.json()["days"]) == 7


def test_admin_sees_all_appointments_and_doctor_sees_their_own(
    client, admin_token, doctor_headers, patient
):
    appointment = book(client, patient).json()
    confirm_appointment(client, appointment["id"], patient["headers"])
    assert client.get("/appointments/me", headers=headers(admin_token)).status_code == 200
    rows = client.get("/appointments/me?status=booked", headers=doctor_headers).json()
    assert appointment["id"] in [row["id"] for row in rows]


def test_no_service_key_means_503(monkeypatch):
    from fastapi import HTTPException

    from app.services import appointment_service

    monkeypatch.setattr(appointment_service, "get_supabase_admin_client", lambda: None)
    with pytest.raises(HTTPException) as exc:
        appointment_service._get_client()
    assert exc.value.status_code == 503


def test_public_days_need_a_database(monkeypatch):
    from fastapi import HTTPException

    from app.services import appointment_service

    monkeypatch.setattr(appointment_service, "get_supabase_admin_client", lambda: None)
    with pytest.raises(HTTPException) as exc:
        appointment_service.public_serial_days(DOCTOR_ID)
    assert exc.value.status_code == 503


def test_fetching_a_missing_appointment_is_404():
    from fastapi import HTTPException

    from app.services import appointment_service

    with pytest.raises(HTTPException) as exc:
        appointment_service.get_appointment_by_id(MISSING)
    assert exc.value.status_code == 404
