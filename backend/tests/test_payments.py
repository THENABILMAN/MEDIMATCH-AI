"""bKash and Nagad payments: deposits, holds, admin checks, refunds and doctor dues."""

import uuid
from datetime import UTC, datetime, timedelta

import psycopg2
import pytest
from conftest import STACK, confirm_appointment, create_mock_jwt, new_transaction_id, pay_deposit

from app.core.config import settings
from app.models.enums import UserRole

DOCTOR_USER = "a0000000-0000-0000-0000-000000000003"
DOCTOR_ID = "d0000000-0000-0000-0000-000000000000"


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
def patient() -> dict:
    user_id = str(uuid.uuid4())
    return {
        "id": user_id,
        "headers": headers(create_mock_jwt(user_id, "p@tests.invalid", UserRole.PATIENT, "Pat")),
    }


@pytest.fixture
def admin() -> dict:
    return headers(
        create_mock_jwt(str(uuid.uuid4()), "a@tests.invalid", UserRole.ADMIN, "Second Admin")
    )


@pytest.fixture
def doctor() -> dict:
    return headers(
        create_mock_jwt(DOCTOR_USER, "d@tests.invalid", UserRole.DOCTOR, "Dr. Tanvir Hasan")
    )


def make_slot(doctor_id: str = DOCTOR_ID) -> str:
    start = datetime.now(UTC) + timedelta(days=500, minutes=uuid.uuid4().int % 500000)
    return str(
        sql(
            "INSERT INTO public.availability_slots (doctor_id, start_time, end_time) VALUES (%s, %s, %s) RETURNING id",
            (doctor_id, start, start + timedelta(minutes=30)),
        )[0][0]
    )


def fee(doctor_id: str = DOCTOR_ID) -> float:
    return float(
        sql("SELECT consultation_fee FROM public.doctor_profiles WHERE id = %s", (doctor_id,))[0][0]
    )


def book(client, patient: dict, slot: str | None = None) -> dict:
    res = client.post(
        "/appointments", headers=patient["headers"], json={"slot_id": slot or make_slot()}
    )
    assert res.status_code == 201, res.text
    return res.json()


def slot_is_free(appointment: dict) -> bool:
    return not sql(
        "SELECT is_booked FROM public.availability_slots WHERE id = %s", (appointment["slot_id"],)
    )[0][0]


def payment_row(payment_id: str) -> dict:
    cols = ["status", "refund_bdt", "refund_due_by", "refunded_at", "refund_transaction_id"]
    row = sql(f"SELECT {', '.join(cols)} FROM public.payments WHERE id = %s", (payment_id,))[0]
    return dict(zip(cols, row, strict=True))


# Booking holds the time until the deposit is checked


def test_payment_info_tells_people_where_to_pay(client):
    info = client.get("/billing/payment-info").json()
    assert info["pay_to_number"] == settings.PAYMENT_NUMBER
    assert info["methods"] == ["bkash", "nagad"]
    assert info["deposit_percent"] == 10
    assert info["patient_refund_percent"] == 50


def test_booking_holds_the_time_and_asks_for_ten_percent(client, patient):
    appointment = book(client, patient)
    assert appointment["status"] == "pending_payment"
    assert appointment["deposit_bdt"] == -(-fee() * 10 // 100)
    assert appointment["hold_expires_at"] is not None
    assert not slot_is_free(appointment)


def test_a_verified_deposit_confirms_the_appointment(client, patient):
    appointment = book(client, patient)
    payment = pay_deposit(client, appointment["id"], patient["headers"])
    assert payment["status"] == "pending"
    assert payment["amount_bdt"] == appointment["deposit_bdt"]

    mine = client.get("/appointments/me", headers=patient["headers"]).json()
    row = next(a for a in mine if a["id"] == appointment["id"])
    assert row["status"] == "pending_payment"
    assert row["hold_expires_at"] is None  # no longer expires while it is checked

    admin = headers(create_mock_jwt(str(uuid.uuid4()), "a@tests.invalid", UserRole.ADMIN, "A"))
    assert (
        client.post(f"/admin/payments/{payment['id']}/verify", headers=admin, json={}).status_code
        == 200
    )
    mine = client.get("/appointments/me", headers=patient["headers"]).json()
    row = next(a for a in mine if a["id"] == appointment["id"])
    assert row["status"] == "booked"
    assert row["payment"]["status"] == "verified"


def test_a_rejected_deposit_cancels_and_frees_the_time(client, patient, admin):
    appointment = book(client, patient)
    payment = pay_deposit(client, appointment["id"], patient["headers"])
    res = client.post(
        f"/admin/payments/{payment['id']}/reject", headers=admin, json={"note": "No money arrived"}
    )
    assert res.status_code == 200
    assert res.json()["status"] == "rejected"
    assert res.json()["review_note"] == "No money arrived"
    assert slot_is_free(appointment)
    status = sql(
        "SELECT status, cancelled_by FROM public.appointments WHERE id = %s", (appointment["id"],)
    )[0]
    assert status == ("cancelled", "admin")


def test_a_rejection_needs_a_reason(client, patient, admin):
    payment = pay_deposit(client, book(client, patient)["id"], patient["headers"])
    assert (
        client.post(f"/admin/payments/{payment['id']}/reject", headers=admin, json={}).status_code
        == 422
    )


def test_an_unpaid_hold_runs_out_and_frees_the_time(client, patient):
    appointment = book(client, patient)
    sql(
        "UPDATE public.appointments SET hold_expires_at = now() - interval '1 minute' WHERE id = %s",
        (appointment["id"],),
    )
    client.get(f"/doctors/{DOCTOR_ID}/slots")  # anyone looking at times releases it
    assert slot_is_free(appointment)

    res = client.post(
        f"/appointments/{appointment['id']}/payment",
        headers=patient["headers"],
        json={
            "method": "nagad",
            "sender_number": "01812345678",
            "transaction_id": new_transaction_id(),
        },
    )
    assert res.status_code == 410


def test_a_held_time_cannot_be_booked_by_someone_else(client, patient):
    slot = make_slot()
    book(client, patient, slot)
    other = {
        "headers": headers(
            create_mock_jwt(str(uuid.uuid4()), "o@tests.invalid", UserRole.PATIENT, "O")
        )
    }
    assert (
        client.post("/appointments", headers=other["headers"], json={"slot_id": slot}).status_code
        == 409
    )


# Transaction IDs


def test_a_transaction_id_can_be_used_only_once(client, patient):
    txid = new_transaction_id()
    body = {"method": "bkash", "sender_number": "01712345678", "transaction_id": txid}
    first = book(client, patient)
    assert (
        client.post(
            f"/appointments/{first['id']}/payment", headers=patient["headers"], json=body
        ).status_code
        == 200
    )

    second = book(client, patient)
    res = client.post(
        f"/appointments/{second['id']}/payment", headers=patient["headers"], json=body
    )
    assert res.status_code == 409
    assert "already been used" in res.json()["detail"]


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("transaction_id", "abc"),
        ("transaction_id", "8N7A6D5'; DROP"),
        ("sender_number", "12345"),
        ("sender_number", "01212345678"),
        ("method", "paypal"),
    ],
)
def test_bad_payment_details_are_refused(client, patient, field, value):
    appointment = book(client, patient)
    body = {
        "method": "bkash",
        "sender_number": "01712345678",
        "transaction_id": new_transaction_id(),
    }
    res = client.post(
        f"/appointments/{appointment['id']}/payment",
        headers=patient["headers"],
        json=body | {field: value},
    )
    assert res.status_code == 422


def test_copied_ids_and_numbers_are_tidied(client, patient):
    appointment = book(client, patient)
    raw = new_transaction_id().lower()
    res = client.post(
        f"/appointments/{appointment['id']}/payment",
        headers=patient["headers"],
        json={
            "method": "bkash",
            "sender_number": "+880 1712-345678",
            "transaction_id": f" {raw[:5]} {raw[5:]} ",
        },
    )
    assert res.status_code == 200
    assert res.json()["payment"]["transaction_id"] == raw.upper()
    assert res.json()["payment"]["sender_number"] == "01712345678"


def test_nobody_else_can_pay_for_your_appointment(client, patient):
    appointment = book(client, patient)
    stranger = headers(create_mock_jwt(str(uuid.uuid4()), "s@tests.invalid", UserRole.PATIENT, "S"))
    res = client.post(
        f"/appointments/{appointment['id']}/payment",
        headers=stranger,
        json={
            "method": "bkash",
            "sender_number": "01712345678",
            "transaction_id": new_transaction_id(),
        },
    )
    assert res.status_code == 404


def test_only_admins_check_payments(client, patient, doctor):
    payment = pay_deposit(client, book(client, patient)["id"], patient["headers"])
    for who in (patient["headers"], doctor):
        assert (
            client.post(f"/admin/payments/{payment['id']}/verify", headers=who, json={}).status_code
            == 403
        )
        assert client.get("/admin/payments", headers=who).status_code == 403


def test_a_payment_is_checked_once(client, patient, admin):
    payment = pay_deposit(client, book(client, patient)["id"], patient["headers"])
    assert (
        client.post(f"/admin/payments/{payment['id']}/verify", headers=admin, json={}).status_code
        == 200
    )
    assert (
        client.post(f"/admin/payments/{payment['id']}/verify", headers=admin, json={}).status_code
        == 409
    )


def test_admins_see_payments_waiting_with_who_paid(client, patient, admin):
    payment = pay_deposit(client, book(client, patient)["id"], patient["headers"])
    items = client.get("/admin/payments?view=pending&limit=100", headers=admin).json()["items"]
    row = next(item for item in items if item["id"] == payment["id"])
    assert row["payer_name"] == "Pat"
    assert row["doctor_name"].startswith("Dr. Tanvir Hasan")
    assert row["appointment_status"] == "pending_payment"


# Cancelling and refunds


def test_a_patient_who_cancels_gets_half_the_deposit_back(client, patient):
    appointment = book(client, patient)
    payment = confirm_appointment(client, appointment["id"], patient["headers"])
    res = client.post(
        f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={}
    )
    assert res.status_code == 200
    refund = payment_row(payment["id"])
    assert refund["refund_bdt"] == payment["amount_bdt"] * 50 // 100
    hours = (refund["refund_due_by"] - datetime.now(UTC)).total_seconds() / 3600
    assert 23 < hours <= 24


def test_a_doctor_who_cancels_refunds_the_whole_deposit(client, patient, doctor):
    appointment = book(client, patient)
    payment = confirm_appointment(client, appointment["id"], patient["headers"])
    assert (
        client.post(
            f"/appointments/{appointment['id']}/cancel", headers=doctor, json={}
        ).status_code
        == 200
    )
    assert payment_row(payment["id"])["refund_bdt"] == payment["amount_bdt"]


def test_cancelling_before_paying_owes_nothing(client, patient):
    appointment = book(client, patient)
    assert (
        client.post(
            f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={}
        ).status_code
        == 200
    )
    assert slot_is_free(appointment)


def test_no_cancelling_while_the_payment_is_checked(client, patient):
    appointment = book(client, patient)
    pay_deposit(client, appointment["id"], patient["headers"])
    res = client.post(
        f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={}
    )
    assert res.status_code == 409


def test_an_admin_records_the_refund_once(client, patient, admin):
    appointment = book(client, patient)
    payment = confirm_appointment(client, appointment["id"], patient["headers"])
    client.post(f"/appointments/{appointment['id']}/cancel", headers=patient["headers"], json={})

    due = client.get("/admin/payments?view=refunds&limit=100", headers=admin).json()["items"]
    assert payment["id"] in [item["id"] for item in due]

    refund_id = new_transaction_id()
    res = client.post(
        f"/admin/payments/{payment['id']}/refund", headers=admin, json={"transaction_id": refund_id}
    )
    assert res.status_code == 200
    assert res.json()["refund_transaction_id"] == refund_id
    assert (
        client.post(
            f"/admin/payments/{payment['id']}/refund",
            headers=admin,
            json={"transaction_id": new_transaction_id()},
        ).status_code
        == 409
    )

    mine = client.get("/appointments/me", headers=patient["headers"]).json()
    shown = next(a for a in mine if a["id"] == appointment["id"])["payment"]
    assert shown["refund_transaction_id"] == refund_id


def test_a_refund_cannot_be_recorded_where_none_is_due(client, patient, admin):
    payment = confirm_appointment(client, book(client, patient)["id"], patient["headers"])
    res = client.post(
        f"/admin/payments/{payment['id']}/refund",
        headers=admin,
        json={"transaction_id": new_transaction_id()},
    )
    assert res.status_code == 400


def test_an_unconfirmed_appointment_cannot_be_completed(client, patient, doctor):
    appointment = book(client, patient)
    sql(
        "UPDATE public.appointments SET scheduled_start = now() - interval '1 hour' WHERE id = %s",
        (appointment["id"],),
    )
    assert (
        client.post(f"/appointments/{appointment['id']}/complete", headers=doctor).status_code
        == 400
    )


# Doctors pay what they owe


@pytest.fixture
def owed_charge():
    charge = sql(
        "INSERT INTO public.billing_charges (doctor_id, kind, amount_bdt) VALUES (%s, 'booking_fee', 50) RETURNING id",
        (DOCTOR_ID,),
    )[0][0]
    yield str(charge)
    sql("DELETE FROM public.payments WHERE %s = ANY (charge_ids)", (charge,))
    sql("DELETE FROM public.billing_charges WHERE id = %s", (charge,))


def test_a_doctor_pays_everything_owed_and_an_admin_settles_it(client, doctor, admin, owed_charge):
    sql(
        "UPDATE public.billing_charges SET status = 'paid' WHERE doctor_id = %s AND id <> %s AND status = 'owed'",
        (DOCTOR_ID, owed_charge),
    )
    res = client.post(
        "/billing/me/payments",
        headers=doctor,
        json={
            "method": "nagad",
            "sender_number": "01912345678",
            "transaction_id": new_transaction_id(),
        },
    )
    assert res.status_code == 201, res.text
    payment = res.json()
    assert payment["purpose"] == "doctor_dues"
    assert payment["amount_bdt"] == 50

    assert (
        client.post(f"/admin/payments/{payment['id']}/verify", headers=admin, json={}).status_code
        == 200
    )
    assert (
        sql("SELECT status FROM public.billing_charges WHERE id = %s", (owed_charge,))[0][0]
        == "paid"
    )
    assert payment["id"] in [
        p["id"] for p in client.get("/billing/me/payments", headers=doctor).json()
    ]


def test_a_doctor_with_nothing_owed_has_nothing_to_pay(client, doctor):
    sql(
        "UPDATE public.billing_charges SET status = 'paid' WHERE doctor_id = %s AND status = 'owed'",
        (DOCTOR_ID,),
    )
    res = client.post(
        "/billing/me/payments",
        headers=doctor,
        json={
            "method": "bkash",
            "sender_number": "01712345678",
            "transaction_id": new_transaction_id(),
        },
    )
    assert res.status_code == 400


def test_charges_already_being_checked_are_not_paid_twice(client, doctor, owed_charge):
    sql(
        "UPDATE public.billing_charges SET status = 'paid' WHERE doctor_id = %s AND id <> %s AND status = 'owed'",
        (DOCTOR_ID, owed_charge),
    )
    body = {"method": "bkash", "sender_number": "01712345678"}
    assert (
        client.post(
            "/billing/me/payments",
            headers=doctor,
            json=body | {"transaction_id": new_transaction_id()},
        ).status_code
        == 201
    )
    assert (
        client.post(
            "/billing/me/payments",
            headers=doctor,
            json=body | {"transaction_id": new_transaction_id()},
        ).status_code
        == 400
    )


# Partner doctors are bookable, directory listings are not


def test_a_partner_doctor_can_be_booked_and_a_directory_one_cannot(client, patient):
    made = []
    for source in ("partner", "directory"):
        made.append(
            sql(
                "INSERT INTO public.doctor_profiles (listing_source, listed_name, verification_status, consultation_fee, city) "
                "VALUES (%s, %s, 'approved', 1000, 'Dhaka') RETURNING id",
                (source, f"Dr. {source.title()} Test"),
            )[0][0]
        )
    try:
        partner = book(client, patient, make_slot(str(made[0])))
        assert partner["deposit_bdt"] == 100
        assert partner["doctor"]["full_name"] == "Dr. Partner Test"
        res = client.post(
            "/appointments", headers=patient["headers"], json={"slot_id": make_slot(str(made[1]))}
        )
        assert res.status_code == 400
    finally:
        sql(
            "DELETE FROM public.appointments WHERE doctor_id = ANY(%s::uuid[])",
            ([str(m) for m in made],),
        )
        sql(
            "DELETE FROM public.availability_slots WHERE doctor_id = ANY(%s::uuid[])",
            ([str(m) for m in made],),
        )
        sql(
            "DELETE FROM public.doctor_profiles WHERE id = ANY(%s::uuid[])",
            ([str(m) for m in made],),
        )


def test_payments_are_private_to_whoever_made_them(patient, client):
    from app.core.supabase import create_user_client

    appointment = book(client, patient)
    pay_deposit(client, appointment["id"], patient["headers"])
    other_id = str(uuid.uuid4())
    token = create_mock_jwt(other_id, "x@tests.invalid", UserRole.PATIENT, "X")
    rows = create_user_client(token).table("payments").select("id").execute().data
    assert rows == []
    own = (
        create_user_client(patient["headers"]["Authorization"].split()[1])
        .table("payments")
        .select("id")
        .execute()
        .data
    )
    assert len(own) == 1
