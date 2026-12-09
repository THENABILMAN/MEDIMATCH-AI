"""Chamber plans and serial numbers, against local Supabase.

Each test that books uses its own doctor, so serial numbers start at 1 and nothing leaks between
tests or runs.
"""

import concurrent.futures
import uuid
from collections.abc import Iterator
from datetime import datetime

import psycopg2
import pytest
from conftest import (
    STACK,
    confirm_appointment,
    create_mock_jwt,
    dhaka_day,
    ensure_user,
    open_chamber_now,
    take_serial,
)
from fastapi import status
from fastapi.testclient import TestClient

from app.main import app
from app.models.enums import AppointmentStatus, UserRole

EVERY_DAY = [{"weekday": d, "start_time": "16:00", "max_serials": 30} for d in range(7)]


def sql(query: str, params: tuple = ()) -> list[tuple] | None:
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def person(role: UserRole, name: str) -> dict:
    user_id = str(uuid.uuid4())
    ensure_user(user_id, role, name)
    token = create_mock_jwt(user_id, f"{user_id}@tests.invalid", role, name)
    return {"id": user_id, "headers": {"Authorization": f"Bearer {token}"}}


@pytest.fixture
def chamber(client: TestClient) -> Iterator[dict]:
    """An approved doctor with an account, a fee and a chamber every day from 4:00 PM."""
    doctor = person(UserRole.DOCTOR, "Dr. Serial Test")
    doctor_id = str(uuid.uuid4())
    sql(
        """
        INSERT INTO public.doctor_profiles (id, user_id, verification_status, city, consultation_fee)
        VALUES (%s, %s, 'approved', 'Dhaka', 1000)
        """,
        (doctor_id, doctor["id"]),
    )
    res = client.put("/doctors/me/schedule", headers=doctor["headers"], json={"days": EVERY_DAY})
    assert res.status_code == 200, res.text
    yield {**doctor, "doctor_id": doctor_id}
    ids = [
        r[0] for r in sql("SELECT id FROM public.appointments WHERE doctor_id = %s", (doctor_id,))
    ]
    if ids:
        sql("DELETE FROM public.payments WHERE appointment_id = ANY(%s::uuid[])", (ids,))
        sql("DELETE FROM public.appointments WHERE id = ANY(%s::uuid[])", (ids,))
    sql("DELETE FROM public.doctor_profiles WHERE id = %s", (doctor_id,))


def patient() -> dict:
    return person(UserRole.PATIENT, "Serial Patient")


# ------------------------------------------------------------------------------
# The weekly plan
# ------------------------------------------------------------------------------


def test_a_doctor_sets_and_reads_a_weekly_plan(client: TestClient, chamber: dict):
    plan = {
        "days": [
            {"weekday": 6, "start_time": "16:00", "max_serials": 25, "minutes_per_patient": 12},
            {"weekday": 1, "start_time": "17:30", "max_serials": 40},
        ]
    }
    res = client.put("/doctors/me/schedule", headers=chamber["headers"], json=plan)
    assert res.status_code == 200, res.text
    days = client.get("/doctors/me/schedule", headers=chamber["headers"]).json()["days"]
    assert [(d["weekday"], d["start_time"][:5], d["max_serials"]) for d in days] == [
        (1, "17:30", 40),
        (6, "16:00", 25),
    ]
    assert days[1]["minutes_per_patient"] == 12


@pytest.mark.parametrize(
    "plan",
    [
        {"days": [{"weekday": 7, "start_time": "16:00"}]},
        {"days": [{"weekday": 1, "start_time": "16:00", "max_serials": 0}]},
        {"days": [{"weekday": 1, "start_time": "16:00"}, {"weekday": 1, "start_time": "18:00"}]},
    ],
)
def test_a_bad_plan_is_refused(client: TestClient, chamber: dict, plan: dict):
    res = client.put("/doctors/me/schedule", headers=chamber["headers"], json=plan)
    assert res.status_code == 422


def test_patients_cannot_set_a_plan(client: TestClient):
    res = client.put("/doctors/me/schedule", headers=patient()["headers"], json={"days": EVERY_DAY})
    assert res.status_code == status.HTTP_403_FORBIDDEN


def test_a_weekday_with_serials_to_come_cannot_be_dropped(client: TestClient, chamber: dict):
    visit = take_serial(client, patient()["headers"], chamber["doctor_id"], dhaka_day(3))
    weekday = sql("SELECT extract(dow FROM %s::date)::int", (visit["visit_date"],))[0][0]
    others = [d for d in EVERY_DAY if d["weekday"] != weekday]
    res = client.put("/doctors/me/schedule", headers=chamber["headers"], json={"days": others})
    assert res.status_code == 409
    assert "Close those dates" in res.json()["detail"]


def test_the_public_sees_the_coming_days_with_serials_left(client: TestClient, chamber: dict):
    take_serial(client, patient()["headers"], chamber["doctor_id"], dhaka_day(2))
    days = client.get(f"/doctors/{chamber['doctor_id']}/days").json()
    assert len(days) >= 14
    day = next(d for d in days if d["visit_date"] == dhaka_day(2))
    assert day["max_serials"] == 30 and day["serials_left"] == 29 and day["next_serial"] == 2
    # 4:00 PM in Dhaka is 10:00 in UTC, whichever offset it is written with
    opens = datetime.fromisoformat(day["session_start"].replace("Z", "+00:00"))
    assert opens == datetime.fromisoformat(f"{dhaka_day(2)}T10:00:00+00:00")


def test_an_unapproved_doctor_has_no_public_days(client: TestClient):
    res = client.get("/doctors/d2000000-0000-0000-0000-000000000007/days")
    assert res.status_code == status.HTTP_404_NOT_FOUND


# ------------------------------------------------------------------------------
# Taking serials
# ------------------------------------------------------------------------------


def test_serials_count_up_from_one_with_an_estimated_turn(client: TestClient, chamber: dict):
    day = dhaka_day(2)
    first = take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    second = take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    assert (first["serial_no"], second["serial_no"]) == (1, 2)
    assert first["status"] == AppointmentStatus.PENDING_PAYMENT.value
    assert first["visit_date"] == day
    assert first["session_start"].startswith(f"{day}T10:00:00")
    # Ten minutes a patient: serial 2 is expected at 4:10 PM
    assert second["start_time"].startswith(f"{day}T10:10:00")


def test_a_cancelled_serial_is_never_given_again(client: TestClient, chamber: dict):
    day = dhaka_day(2)
    first = patient()
    held = take_serial(client, first["headers"], chamber["doctor_id"], day)
    client.post(f"/appointments/{held['id']}/cancel", headers=first["headers"], json={})
    later = take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    assert later["serial_no"] == 2


def test_one_serial_a_patient_a_day(client: TestClient, chamber: dict):
    who = patient()
    take_serial(client, who["headers"], chamber["doctor_id"], dhaka_day(2))
    again = client.post(
        "/appointments",
        headers=who["headers"],
        json={"doctor_id": chamber["doctor_id"], "visit_date": dhaka_day(2)},
    )
    assert again.status_code == 409


def test_a_full_day_takes_no_more_serials(client: TestClient, chamber: dict):
    plan = {"days": [{**d, "max_serials": 2} for d in EVERY_DAY]}
    client.put("/doctors/me/schedule", headers=chamber["headers"], json=plan)
    day = dhaka_day(2)
    take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    full = client.post(
        "/appointments",
        headers=patient()["headers"],
        json={"doctor_id": chamber["doctor_id"], "visit_date": day},
    )
    assert full.status_code == 409
    days = client.get(f"/doctors/{chamber['doctor_id']}/days").json()
    assert next(d for d in days if d["visit_date"] == day)["serials_left"] == 0


@pytest.mark.parametrize("days_ahead", [-1, 15])
def test_serials_only_for_the_coming_two_weeks(client: TestClient, chamber: dict, days_ahead: int):
    res = client.post(
        "/appointments",
        headers=patient()["headers"],
        json={"doctor_id": chamber["doctor_id"], "visit_date": dhaka_day(days_ahead)},
    )
    assert res.status_code == 400


def test_a_day_the_doctor_does_not_sit_is_refused(client: TestClient, chamber: dict):
    weekday = sql("SELECT extract(dow FROM %s::date)::int", (dhaka_day(3),))[0][0]
    plan = {"days": [d for d in EVERY_DAY if d["weekday"] != weekday]}
    client.put("/doctors/me/schedule", headers=chamber["headers"], json=plan)
    res = client.post(
        "/appointments",
        headers=patient()["headers"],
        json={"doctor_id": chamber["doctor_id"], "visit_date": dhaka_day(3)},
    )
    assert res.status_code == 400
    assert "does not sit" in res.json()["detail"]


def test_a_directory_doctor_cannot_be_booked(client: TestClient):
    listing = sql(
        """
        INSERT INTO public.doctor_profiles (listing_source, listed_name, verification_status, city)
        VALUES ('directory', 'Dr. Listed Only', 'approved', 'Dhaka') RETURNING id
        """
    )[0][0]
    try:
        res = client.post(
            "/appointments",
            headers=patient()["headers"],
            json={"doctor_id": str(listing), "visit_date": dhaka_day(2)},
        )
        assert res.status_code == 400
    finally:
        sql("DELETE FROM public.doctor_profiles WHERE id = %s", (listing,))


def test_twenty_patients_at_once_get_twenty_different_serials(client: TestClient, chamber: dict):
    day = dhaka_day(4)
    patients = [patient() for _ in range(20)]

    def book(who: dict):
        with TestClient(app) as local:
            return local.post(
                "/appointments",
                headers=who["headers"],
                json={"doctor_id": chamber["doctor_id"], "visit_date": day},
            )

    with concurrent.futures.ThreadPoolExecutor(max_workers=20) as pool:
        responses = list(pool.map(book, patients))

    codes = [r.status_code for r in responses]
    assert codes.count(201) == 20, codes
    assert sorted(r.json()["serial_no"] for r in responses) == list(range(1, 21))


def test_one_patient_asking_twenty_times_at_once_gets_one_serial(client: TestClient, chamber: dict):
    who = patient()
    day = dhaka_day(5)

    def book(_):
        with TestClient(app) as local:
            return local.post(
                "/appointments",
                headers=who["headers"],
                json={"doctor_id": chamber["doctor_id"], "visit_date": day},
            ).status_code

    with concurrent.futures.ThreadPoolExecutor(max_workers=20) as pool:
        codes = list(pool.map(book, range(20)))
    assert codes.count(201) == 1 and codes.count(409) == 19, codes


# ------------------------------------------------------------------------------
# Closing a date
# ------------------------------------------------------------------------------


def test_closing_a_date_cancels_its_serials_and_hides_it(client: TestClient, chamber: dict):
    day = dhaka_day(3)
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"], day)
    confirm_appointment(client, visit["id"], who["headers"])

    res = client.post(
        "/doctors/me/closures", headers=chamber["headers"], json={"closed_on": day, "reason": "Eid"}
    )
    assert res.status_code == 200, res.text
    assert [c["closed_on"] for c in res.json()] == [day]

    after = client.get("/appointments/me", headers=who["headers"]).json()
    cancelled = next(a for a in after if a["id"] == visit["id"])
    assert cancelled["status"] == "cancelled" and cancelled["cancelled_by"] == "doctor"
    # The doctor cancelled, so the whole deposit comes back
    assert cancelled["payment"]["refund_bdt"] == cancelled["payment"]["amount_bdt"]

    days = [d["visit_date"] for d in client.get(f"/doctors/{chamber['doctor_id']}/days").json()]
    assert day not in days
    refused = client.post(
        "/appointments",
        headers=patient()["headers"],
        json={"doctor_id": chamber["doctor_id"], "visit_date": day},
    )
    assert refused.status_code == 409

    reopened = client.delete(f"/doctors/me/closures/{day}", headers=chamber["headers"])
    assert reopened.json() == []
    assert day in [
        d["visit_date"] for d in client.get(f"/doctors/{chamber['doctor_id']}/days").json()
    ]


# ------------------------------------------------------------------------------
# Cancelling, seeing and not coming
# ------------------------------------------------------------------------------


def test_a_patient_cancels_before_the_chamber_opens(client: TestClient, chamber: dict):
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"])
    confirm_appointment(client, visit["id"], who["headers"])
    intruder = patient()
    assert (
        client.post(f"/appointments/{visit['id']}/cancel", headers=intruder["headers"]).status_code
        == 403
    )
    res = client.post(
        f"/appointments/{visit['id']}/cancel", headers=who["headers"], json={"reason": "Better"}
    )
    assert res.status_code == 200
    assert res.json()["status"] == "cancelled"


def test_nothing_can_be_cancelled_once_the_chamber_opens(client: TestClient, chamber: dict):
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"])
    confirm_appointment(client, visit["id"], who["headers"])
    open_chamber_now(visit["id"])
    res = client.post(f"/appointments/{visit['id']}/cancel", headers=who["headers"], json={})
    assert res.status_code == 400


def test_the_doctor_marks_serials_seen_once_the_chamber_opens(client: TestClient, chamber: dict):
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"])
    confirm_appointment(client, visit["id"], who["headers"])

    early = client.post(f"/appointments/{visit['id']}/complete", headers=chamber["headers"])
    assert early.status_code == 400
    assert (
        client.post(f"/appointments/{visit['id']}/complete", headers=who["headers"]).status_code
        == 403
    )

    open_chamber_now(visit["id"])
    res = client.post(f"/appointments/{visit['id']}/complete", headers=chamber["headers"])
    assert res.status_code == 200
    assert res.json()["status"] == AppointmentStatus.COMPLETED.value


def test_a_patient_who_did_not_come_keeps_no_refund(client: TestClient, chamber: dict):
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"])
    confirm_appointment(client, visit["id"], who["headers"])
    assert (
        client.post(f"/appointments/{visit['id']}/no-show", headers=chamber["headers"]).status_code
        == 400
    )

    open_chamber_now(visit["id"])
    assert (
        client.post(f"/appointments/{visit['id']}/no-show", headers=who["headers"]).status_code
        == 403
    )
    res = client.post(f"/appointments/{visit['id']}/no-show", headers=chamber["headers"])
    assert res.status_code == 200
    assert res.json()["status"] == "no_show"
    assert res.json()["payment"]["refund_bdt"] is None
    again = client.post(f"/appointments/{visit['id']}/complete", headers=chamber["headers"])
    assert again.status_code == 400


def test_an_unpaid_hold_cannot_be_marked(client: TestClient, chamber: dict):
    visit = take_serial(client, patient()["headers"], chamber["doctor_id"])
    open_chamber_now(visit["id"])
    assert (
        client.post(f"/appointments/{visit['id']}/no-show", headers=chamber["headers"]).status_code
        == 400
    )


def test_now_serving_follows_the_serials_seen_today(client: TestClient, chamber: dict):
    today = dhaka_day(0)
    visits = []
    for serial in (1, 2, 3):
        who = patient()
        row = sql(
            """
            INSERT INTO public.appointments
                (patient_id, doctor_id, status, visit_date, serial_no, session_start,
                 scheduled_start, scheduled_end)
            VALUES (%s, %s, 'booked', %s, %s, now() - interval '1 hour', now(), now())
            RETURNING id
            """,
            (who["id"], chamber["doctor_id"], today, serial),
        )
        visits.append({**who, "id": str(row[0][0])})

    def serving(who: dict) -> int | None:
        mine = client.get("/appointments/me", headers=who["headers"]).json()
        return next(a for a in mine if a["id"] == who["id"])["now_serving"]

    assert serving(visits[2]) == 1
    client.post(f"/appointments/{visits[0]['id']}/complete", headers=chamber["headers"])
    client.post(f"/appointments/{visits[1]['id']}/no-show", headers=chamber["headers"])
    assert serving(visits[2]) == 3

    by_day = client.get(
        "/appointments/me", headers=chamber["headers"], params={"visit_date": today}
    ).json()
    assert [a["serial_no"] for a in by_day] == [1, 2, 3]
