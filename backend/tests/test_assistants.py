"""Chamber assistants, the day they run, and the chat between patients and the desk.

Runs against local Supabase. Each test makes its own doctor, so serials start at 1.
"""

import json
import uuid
from collections.abc import Iterator
from datetime import UTC, datetime, timedelta

import psycopg2
import pytest
from conftest import (
    STACK,
    confirm_appointment,
    create_mock_jwt,
    dhaka_day,
    open_chamber_now,
    take_serial,
)
from fastapi.testclient import TestClient

from app.models.enums import UserRole

EVERY_DAY = [{"weekday": d, "start_time": "16:00", "max_serials": 30} for d in range(7)]


def sql(query: str, params: tuple = ()) -> list[tuple] | None:
    conn = psycopg2.connect(STACK["DB_URL"])
    try:
        with conn, conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def as_user(user_id: str, query: str, params: tuple = ()) -> list[tuple]:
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


def account(role: UserRole, name: str, email: str | None = None) -> dict:
    """A signed-in person whose sign-in email is the one given."""
    user_id = str(uuid.uuid4())
    email = email or f"{user_id}@tests.invalid"
    sql(
        "INSERT INTO auth.users (id, aud, role, email) VALUES (%s, 'authenticated', 'authenticated', %s)",
        (user_id, email),
    )
    sql(
        """
        INSERT INTO public.profiles (id, role, full_name, ai_consent_at) VALUES (%s, %s, %s, now())
        ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name
        """,
        (user_id, role.value, name),
    )
    token = create_mock_jwt(user_id, email, role, name)
    return {"id": user_id, "email": email, "headers": {"Authorization": f"Bearer {token}"}}


def gmail() -> str:
    return f"helper.{uuid.uuid4().hex[:10]}@gmail.com"


def role_of(user_id: str) -> str:
    return sql("SELECT role FROM public.profiles WHERE id = %s", (user_id,))[0][0]


@pytest.fixture
def chamber(client: TestClient) -> Iterator[dict]:
    doctor = account(UserRole.DOCTOR, "Dr. Desk Test")
    doctor_id = str(uuid.uuid4())
    sql(
        """
        INSERT INTO public.doctor_profiles (id, user_id, verification_status, city, consultation_fee)
        VALUES (%s, %s, 'approved', 'Dhaka', 1000)
        """,
        (doctor_id, doctor["id"]),
    )
    assert (
        client.put(
            "/doctors/me/schedule", headers=doctor["headers"], json={"days": EVERY_DAY}
        ).status_code
        == 200
    )
    yield {**doctor, "doctor_id": doctor_id}
    ids = [
        r[0] for r in sql("SELECT id FROM public.appointments WHERE doctor_id = %s", (doctor_id,))
    ]
    if ids:
        sql("DELETE FROM public.payments WHERE appointment_id = ANY(%s::uuid[])", (ids,))
        sql("DELETE FROM public.appointments WHERE id = ANY(%s::uuid[])", (ids,))
    sql("DELETE FROM public.doctor_profiles WHERE id = %s", (doctor_id,))


@pytest.fixture
def assistant(client: TestClient, chamber: dict) -> dict:
    """An assistant who signed in with the Gmail the doctor invited."""
    email = gmail()
    res = client.post("/doctors/me/assistants", headers=chamber["headers"], json={"email": email})
    assert res.status_code == 201, res.text
    person = account(UserRole.PATIENT, "Rahim Desk", email)
    claimed = client.post("/assistant/claim", headers=person["headers"])
    assert claimed.json() == {"role": "assistant", "linked": 1}
    token = create_mock_jwt(person["id"], email, UserRole.ASSISTANT, "Rahim Desk")
    return {**person, "headers": {"Authorization": f"Bearer {token}"}}


def patient() -> dict:
    return account(UserRole.PATIENT, f"Patient {uuid.uuid4().hex[:4]}")


def notices_for(patient_id: str, doctor_id: str) -> list[str]:
    rows = sql(
        """
        SELECT m.body FROM public.desk_messages m JOIN public.desk_threads t ON t.id = m.thread_id
        WHERE t.patient_id = %s AND t.doctor_id = %s AND m.sender_role = 'notice' ORDER BY m.created_at
        """,
        (patient_id, doctor_id),
    )
    return [r[0] for r in rows]


# ------------------------------------------------------------------------------
# Inviting and claiming
# ------------------------------------------------------------------------------


def test_an_invited_gmail_signs_in_and_becomes_the_doctors_assistant(client, chamber, assistant):
    assert role_of(assistant["id"]) == "assistant"
    listed = client.get("/doctors/me/assistants", headers=chamber["headers"]).json()
    assert [(a["email"], a["status"], a["full_name"]) for a in listed] == [
        (assistant["email"], "active", "Rahim Desk")
    ]
    doctors = client.get("/assistant/doctors", headers=assistant["headers"]).json()
    assert [d["doctor_id"] for d in doctors] == [chamber["doctor_id"]]


def test_an_existing_assistant_is_linked_at_once(client, chamber, assistant):
    other = account(UserRole.DOCTOR, "Dr. Second")
    other_id = str(uuid.uuid4())
    sql(
        "INSERT INTO public.doctor_profiles (id, user_id, verification_status, city) VALUES (%s, %s, 'approved', 'Dhaka')",
        (other_id, other["id"]),
    )
    try:
        res = client.post(
            "/doctors/me/assistants", headers=other["headers"], json={"email": assistant["email"]}
        )
        assert res.json()[0]["status"] == "active"
        doctors = {
            d["doctor_id"]
            for d in client.get("/assistant/doctors", headers=assistant["headers"]).json()
        }
        assert doctors == {chamber["doctor_id"], other_id}
    finally:
        sql("DELETE FROM public.doctor_profiles WHERE id = %s", (other_id,))


def test_a_patient_gmail_with_history_cannot_become_an_assistant(client, chamber):
    email = gmail()
    person = account(UserRole.PATIENT, "Has History", email)
    take_serial(client, person["headers"], chamber["doctor_id"])
    client.post("/doctors/me/assistants", headers=chamber["headers"], json={"email": email})
    res = client.post("/assistant/claim", headers=person["headers"])
    assert res.status_code == 409
    assert role_of(person["id"]) == "patient"


def test_a_doctor_email_cannot_be_invited(client, chamber):
    other = account(UserRole.DOCTOR, "Dr. Not An Assistant", gmail())
    res = client.post(
        "/doctors/me/assistants", headers=chamber["headers"], json={"email": other["email"]}
    )
    assert res.status_code == 409


@pytest.mark.parametrize("email", ["not an email", "nobody@", "a@b"])
def test_a_bad_email_is_refused(client, chamber, email):
    assert (
        client.post(
            "/doctors/me/assistants", headers=chamber["headers"], json={"email": email}
        ).status_code
        == 422
    )


def test_the_same_email_is_invited_once(client, chamber):
    email = gmail()
    assert (
        client.post(
            "/doctors/me/assistants", headers=chamber["headers"], json={"email": email}
        ).status_code
        == 201
    )
    again = client.post(
        "/doctors/me/assistants", headers=chamber["headers"], json={"email": email.upper()}
    )
    assert again.status_code == 409


def test_claiming_with_no_invite_changes_nothing(client):
    person = patient()
    assert client.post("/assistant/claim", headers=person["headers"]).json() == {
        "role": "patient",
        "linked": 0,
    }
    assert role_of(person["id"]) == "patient"


# ------------------------------------------------------------------------------
# Who may run the chamber
# ------------------------------------------------------------------------------


def test_only_the_doctor_and_their_assistants_see_the_day(client, chamber, assistant):
    day = dhaka_day(2)
    url = f"/chamber/{chamber['doctor_id']}/days/{day}"
    assert client.get(url, headers=chamber["headers"]).status_code == 200
    assert client.get(url, headers=assistant["headers"]).status_code == 200
    assert client.get(url, headers=patient()["headers"]).status_code == 403
    stranger = account(UserRole.ASSISTANT, "Other Desk")
    assert client.get(url, headers=stranger["headers"]).status_code == 403


def test_a_removed_assistant_loses_access_at_once(client, chamber, assistant):
    invite_id = client.get("/doctors/me/assistants", headers=chamber["headers"]).json()[0]["id"]
    assert (
        client.delete(f"/doctors/me/assistants/{invite_id}", headers=chamber["headers"]).json()
        == []
    )
    res = client.get(
        f"/chamber/{chamber['doctor_id']}/days/{dhaka_day(2)}", headers=assistant["headers"]
    )
    assert res.status_code == 403
    assert client.get("/assistant/doctors", headers=assistant["headers"]).json() == []


def test_an_assistant_never_sees_records_or_payments(client, chamber, assistant):
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"])
    confirm_appointment(client, visit["id"], who["headers"])
    record = client.post(
        "/records",
        headers=chamber["headers"],
        json={"patient_id": who["id"], "diagnosis": "Most likely a migraine"},
    ).json()
    client.post(f"/records/{record['id']}/send", headers=chamber["headers"])

    assert client.get(f"/records/{record['id']}", headers=assistant["headers"]).status_code == 403
    assert as_user(assistant["id"], "SELECT id FROM public.medical_records") == []
    assert as_user(assistant["id"], "SELECT id FROM public.payments") == []
    # The schedule is theirs to see
    assert as_user(
        assistant["id"], "SELECT id FROM public.appointments WHERE id = %s", (visit["id"],)
    )


# ------------------------------------------------------------------------------
# Running the day
# ------------------------------------------------------------------------------


def test_the_board_lists_the_day_in_call_order_with_names_and_turns(client, chamber, assistant):
    day = dhaka_day(2)
    people = [patient() for _ in range(3)]
    for who in people:
        take_serial(client, who["headers"], chamber["doctor_id"], day)
    board = client.get(
        f"/chamber/{chamber['doctor_id']}/days/{day}", headers=assistant["headers"]
    ).json()
    assert board["sits"] is True and board["status"] == "not_started" and board["max_serials"] == 30
    assert [e["serial_no"] for e in board["entries"]] == [1, 2, 3]
    assert all(e["patient_name"].startswith("Patient ") for e in board["entries"])
    turns = [datetime.fromisoformat(e["turn"]) for e in board["entries"]]
    assert turns[1] - turns[0] == timedelta(minutes=10)


def test_moving_changes_the_order_but_never_the_numbers(client, chamber, assistant):
    day = dhaka_day(2)
    visits = [
        take_serial(client, patient()["headers"], chamber["doctor_id"], day) for _ in range(3)
    ]
    res = client.post(
        f"/chamber/appointments/{visits[2]['id']}/move",
        headers=assistant["headers"],
        json={"direction": "up"},
    )
    assert [e["serial_no"] for e in res.json()["entries"]] == [1, 3, 2]
    res = client.post(
        f"/chamber/appointments/{visits[0]['id']}/move",
        headers=assistant["headers"],
        json={"direction": "end"},
    )
    assert [e["serial_no"] for e in res.json()["entries"]] == [3, 2, 1]
    top = client.post(
        f"/chamber/appointments/{visits[2]['id']}/move",
        headers=assistant["headers"],
        json={"direction": "up"},
    )
    assert top.status_code == 400


def test_a_break_tells_waiting_patients_and_pushes_their_turns(client, chamber, assistant):
    today = dhaka_day(0)
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"], dhaka_day(1))
    # The visit is put on today's chamber, which opened an hour ago
    sql("UPDATE public.appointments SET visit_date = %s WHERE id = %s", (today, visit["id"]))
    open_chamber_now(visit["id"])
    confirm_appointment(client, visit["id"], who["headers"])
    back = datetime.now(UTC) + timedelta(minutes=45)
    res = client.put(
        f"/chamber/{chamber['doctor_id']}/days/{today}/status",
        headers=assistant["headers"],
        json={"status": "on_break", "back_at": back.isoformat(), "note": "Prayer"},
    )
    assert res.status_code == 200, res.text
    board = res.json()
    assert board["status"] == "on_break"
    assert datetime.fromisoformat(board["entries"][0]["turn"]) >= back - timedelta(seconds=1)

    mine = next(
        a
        for a in client.get("/appointments/me", headers=who["headers"]).json()
        if a["id"] == visit["id"]
    )
    assert mine["chamber_status"] == "on_break" and mine["chamber_note"] == "Prayer"
    assert "on a break (Prayer)" in notices_for(who["id"], chamber["doctor_id"])[-1]

    client.put(
        f"/chamber/{chamber['doctor_id']}/days/{today}/status",
        headers=assistant["headers"],
        json={"status": "in_chamber"},
    )
    assert "back in the chamber" in notices_for(who["id"], chamber["doctor_id"])[-1]


def test_a_break_needs_a_return_time(client, chamber, assistant):
    res = client.put(
        f"/chamber/{chamber['doctor_id']}/days/{dhaka_day(0)}/status",
        headers=assistant["headers"],
        json={"status": "away"},
    )
    assert res.status_code == 400


def test_a_delay_moves_every_turn_and_tells_patients(client, chamber, assistant):
    day = dhaka_day(2)
    who = patient()
    take_serial(client, who["headers"], chamber["doctor_id"], day)
    before = client.get(
        f"/chamber/{chamber['doctor_id']}/days/{day}", headers=assistant["headers"]
    ).json()
    after = client.put(
        f"/chamber/{chamber['doctor_id']}/days/{day}/status",
        headers=assistant["headers"],
        json={"status": "not_started", "delay_minutes": 40},
    ).json()
    shift = datetime.fromisoformat(after["entries"][0]["turn"]) - datetime.fromisoformat(
        before["entries"][0]["turn"]
    )
    assert shift == timedelta(minutes=40)
    assert "40 minutes late" in notices_for(who["id"], chamber["doctor_id"])[-1]


def test_moving_to_another_day_keeps_the_deposit_and_never_reuses_the_number(
    client, chamber, assistant
):
    day, other_day = dhaka_day(2), dhaka_day(3)
    who = patient()
    first = take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    second = take_serial(client, who["headers"], chamber["doctor_id"], day)
    confirm_appointment(client, second["id"], who["headers"])

    res = client.post(
        f"/chamber/appointments/{second['id']}/reschedule",
        headers=assistant["headers"],
        json={"visit_date": other_day},
    )
    assert res.status_code == 200, res.text
    moved = res.json()
    assert moved["visit_date"] == other_day and moved["serial_no"] == 1
    assert moved["status"] == "booked" and moved["payment"]["status"] == "verified"
    assert "Your new serial is 1" in notices_for(who["id"], chamber["doctor_id"])[-1]

    # Serial 2 on the first day stays used
    later = take_serial(client, patient()["headers"], chamber["doctor_id"], day)
    assert later["serial_no"] == 3 and first["serial_no"] == 1


def test_an_assistant_closes_a_day_and_patients_are_told(client, chamber, assistant):
    day = dhaka_day(4)
    who = patient()
    visit = take_serial(client, who["headers"], chamber["doctor_id"], day)
    confirm_appointment(client, visit["id"], who["headers"])
    res = client.post(
        f"/chamber/{chamber['doctor_id']}/closures",
        headers=assistant["headers"],
        json={"closed_on": day, "reason": "Doctor at a conference"},
    )
    assert res.status_code == 200, res.text
    status, by = sql(
        "SELECT status, cancelled_by FROM public.appointments WHERE id = %s", (visit["id"],)
    )[0]
    assert (status, by) == ("cancelled", "doctor")
    assert "closed" in notices_for(who["id"], chamber["doctor_id"])[-1]


def test_an_assistant_marks_seen_and_did_not_come(client, chamber, assistant):
    visits = []
    for _ in range(2):
        who = patient()
        visit = take_serial(client, who["headers"], chamber["doctor_id"])
        confirm_appointment(client, visit["id"], who["headers"])
        open_chamber_now(visit["id"])
        visits.append(visit)
    seen = client.post(
        f"/chamber/appointments/{visits[0]['id']}/complete", headers=assistant["headers"]
    )
    assert seen.json()["status"] == "completed"
    gone = client.post(
        f"/chamber/appointments/{visits[1]['id']}/no-show", headers=assistant["headers"]
    )
    assert gone.json()["status"] == "no_show"


def test_an_assistant_of_another_chamber_cannot_change_this_one(client, chamber):
    visit = take_serial(client, patient()["headers"], chamber["doctor_id"])
    stranger = account(UserRole.ASSISTANT, "Other Desk")
    for path, body in (
        ("move", {"direction": "end"}),
        ("reschedule", {"visit_date": dhaka_day(5)}),
    ):
        res = client.post(
            f"/chamber/appointments/{visit['id']}/{path}", headers=stranger["headers"], json=body
        )
        assert res.status_code == 403
    assert (
        client.post(
            f"/appointments/{visit['id']}/cancel", headers=stranger["headers"], json={}
        ).status_code
        == 403
    )


# ------------------------------------------------------------------------------
# Chat
# ------------------------------------------------------------------------------


def test_a_patient_chats_with_the_desk(client, chamber, assistant):
    who = patient()
    nobody = patient()
    assert (
        client.post(
            "/desk/threads", headers=nobody["headers"], json={"doctor_id": chamber["doctor_id"]}
        ).status_code
        == 403
    )

    take_serial(client, who["headers"], chamber["doctor_id"])
    thread = client.post(
        "/desk/threads", headers=who["headers"], json={"doctor_id": chamber["doctor_id"]}
    ).json()
    sent = client.post(
        f"/desk/threads/{thread['id']}/messages",
        headers=who["headers"],
        json={"body": "Is the doctor in today?"},
    )
    assert sent.status_code == 201 and sent.json()["sender_role"] == "patient"

    inbox = client.get(f"/desk/inbox/{chamber['doctor_id']}", headers=assistant["headers"]).json()
    assert inbox[0]["unread"] is True and inbox[0]["last_message"] == "Is the doctor in today?"
    reply = client.post(
        f"/desk/threads/{thread['id']}/messages",
        headers=assistant["headers"],
        json={"body": "Yes, from 4 PM."},
    )
    assert reply.json()["sender_role"] == "assistant"
    assert (
        client.get(f"/desk/inbox/{chamber['doctor_id']}", headers=assistant["headers"]).json()[0][
            "unread"
        ]
        is False
    )

    assert client.get("/desk/unread", headers=who["headers"]).json() == {"unread": 1}
    messages = client.get(f"/desk/threads/{thread['id']}/messages", headers=who["headers"]).json()
    assert [m["body"] for m in messages] == ["Is the doctor in today?", "Yes, from 4 PM."]
    assert client.get("/desk/unread", headers=who["headers"]).json() == {"unread": 0}

    newer = client.get(
        f"/desk/threads/{thread['id']}/messages",
        headers=who["headers"],
        params={"after": messages[0]["created_at"]},
    ).json()
    assert [m["body"] for m in newer] == ["Yes, from 4 PM."]


def test_the_doctor_reads_the_chat_but_does_not_answer(client, chamber):
    who = patient()
    take_serial(client, who["headers"], chamber["doctor_id"])
    thread = client.post(
        "/desk/threads", headers=who["headers"], json={"doctor_id": chamber["doctor_id"]}
    ).json()
    client.post(
        f"/desk/threads/{thread['id']}/messages", headers=who["headers"], json={"body": "Hello"}
    )
    assert (
        client.get(f"/desk/threads/{thread['id']}/messages", headers=chamber["headers"]).status_code
        == 200
    )
    res = client.post(
        f"/desk/threads/{thread['id']}/messages", headers=chamber["headers"], json={"body": "Hi"}
    )
    assert res.status_code == 403


def test_nobody_else_reads_a_chat(client, chamber):
    who = patient()
    take_serial(client, who["headers"], chamber["doctor_id"])
    thread = client.post(
        "/desk/threads", headers=who["headers"], json={"doctor_id": chamber["doctor_id"]}
    ).json()
    client.post(
        f"/desk/threads/{thread['id']}/messages", headers=who["headers"], json={"body": "Private"}
    )
    stranger = patient()
    other_desk = account(UserRole.ASSISTANT, "Other Desk")
    for outsider in (stranger, other_desk):
        assert (
            client.get(
                f"/desk/threads/{thread['id']}/messages", headers=outsider["headers"]
            ).status_code
            == 404
        )
        assert as_user(outsider["id"], "SELECT id FROM public.desk_messages") == []
    assert (
        client.get(f"/desk/inbox/{chamber['doctor_id']}", headers=other_desk["headers"]).status_code
        == 403
    )


def test_only_a_doctor_with_an_account_takes_messages(client, chamber):
    who = patient()
    take_serial(client, who["headers"], chamber["doctor_id"])
    mine = client.get("/appointments/me", headers=who["headers"]).json()
    assert mine[0]["doctor"]["has_desk"] is True

    # A partner listing has no account, so nobody would read the chat
    sql(
        """
        UPDATE public.doctor_profiles
        SET user_id = NULL, listing_source = 'partner', listed_name = 'Dr. Partner Listing'
        WHERE id = %s
        """,
        (chamber["doctor_id"],),
    )
    mine = client.get("/appointments/me", headers=who["headers"]).json()
    assert mine[0]["doctor"]["has_desk"] is False
    res = client.post(
        "/desk/threads", headers=who["headers"], json={"doctor_id": chamber["doctor_id"]}
    )
    assert res.status_code == 409
