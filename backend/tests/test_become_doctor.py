"""A brand-new Google sign up can become a doctor account, and nothing older can."""

import uuid

import psycopg2
import pytest
from conftest import STACK, create_mock_jwt, ensure_user
from fastapi.testclient import TestClient

from app.models.enums import UserRole


def sql(query: str, params: tuple = ()) -> list[tuple] | None:
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def account(role: UserRole = UserRole.PATIENT) -> dict:
    user_id = str(uuid.uuid4())
    ensure_user(user_id, role, "Google Person")
    token = create_mock_jwt(user_id, f"{user_id}@tests.invalid", role, "Google Person")
    return {"id": user_id, "headers": {"Authorization": f"Bearer {token}"}}


def role_of(user_id: str) -> str:
    return sql("SELECT role FROM public.profiles WHERE id = %s", (user_id,))[0][0]


def test_a_new_account_becomes_a_doctor_waiting_for_review(client: TestClient):
    person = account()
    res = client.post("/auth/become-doctor", headers=person["headers"])
    assert res.status_code == 200, res.text
    assert res.json()["role"] == "doctor"
    assert role_of(person["id"]) == "doctor"
    # No doctor profile yet, so nothing is approved or searchable until an admin reviews it
    assert sql("SELECT 1 FROM public.doctor_profiles WHERE user_id = %s", (person["id"],)) == []
    me = client.get("/me", headers=person["headers"]).json()
    assert me["role"] == "doctor"


def test_an_older_account_stays_a_patient(client: TestClient):
    person = account()
    sql(
        "UPDATE public.profiles SET created_at = now() - interval '2 hours' WHERE id = %s",
        (person["id"],),
    )
    res = client.post("/auth/become-doctor", headers=person["headers"])
    assert res.status_code == 409
    assert role_of(person["id"]) == "patient"


def test_a_patient_who_booked_stays_a_patient(client: TestClient):
    person = account()
    slot = sql(
        "INSERT INTO public.availability_slots (doctor_id, start_time, end_time) "
        "VALUES ('d0000000-0000-0000-0000-000000000000', now() + interval '900 days' "
        "+ (random() * interval '100 days'), now() + interval '1000 days') RETURNING id"
    )[0][0]
    booked = client.post("/appointments", headers=person["headers"], json={"slot_id": str(slot)})
    assert booked.status_code == 201, booked.text
    res = client.post("/auth/become-doctor", headers=person["headers"])
    assert res.status_code == 409
    assert role_of(person["id"]) == "patient"


@pytest.mark.parametrize("role", [UserRole.DOCTOR, UserRole.ADMIN])
def test_only_patients_can_ask(client: TestClient, role: UserRole):
    person = account(role)
    assert client.post("/auth/become-doctor", headers=person["headers"]).status_code == 403
    assert role_of(person["id"]) == role.value


def test_nobody_signed_out_can_ask(client: TestClient):
    assert client.post("/auth/become-doctor").status_code == 401
