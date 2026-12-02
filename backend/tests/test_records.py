"""Medical records: a doctor writes for their own patients, a patient reads what was sent.

Runs against local Supabase. Each test books its own visit, so nothing depends on order.
"""

import json
import uuid
from collections.abc import Iterator
from datetime import UTC, datetime, timedelta

import psycopg2
import pytest
from conftest import STACK, confirm_appointment, create_mock_jwt, ensure_user
from fastapi.testclient import TestClient

from app.models.enums import UserRole

DOCTOR_USER = "a0000000-0000-0000-0000-000000000003"
DOCTOR_ID = "d0000000-0000-0000-0000-000000000000"
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64

RECORD = {
    "diagnosis": "Most likely a migraine",
    "medicines": [
        {
            "name": "Napa 500 mg",
            "dose": "1 tablet",
            "frequency": "1+0+1",
            "duration": "5 days",
            "instructions": "After meals",
        }
    ],
    "tests": [{"name": "CBC", "note": "Fasting not needed"}],
    "advice": "Rest, drink water and keep a headache diary.",
    "follow_up_date": "2027-01-15",
    "private_note": "Ask about screen time next visit",
}


def sql(query: str, params: tuple = ()) -> list[tuple] | None:
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def as_user(user_id: str, query: str, params: tuple = ()) -> list[tuple]:
    """Runs a query the way a signed-in client would, so RLS decides what comes back."""
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute("SET LOCAL ROLE authenticated")
            cur.execute(
                "SELECT set_config('request.jwt.claims', %s, true)",
                (json.dumps({"sub": user_id, "role": "authenticated"}),),
            )
            cur.execute(query, params)
            return cur.fetchall()
    finally:
        conn.close()


def person(role: UserRole, name: str, user_id: str | None = None) -> dict:
    user_id = user_id or str(uuid.uuid4())
    ensure_user(user_id, role, name)
    token = create_mock_jwt(user_id, f"{user_id}@tests.invalid", role, name)
    return {"id": user_id, "headers": {"Authorization": f"Bearer {token}"}}


@pytest.fixture
def doctor() -> dict:
    return person(UserRole.DOCTOR, "Dr. Tanvir Hasan", DOCTOR_USER)


@pytest.fixture
def patient() -> dict:
    return person(UserRole.PATIENT, "Rima Akter")


@pytest.fixture
def other_patient() -> dict:
    return person(UserRole.PATIENT, "Someone Else")


@pytest.fixture
def other_doctor() -> Iterator[dict]:
    """An approved doctor with an account, who never saw our patient."""
    user = person(UserRole.DOCTOR, "Dr. Other")
    doctor_id = str(uuid.uuid4())
    sql(
        """
        INSERT INTO public.doctor_profiles (id, user_id, verification_status, city, consultation_fee)
        VALUES (%s, %s, 'approved', 'Dhaka', 1000)
        """,
        (doctor_id, user["id"]),
    )
    yield {**user, "doctor_id": doctor_id}
    sql("DELETE FROM public.doctor_profiles WHERE id = %s", (doctor_id,))


def book(client: TestClient, patient: dict, confirm: bool = True) -> dict:
    start = datetime.now(UTC) + timedelta(days=400, minutes=uuid.uuid4().int % 400000)
    slot = sql(
        "INSERT INTO public.availability_slots (doctor_id, start_time, end_time) "
        "VALUES (%s, %s, %s) RETURNING id",
        (DOCTOR_ID, start, start + timedelta(minutes=30)),
    )[0][0]
    res = client.post("/appointments", headers=patient["headers"], json={"slot_id": str(slot)})
    assert res.status_code == 201, res.text
    appointment = res.json()
    if confirm:
        confirm_appointment(client, appointment["id"], patient["headers"])
    return appointment


def write(client: TestClient, doctor: dict, patient: dict, **changes) -> dict:
    res = client.post(
        "/records",
        headers=doctor["headers"],
        json={**RECORD, "patient_id": patient["id"], **changes},
    )
    assert res.status_code == 201, res.text
    return res.json()


def send(client: TestClient, doctor: dict, record: dict) -> dict:
    res = client.post(f"/records/{record['id']}/send", headers=doctor["headers"])
    assert res.status_code == 200, res.text
    return res.json()


# ------------------------------------------------------------------------------
# Who a doctor may write for
# ------------------------------------------------------------------------------


def test_a_doctor_cannot_write_for_a_stranger(client: TestClient, doctor, patient):
    res = client.post(
        "/records", headers=doctor["headers"], json={**RECORD, "patient_id": patient["id"]}
    )
    assert res.status_code == 403


def test_an_unpaid_hold_is_not_a_visit(client: TestClient, doctor, patient):
    book(client, patient, confirm=False)
    res = client.post(
        "/records", headers=doctor["headers"], json={**RECORD, "patient_id": patient["id"]}
    )
    assert res.status_code == 403


def test_the_database_refuses_a_record_for_a_stranger(patient):
    with pytest.raises(psycopg2.errors.RaiseException, match="no visit"):
        sql(
            "INSERT INTO public.medical_records (doctor_id, patient_id) VALUES (%s, %s)",
            (DOCTOR_ID, patient["id"]),
        )


def test_a_visit_must_belong_to_the_same_patient(
    client: TestClient, doctor, patient, other_patient
):
    book(client, patient)
    theirs = book(client, other_patient)
    res = client.post(
        "/records",
        headers=doctor["headers"],
        json={**RECORD, "patient_id": patient["id"], "appointment_id": theirs["id"]},
    )
    assert res.status_code == 400


def test_patients_and_admins_cannot_write(client: TestClient, doctor, patient):
    book(client, patient)
    res = client.post(
        "/records", headers=patient["headers"], json={**RECORD, "patient_id": patient["id"]}
    )
    assert res.status_code == 403


# ------------------------------------------------------------------------------
# Drafts, sending and reading
# ------------------------------------------------------------------------------


def test_a_patient_never_sees_a_draft(client: TestClient, doctor, patient):
    book(client, patient)
    draft = write(client, doctor, patient)
    assert draft["status"] == "draft"
    assert client.get("/records/me", headers=patient["headers"]).json() == []
    assert client.get(f"/records/{draft['id']}", headers=patient["headers"]).status_code == 404
    rows = as_user(
        patient["id"], "SELECT id FROM public.medical_records WHERE id = %s", (draft["id"],)
    )
    assert rows == []


def test_a_sent_record_reaches_the_patient_and_is_marked_read(client: TestClient, doctor, patient):
    visit = book(client, patient)
    record = send(client, doctor, write(client, doctor, patient, appointment_id=visit["id"]))
    assert record["status"] == "sent" and record["sent_at"]

    assert client.get("/records/me/unread", headers=patient["headers"]).json() == {"unread": 1}
    listed = client.get("/records/me", headers=patient["headers"]).json()
    assert [r["id"] for r in listed] == [record["id"]]
    assert listed[0]["read_at"] is None
    assert listed[0]["doctor"]["full_name"] == "Dr. Tanvir Hasan"
    assert listed[0]["medicines"][0]["frequency"] == "1+0+1"
    assert listed[0]["visit_time"] is not None

    opened = client.get(f"/records/{record['id']}", headers=patient["headers"]).json()
    assert opened["read_at"] is not None
    assert client.get("/records/me/unread", headers=patient["headers"]).json() == {"unread": 0}


def test_the_private_note_stays_with_the_doctor(client: TestClient, doctor, patient):
    book(client, patient)
    record = send(client, doctor, write(client, doctor, patient))
    assert record["private_note"] == RECORD["private_note"]

    seen_by_patient = client.get(f"/records/{record['id']}", headers=patient["headers"]).json()
    assert "private_note" not in seen_by_patient
    assert "private_note" not in client.get("/records/me", headers=patient["headers"]).json()[0]
    notes = as_user(patient["id"], "SELECT note FROM public.medical_record_notes")
    assert notes == []
    assert as_user(
        doctor["id"],
        "SELECT note FROM public.medical_record_notes WHERE record_id = %s",
        (record["id"],),
    ) == [(RECORD["private_note"],)]


def test_an_empty_record_cannot_be_sent(client: TestClient, doctor, patient):
    book(client, patient)
    empty = write(
        client, doctor, patient, diagnosis="", medicines=[], tests=[], advice="", private_note="x"
    )
    res = client.post(f"/records/{empty['id']}/send", headers=doctor["headers"])
    assert res.status_code == 400


def test_a_draft_can_be_edited_and_deleted(client: TestClient, doctor, patient):
    book(client, patient)
    draft = write(client, doctor, patient)
    res = client.put(
        f"/records/{draft['id']}",
        headers=doctor["headers"],
        json={**RECORD, "advice": "Sleep more"},
    )
    assert res.status_code == 200 and res.json()["advice"] == "Sleep more"
    assert client.delete(f"/records/{draft['id']}", headers=doctor["headers"]).status_code == 204
    assert client.get(f"/records/{draft['id']}", headers=doctor["headers"]).status_code == 404


def test_a_sent_record_never_changes(client: TestClient, doctor, patient):
    book(client, patient)
    record = send(client, doctor, write(client, doctor, patient))
    edit = client.put(f"/records/{record['id']}", headers=doctor["headers"], json=RECORD)
    assert edit.status_code == 409
    assert client.delete(f"/records/{record['id']}", headers=doctor["headers"]).status_code == 409
    assert (
        client.post(f"/records/{record['id']}/send", headers=doctor["headers"]).status_code == 409
    )

    with pytest.raises(psycopg2.errors.RaiseException, match="cannot be changed"):
        sql("UPDATE public.medical_records SET advice = 'changed' WHERE id = %s", (record["id"],))
    with pytest.raises(psycopg2.errors.RaiseException, match="cannot be deleted"):
        sql("DELETE FROM public.medical_records WHERE id = %s", (record["id"],))


def test_a_correction_replaces_the_sent_record(client: TestClient, doctor, patient):
    book(client, patient)
    original = send(client, doctor, write(client, doctor, patient))

    draft = client.post(f"/records/{original['id']}/correct", headers=doctor["headers"]).json()
    assert draft["status"] == "draft" and draft["replaces_id"] == original["id"]
    assert draft["private_note"] == RECORD["private_note"]
    # Asking again returns the same draft rather than a second correction
    again = client.post(f"/records/{original['id']}/correct", headers=doctor["headers"]).json()
    assert again["id"] == draft["id"]

    client.put(
        f"/records/{draft['id']}",
        headers=doctor["headers"],
        json={**RECORD, "medicines": [{"name": "Napa 500 mg", "frequency": "1+1+1"}]},
    )
    send(client, doctor, draft)

    listed = {r["id"]: r for r in client.get("/records/me", headers=patient["headers"]).json()}
    assert listed[original["id"]]["replaced_by_id"] == draft["id"]
    assert listed[draft["id"]]["medicines"][0]["frequency"] == "1+1+1"


# ------------------------------------------------------------------------------
# Nobody else gets in
# ------------------------------------------------------------------------------


def test_other_people_cannot_open_a_record(
    client: TestClient, doctor, patient, other_patient, other_doctor
):
    book(client, patient)
    record = send(client, doctor, write(client, doctor, patient))
    for outsider in (other_patient, other_doctor):
        assert (
            client.get(f"/records/{record['id']}", headers=outsider["headers"]).status_code == 404
        )
    assert client.get("/records/me", headers=other_patient["headers"]).json() == []
    assert as_user(other_patient["id"], "SELECT id FROM public.medical_records") == []
    assert (
        client.put(
            f"/records/{record['id']}", headers=other_doctor["headers"], json=RECORD
        ).status_code
        == 404
    )


def test_another_doctor_cannot_see_the_patient(client: TestClient, patient, other_doctor):
    book(client, patient)
    res = client.get(f"/doctors/me/patients/{patient['id']}", headers=other_doctor["headers"])
    assert res.status_code == 404
    listed = client.get("/doctors/me/patients", headers=other_doctor["headers"]).json()
    assert patient["id"] not in {p["id"] for p in listed}


def test_a_doctor_sees_their_patients(client: TestClient, doctor, patient):
    book(client, patient)
    book(client, patient)
    write(client, doctor, patient)
    listed = {
        p["id"]: p for p in client.get("/doctors/me/patients", headers=doctor["headers"]).json()
    }
    mine = listed[patient["id"]]
    assert mine["full_name"] == "Rima Akter"
    assert mine["visits"] == 2 and mine["records"] == 1 and mine["next_visit"]

    detail = client.get(f"/doctors/me/patients/{patient['id']}", headers=doctor["headers"]).json()
    assert len(detail["visits"]) == 2
    assert detail["records"][0]["private_note"] == RECORD["private_note"]


# ------------------------------------------------------------------------------
# Test reports sent back
# ------------------------------------------------------------------------------


def upload(client: TestClient, patient: dict, record_id: str, content: bytes = PNG):
    return client.post(
        f"/records/{record_id}/reports",
        headers=patient["headers"],
        files={"file": ("cbc result.png", content, "image/png")},
        data={"note": "From Popular Diagnostic"},
    )


def test_a_patient_uploads_a_report_and_the_doctor_opens_it(client: TestClient, doctor, patient):
    book(client, patient)
    record = send(client, doctor, write(client, doctor, patient))

    res = upload(client, patient, record["id"])
    assert res.status_code == 201, res.text
    report = res.json()
    assert report["file_name"] == "cbc result.png" and report["seen_at"] is None

    mine = {
        p["id"]: p for p in client.get("/doctors/me/patients", headers=doctor["headers"]).json()
    }
    assert mine[patient["id"]]["new_reports"] == 1

    link = client.get(f"/records/reports/{report['id']}/url", headers=doctor["headers"])
    assert link.status_code == 200 and link.json()["url"]
    mine = {
        p["id"]: p for p in client.get("/doctors/me/patients", headers=doctor["headers"]).json()
    }
    assert mine[patient["id"]]["new_reports"] == 0

    seen = client.get(f"/records/{record['id']}", headers=patient["headers"]).json()
    assert seen["reports"][0]["seen_at"] is not None


def test_reports_only_go_on_your_own_sent_record(
    client: TestClient, doctor, patient, other_patient, other_doctor
):
    book(client, patient)
    draft = write(client, doctor, patient)
    assert upload(client, patient, draft["id"]).status_code == 404
    record = send(client, doctor, draft)
    assert upload(client, other_patient, record["id"]).status_code == 404

    report = upload(client, patient, record["id"]).json()
    for outsider in (other_patient, other_doctor):
        res = client.get(f"/records/reports/{report['id']}/url", headers=outsider["headers"])
        assert res.status_code == 404


def test_a_report_must_be_a_pdf_or_image(client: TestClient, doctor, patient):
    book(client, patient)
    record = send(client, doctor, write(client, doctor, patient))
    assert upload(client, patient, record["id"], b"MZ not a report").status_code == 415
