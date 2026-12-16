"""From a prescription photo to a delivered order, on local Supabase with a scripted reader."""

import io
import uuid
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor

import psycopg2
import pytest
from conftest import create_mock_jwt
from fastapi.testclient import TestClient
from PIL import Image
from test_assistants import account, as_user, gmail, role_of, sql

from app.ai.llm import LLMClient, LLMUnavailableError, set_llm_client
from app.ai.prescription import PrescriptionLine, PrescriptionReading
from app.models.enums import UserRole

ADDRESS = {
    "recipient_name": "Karim Uddin",
    "phone": "01712345678",
    "address": "House 12, Road 5",
    "region": "Dhaka City",
    "district": "Dhaka City Corporation",
    "area": "Dhanmondi",
}


class ScriptedReader(LLMClient):
    def __init__(self, reading: PrescriptionReading | None):
        super().__init__()
        self.reading = reading

    def read_image(self, image, prompt, response_model):
        if self.reading is None:
            raise LLMUnavailableError("down")
        return self.reading


def line(name: str, strength="", form="Tab", dose="1+0+1", duration="7 days") -> PrescriptionLine:
    return PrescriptionLine(
        written=f"{form} {name} {strength}",
        name=name,
        strength=strength,
        form=form,
        dose=dose,
        duration=duration,
    )


@pytest.fixture
def reader() -> Iterator[ScriptedReader]:
    scripted = ScriptedReader(
        PrescriptionReading(is_prescription=True, medicines=[line("Testapa", "500mg")])
    )
    set_llm_client(scripted)
    yield scripted
    set_llm_client(None)


@pytest.fixture
def shop(client: TestClient) -> Iterator[dict]:
    """A pharmacy of its own, made the first one so prescriptions are matched against it."""
    pharmacy_id, staff_id = str(uuid.uuid4()), None
    sql(
        "INSERT INTO public.pharmacies (id, name, delivery_fee_bdt, delivery_fee_outside_bdt, "
        "created_at) VALUES (%s, %s, 60, 120, '2000-01-01')",
        (pharmacy_id, f"Test Pharma {pharmacy_id[:8]}"),
    )
    medicines = {}
    for key, name, generic, strength, price, stock in (
        ("napa", "Testapa", "Testacetamol", "500 mg", 1.25, True),
        ("other", "Testace", "Testacetamol bp", "500 mg", 1, True),
        ("strong", "Testapa", "Testacetamol", "1 gm", 3, True),
        ("gone", "Testrova", "Testacetamol", "500 mg", 1, False),
    ):
        medicines[key] = str(uuid.uuid4())
        sql(
            "INSERT INTO public.pharmacy_medicines "
            "(id, pharmacy_id, source_id, name, generic_name, strength, form, price_bdt, in_stock) "
            "VALUES (%s, %s, %s, %s, %s, %s, 'Tablet', %s, %s)",
            (medicines[key], pharmacy_id, key, name, generic, strength, price, stock),
        )
    email = gmail()
    sql(
        "INSERT INTO public.pharmacy_staff (pharmacy_id, email) VALUES (%s, %s)",
        (pharmacy_id, email),
    )
    staff = account(UserRole.PATIENT, "Shop Keeper", email)
    staff_id = staff["id"]
    assert client.post("/assistant/claim", headers=staff["headers"]).json() == {
        "role": "pharmacy",
        "linked": 1,
    }
    token = create_mock_jwt(staff_id, email, UserRole.PHARMACY, "Shop Keeper")
    yield {
        "id": pharmacy_id,
        "staff_id": staff_id,
        "email": email,
        "headers": {"Authorization": f"Bearer {token}"},
        **medicines,
    }
    sql("DELETE FROM public.medicine_orders WHERE pharmacy_id = %s", (pharmacy_id,))
    sql("DELETE FROM public.pharmacies WHERE id = %s", (pharmacy_id,))


def photo() -> bytes:
    out = io.BytesIO()
    Image.new("RGB", (400, 600), "white").save(out, "JPEG")
    return out.getvalue()


def upload(client: TestClient, person: dict, content: bytes | None = None):
    return client.post(
        "/prescriptions",
        headers=person["headers"],
        files={"file": ("rx.jpg", content or photo(), "image/jpeg")},
    )


def patient() -> dict:
    return account(UserRole.PATIENT, f"Patient {uuid.uuid4().hex[:4]}")


def fill_cart(client: TestClient, person: dict, shop: dict, quantity: int = 14) -> str:
    """Uploads a prescription and puts its medicine in the cart."""
    read = upload(client, person)
    assert read.status_code == 201, read.text
    res = client.post(
        "/cart/items",
        headers=person["headers"],
        json={
            "items": [
                {
                    "medicine_id": shop["napa"],
                    "quantity": quantity,
                    "prescription_id": read.json()["id"],
                }
            ]
        },
    )
    assert res.status_code == 200, res.text
    return read.json()["id"]


def order(client: TestClient, person: dict, **changes):
    total = client.get("/cart", headers=person["headers"]).json()["subtotal_bdt"] + 60
    return client.post(
        "/orders",
        headers=person["headers"],
        json={**ADDRESS, "expected_total_bdt": total, **changes},
    )


def placed(client: TestClient, shop: dict, **changes) -> tuple[dict, dict]:
    person = patient()
    fill_cart(client, person, shop)
    res = order(client, person, **changes)
    assert res.status_code == 201, res.text
    return person, res.json()


def txid() -> str:
    return uuid.uuid4().hex[:10].upper()


def take_bkash(shop: dict) -> None:
    sql("UPDATE public.pharmacies SET payment_number = '01812345678' WHERE id = %s", (shop["id"],))


def bkash(transaction_id: str) -> dict:
    return {"method": "bkash", "sender_number": "01912345678", "transaction_id": transaction_id}


# ------------------------------------------------------------------------------
# Reading the prescription
# ------------------------------------------------------------------------------


def test_a_photo_becomes_checked_lines_and_nothing_joins_the_cart(client, shop, reader):
    reader.reading = PrescriptionReading(
        is_prescription=True,
        medicines=[line("Testapa", "500mg"), line("Testape", "500mg"), line("Zzyqwx", "5mg")],
    )
    person = patient()
    read = upload(client, person).json()
    assert [(r["match"], r["quantity"]) for r in read["lines"]] == [
        ("sure", 14),
        ("check", 14),
        ("none", 14),
    ]
    assert read["lines"][0]["options"][0]["id"] == shop["napa"]
    assert client.get("/cart", headers=person["headers"]).json()["items"] == []

    again = client.get(f"/prescriptions/{read['id']}", headers=person["headers"])
    assert again.json()["lines"] == read["lines"]
    link = client.get(f"/prescriptions/{read['id']}/url", headers=person["headers"])
    assert link.status_code == 200
    assert "token=" in link.json()["url"]


def test_a_photo_that_is_not_a_prescription_is_refused_and_not_kept(client, shop, reader):
    reader.reading = PrescriptionReading(is_prescription=False, medicines=[])
    person = patient()
    assert upload(client, person).status_code == 422
    assert upload(client, person, b"%PDF-1.4").status_code == 415
    assert (
        sql("SELECT count(*) FROM public.prescriptions WHERE patient_id = %s", (person["id"],))[0][
            0
        ]
        == 0
    )


def test_the_photo_is_kept_when_the_model_is_down(client, shop, reader):
    reader.reading = None
    res = upload(client, patient())
    assert res.status_code == 201
    assert (res.json()["was_read"], res.json()["lines"]) == (False, [])


def test_prescriptions_are_private(client, shop, reader):
    owner, other = patient(), patient()
    prescription_id = upload(client, owner).json()["id"]
    for person in (other, shop):
        path = f"/prescriptions/{prescription_id}/url"
        assert client.get(path, headers=person["headers"]).status_code == 404
    assert (
        client.get(f"/prescriptions/{prescription_id}", headers=other["headers"]).status_code == 404
    )
    query = "SELECT id FROM public.prescriptions WHERE id = %s"
    assert len(as_user(owner["id"], query, (prescription_id,))) == 1
    assert as_user(other["id"], query, (prescription_id,)) == []
    assert as_user(shop["staff_id"], query, (prescription_id,)) == []
    # Nor can someone else's prescription be attached to a cart
    res = client.post(
        "/cart/items",
        headers=other["headers"],
        json={"items": [{"medicine_id": shop["napa"], "prescription_id": prescription_id}]},
    )
    assert res.status_code == 404


# ------------------------------------------------------------------------------
# The cart
# ------------------------------------------------------------------------------


def test_the_cart_can_be_customised(client, shop, reader):
    person = patient()
    prescription_id = fill_cart(client, person, shop)
    cart = client.get("/cart", headers=person["headers"]).json()
    # 14 at 1.25 is 17.50, which rounds up as money does
    assert cart["subtotal_bdt"] == 18

    others = client.get(f"/medicines/{shop['napa']}/alternatives", headers=person["headers"]).json()
    assert [o["id"] for o in others] == [shop["other"]]

    item = f"/cart/items/{shop['napa']}"
    cart = client.patch(item, headers=person["headers"], json={"quantity": 10}).json()
    assert cart["items"][0]["quantity"] == 10
    cart = client.patch(item, headers=person["headers"], json={"swap_to": shop["other"]}).json()
    assert [(i["medicine"]["id"], i["quantity"]) for i in cart["items"]] == [(shop["other"], 10)]
    assert cart["items"][0]["prescription_id"] == prescription_id

    cart = client.delete(f"/cart/items/{shop['other']}", headers=person["headers"]).json()
    assert cart["items"] == []
    assert client.patch(item, headers=person["headers"], json={"quantity": 0}).status_code == 422
    assert client.patch(item, headers=person["headers"], json={"quantity": 2}).status_code == 404


def test_the_cart_keeps_the_order_of_the_prescription(client, shop):
    person = patient()
    for wanted in ([shop["napa"], shop["strong"]], [shop["strong"], shop["napa"]]):
        items = {"items": [{"medicine_id": m, "quantity": 1} for m in wanted]}
        cart = client.post("/cart/items", headers=person["headers"], json=items).json()
        assert [i["medicine"]["id"] for i in cart["items"]] == wanted


def test_searching_finds_brands_and_generics(client, shop):
    person = patient()
    for words in ("testapa", "TESTACETAMOL 500"):
        found = client.get("/medicines", headers=person["headers"], params={"search": words}).json()
        assert shop["napa"] in [m["id"] for m in found]


def test_another_pharmacys_medicine_cannot_join_the_cart(client, shop, reader):
    person = patient()
    fill_cart(client, person, shop)
    pharmacy_id, medicine_id = str(uuid.uuid4()), str(uuid.uuid4())
    sql(
        "INSERT INTO public.pharmacies (id, name) VALUES (%s, %s)",
        (pharmacy_id, f"Other {pharmacy_id[:8]}"),
    )
    sql(
        "INSERT INTO public.pharmacy_medicines (id, pharmacy_id, source_id, name, price_bdt) "
        "VALUES (%s, %s, 'x', 'Elsewhere', 5)",
        (medicine_id, pharmacy_id),
    )
    try:
        items = {"items": [{"medicine_id": medicine_id}]}
        assert client.post("/cart/items", headers=person["headers"], json=items).status_code == 409
    finally:
        sql("DELETE FROM public.pharmacies WHERE id = %s", (pharmacy_id,))


# ------------------------------------------------------------------------------
# Ordering
# ------------------------------------------------------------------------------


def test_an_order_goes_from_the_cart_to_the_door(client, shop, reader):
    person, made = placed(client, shop)
    assert (made["status"], made["payment_status"], made["total_bdt"]) == (
        "placed",
        "on_delivery",
        78,
    )
    assert client.get("/cart", headers=person["headers"]).json()["items"] == []

    assert client.get("/pharmacy/orders/waiting", headers=shop["headers"]).json() == {"waiting": 1}
    seen = client.get(f"/pharmacy/orders/{made['id']}", headers=shop["headers"]).json()
    assert seen["full_address"] == (
        "House 12, Road 5, Dhanmondi, Dhaka City Corporation, Dhaka City"
    )
    assert seen["sources"][0]["lines"] == ["Tab Testapa 500mg · 1+0+1 · 7 days"]
    photo_id = seen["sources"][0]["id"]
    assert client.get(f"/prescriptions/{photo_id}/url", headers=shop["headers"]).status_code == 200

    for action, status in (
        ("accept", "accepted"),
        ("pack", "packed"),
        ("send", "on_the_way"),
        ("deliver", "delivered"),
    ):
        res = client.post(f"/pharmacy/orders/{made['id']}/{action}", headers=shop["headers"])
        assert (res.status_code, res.json()["status"]) == (200, status)
        # The same step twice is refused
        again = client.post(f"/pharmacy/orders/{made['id']}/{action}", headers=shop["headers"])
        assert again.status_code == 409
    mine = client.get(f"/orders/{made['id']}", headers=person["headers"]).json()
    assert (mine["status"], mine["payment_status"]) == ("delivered", "paid")


def test_an_order_needs_a_prescription(client, shop):
    person = patient()
    client.post(
        "/cart/items",
        headers=person["headers"],
        json={"items": [{"medicine_id": shop["napa"], "quantity": 2}]},
    )
    res = order(client, person)
    assert res.status_code == 400
    assert "prescription" in res.json()["detail"]


def test_prices_and_stock_are_checked_when_ordering(client, shop, reader):
    person = patient()
    assert order(client, person).status_code == 400  # An empty cart
    fill_cart(client, person, shop)
    sql("UPDATE public.pharmacy_medicines SET price_bdt = 9 WHERE id = %s", (shop["napa"],))
    assert order(client, person, expected_total_bdt=78).status_code == 409
    sql("UPDATE public.pharmacy_medicines SET in_stock = false WHERE id = %s", (shop["napa"],))
    res = order(client, person)
    assert res.status_code == 409
    assert "Testapa" in res.json()["detail"]


def test_a_later_price_never_changes_an_order(client, shop, reader):
    person, made = placed(client, shop)
    sql("UPDATE public.pharmacy_medicines SET price_bdt = 99 WHERE id = %s", (shop["napa"],))
    mine = client.get("/orders/me", headers=person["headers"]).json()
    assert (mine[0]["total_bdt"], mine[0]["items"][0]["unit_price_bdt"]) == (78, 1.25)


def test_a_closed_pharmacy_takes_no_orders(client, shop, reader):
    person = patient()
    fill_cart(client, person, shop)
    details = {"is_open": False, "delivery_fee_bdt": 60, "delivery_fee_outside_bdt": 120}
    assert client.put("/pharmacy/me", headers=shop["headers"], json=details).status_code == 200
    assert order(client, person).status_code == 409


def test_pressing_order_many_times_makes_one_order(client, shop, reader):
    person = patient()
    fill_cart(client, person, shop)
    body = {**ADDRESS, "expected_total_bdt": 78}
    with ThreadPoolExecutor(8) as pool:
        codes = list(
            pool.map(
                lambda _: client.post("/orders", headers=person["headers"], json=body).status_code,
                range(8),
            )
        )
    assert codes.count(201) == 1
    assert len(client.get("/orders/me", headers=person["headers"]).json()) == 1


def test_bad_contact_details_are_refused(client, shop, reader):
    person = patient()
    fill_cart(client, person, shop)
    assert order(client, person, phone="12345").status_code == 422
    assert order(client, person, address="Dhaka").status_code == 422


def test_the_delivery_fee_depends_on_where_the_order_goes(client, shop, reader):
    person = patient()
    places = client.get("/medicines/delivery-areas", headers=person["headers"]).json()
    assert places[0]["name"] == "Dhaka City"
    assert "Mirpur 10" in places[0]["districts"][0]["areas"]

    fill_cart(client, person, shop)
    sylhet = {"region": "Sylhet", "district": "Sylhet", "area": ""}
    # A district belongs to one region
    assert order(client, person, region="Sylhet").status_code == 422
    assert order(client, person, **sylhet).status_code == 409  # Shown the Dhaka fee
    made = order(client, person, **sylhet, expected_total_bdt=138)
    assert made.status_code == 201, made.text
    assert (made.json()["delivery_fee_bdt"], made.json()["total_bdt"]) == (120, 138)


def coupon(client: TestClient, shop: dict, **changes):
    body = {"code": "save10", "percent_off": 10, **changes}
    return client.post("/pharmacy/coupons", headers=shop["headers"], json=body)


def test_a_coupon_takes_a_share_off_the_medicines_once(client, shop, reader):
    assert coupon(client, shop).json()[0]["code"] == "SAVE10"
    assert coupon(client, shop).status_code == 409
    person = patient()
    fill_cart(client, person, shop, quantity=100)

    def check(code: str):
        return client.post("/cart/coupon", headers=person["headers"], json={"code": code})

    assert check("save10").json() == {"code": "SAVE10", "percent_off": 10, "min_subtotal_bdt": 0}
    assert check("NOTREAL").status_code == 404
    # 100 at 1.25 is 125, and 10% of that is 12.50, which rounds up to 13
    assert order(client, person, coupon_code="SAVE10").status_code == 409
    made = order(client, person, coupon_code="SAVE10", expected_total_bdt=172)
    assert made.status_code == 201, made.text
    assert [made.json()[k] for k in ("discount_bdt", "coupon_code", "total_bdt")] == [
        13,
        "SAVE10",
        172,
    ]

    fill_cart(client, person, shop, quantity=100)
    assert check("SAVE10").status_code == 409
    again = order(client, person, coupon_code="SAVE10", expected_total_bdt=172)
    assert "already used" in again.json()["detail"]
    # A cancelled order gives the coupon back
    path = f"/orders/{made.json()['id']}/cancel"
    client.post(path, headers=person["headers"], json={})
    assert check("SAVE10").status_code == 200


def test_coupons_can_end_need_a_minimum_and_stay_private(client, shop, reader):
    coupon(client, shop, code="OLD", last_day="2026-01-01")
    coupons = coupon(client, shop, code="BIG", min_subtotal_bdt=500).json()
    person = patient()
    fill_cart(client, person, shop)
    for code, status in (("OLD", 404), ("BIG", 409)):
        res = client.post("/cart/coupon", headers=person["headers"], json={"code": code})
        assert res.status_code == status
        placing = order(client, person, coupon_code=code, expected_total_bdt=76)
        assert placing.status_code == 409
    query = "SELECT id FROM public.pharmacy_coupons WHERE pharmacy_id = %s"
    assert len(as_user(shop["staff_id"], query, (shop["id"],))) == 2
    assert as_user(person["id"], query, (shop["id"],)) == []
    assert client.get("/pharmacy/coupons", headers=person["headers"]).status_code == 403
    path = f"/pharmacy/coupons/{coupons[0]['id']}"
    assert len(client.delete(path, headers=shop["headers"]).json()) == 1
    assert client.delete(path, headers=shop["headers"]).status_code == 404


def test_a_monthly_order_is_due_again_after_a_month(client, shop, reader):
    person, made = placed(client, shop, monthly=True)

    def due() -> bool:
        orders = client.get("/orders/me", headers=person["headers"]).json()
        return any(o["repeat_due"] for o in orders)

    assert made["monthly"] is True
    sql(
        "UPDATE public.medicine_orders SET status = 'delivered', placed_at = now() - interval "
        "'31 days' WHERE id = %s",
        (made["id"],),
    )
    assert due() is True
    other = patient()
    path = f"/orders/{made['id']}"
    assert client.post(f"{path}/repeat", headers=other["headers"]).status_code == 404
    assert client.post(f"{path}/stop-monthly", headers=other["headers"]).status_code == 404

    cart = client.post(f"{path}/repeat", headers=person["headers"]).json()
    assert [(i["medicine"]["id"], i["quantity"]) for i in cart["items"]] == [(shop["napa"], 14)]
    assert cart["has_prescription"] is True
    # Filling the cart orders nothing. Placing the new order ends the reminder
    assert due() is True
    newer = order(client, person).json()
    assert due() is False
    # Something small bought during the month does not stand in for the monthly order
    sql(
        "UPDATE public.medicine_orders SET placed_at = now() - interval '10 days' WHERE id = %s",
        (newer["id"],),
    )
    assert due() is True


def test_the_monthly_reminder_can_be_stopped(client, shop, reader):
    person, made = placed(client, shop, monthly=True)
    res = client.post(f"/orders/{made['id']}/stop-monthly", headers=person["headers"])
    assert res.json()["monthly"] is False


# ------------------------------------------------------------------------------
# bKash and Nagad
# ------------------------------------------------------------------------------


def test_online_payment_waits_for_the_pharmacys_own_number(client, shop, reader):
    person = patient()
    fill_cart(client, person, shop)
    assert order(client, person, payment=bkash(txid())).status_code == 400
    take_bkash(shop)
    res = order(client, person, payment=bkash(txid()))
    assert (res.status_code, res.json()["payment_status"]) == (201, "checking")
    accepted = client.post(f"/pharmacy/orders/{res.json()['id']}/accept", headers=shop["headers"])
    assert accepted.json()["payment_status"] == "paid"


def test_a_transaction_id_pays_once(client, shop, reader):
    take_bkash(shop)
    used = txid()
    placed(client, shop, payment=bkash(used))
    person = patient()
    fill_cart(client, person, shop)
    assert order(client, person, payment=bkash(used)).status_code == 409
    # And an order's payment cannot pay for a visit either
    with pytest.raises(psycopg2.errors.UniqueViolation):
        sql(
            "INSERT INTO public.payments (payer_id, purpose, amount_bdt, method, sender_number, "
            "transaction_id) VALUES (%s, 'doctor_dues', 10, 'bkash', '01912345678', %s)",
            (person["id"], used),
        )


def test_cancelling_a_paid_order_owes_a_refund(client, shop, reader):
    take_bkash(shop)
    person, made = placed(client, shop, payment=bkash(txid()))
    path = f"/orders/{made['id']}/cancel"
    cancelled = client.post(path, headers=person["headers"], json={"reason": "Changed my mind"})
    assert (cancelled.json()["status"], cancelled.json()["payment_status"]) == (
        "cancelled",
        "refund_due",
    )
    waiting = client.get("/pharmacy/orders?view=refunds", headers=shop["headers"]).json()
    assert [o["id"] for o in waiting] == [made["id"]]
    refunded = client.post(
        f"/pharmacy/orders/{made['id']}/refund",
        headers=shop["headers"],
        json={"transaction_id": txid()},
    )
    assert refunded.json()["payment_status"] == "refunded"


def test_money_that_never_arrived_is_not_owed_back(client, shop, reader):
    take_bkash(shop)
    _, made = placed(client, shop, payment=bkash(txid()))
    res = client.post(
        f"/pharmacy/orders/{made['id']}/reject",
        headers=shop["headers"],
        json={"reason": "No payment found", "money_received": False},
    )
    assert (res.json()["status"], res.json()["payment_status"]) == ("rejected", "not_paid")


# ------------------------------------------------------------------------------
# Who may do what
# ------------------------------------------------------------------------------


def test_a_packed_order_can_no_longer_be_cancelled_by_the_patient(client, shop, reader):
    person, made = placed(client, shop)
    for action in ("accept", "pack"):
        client.post(f"/pharmacy/orders/{made['id']}/{action}", headers=shop["headers"])
    res = client.post(f"/orders/{made['id']}/cancel", headers=person["headers"], json={})
    assert res.status_code == 409


def test_orders_stay_between_the_patient_and_the_pharmacy(client, shop, reader):
    person, made = placed(client, shop)
    other = patient()
    assert client.get(f"/orders/{made['id']}", headers=other["headers"]).status_code == 404
    cancel = client.post(f"/orders/{made['id']}/cancel", headers=other["headers"], json={})
    assert cancel.status_code == 404
    query = "SELECT id FROM public.medicine_orders WHERE id = %s"
    assert len(as_user(person["id"], query, (made["id"],))) == 1
    assert len(as_user(shop["staff_id"], query, (made["id"],))) == 1
    assert as_user(other["id"], query, (made["id"],)) == []
    # Roles do not cross over
    assert client.get("/pharmacy/orders", headers=person["headers"]).status_code == 403
    assert client.get("/cart", headers=shop["headers"]).status_code == 403
    assert client.get("/records/me", headers=shop["headers"]).status_code == 403


def test_clients_cannot_write_directly(shop):
    for query in (
        "UPDATE public.pharmacy_medicines SET price_bdt = 1 RETURNING id",
        "DELETE FROM public.medicine_orders RETURNING id",
        "SELECT public.step_medicine_order(gen_random_uuid(), 'accept')",
    ):
        with pytest.raises(psycopg2.errors.InsufficientPrivilege):
            as_user(shop["staff_id"], query)


def test_the_pharmacy_sets_prices_only_for_its_own_medicines(client, shop):
    path = f"/pharmacy/medicines/{shop['napa']}"
    change = {"price_bdt": 2.5, "in_stock": False}
    changed = client.put(path, headers=shop["headers"], json=change)
    assert (changed.json()["price_bdt"], changed.json()["in_stock"]) == (2.5, False)
    listed = client.get("/pharmacy/medicines?search=testapa", headers=shop["headers"]).json()
    assert listed["total"] == 2
    missing = client.put(
        f"/pharmacy/medicines/{uuid.uuid4()}", headers=shop["headers"], json=change
    )
    assert missing.status_code == 404


def test_an_admin_invites_and_removes_staff(client, shop):
    admin = account(UserRole.ADMIN, "Admin")
    email = gmail()
    path = f"/admin/pharmacies/{shop['id']}/staff"
    invited = client.post(path, headers=admin["headers"], json={"email": email})
    assert invited.status_code == 201, invited.text
    staff = next(p for p in invited.json() if p["id"] == shop["id"])["staff"]
    assert {s["email"]: s["status"] for s in staff} == {shop["email"]: "active", email: "invited"}
    assert client.post(path, headers=admin["headers"], json={"email": email}).status_code == 409

    keeper = next(s for s in staff if s["email"] == shop["email"])
    client.delete(f"/admin/pharmacies/staff/{keeper['id']}", headers=admin["headers"])
    assert client.get("/pharmacy/orders", headers=shop["headers"]).status_code == 403
    assert client.get("/admin/pharmacies", headers=shop["headers"]).status_code == 403


def test_a_patient_with_history_cannot_become_the_pharmacy(client, shop, reader):
    email = gmail()
    person = account(UserRole.PATIENT, "Has History", email)
    assert upload(client, person).status_code == 201
    sql(
        "INSERT INTO public.pharmacy_staff (pharmacy_id, email) VALUES (%s, %s)",
        (shop["id"], email),
    )
    assert client.post("/assistant/claim", headers=person["headers"]).status_code == 409
    assert role_of(person["id"]) == "patient"


def test_medicines_from_a_doctors_record(client, shop):
    doctor, person = account(UserRole.DOCTOR, "Dr. Record"), patient()
    doctor_id, record_id = str(uuid.uuid4()), str(uuid.uuid4())
    sql(
        "INSERT INTO public.doctor_profiles (id, user_id, verification_status, city, "
        "consultation_fee) VALUES (%s, %s, 'approved', 'Dhaka', 500)",
        (doctor_id, doctor["id"]),
    )
    sql(
        "INSERT INTO public.appointments (patient_id, doctor_id, status, scheduled_start, "
        "scheduled_end) VALUES (%s, %s, 'completed', now() - interval '2 hour', "
        "now() - interval '1 hour')",
        (person["id"], doctor_id),
    )
    sql(
        "INSERT INTO public.medical_records (id, doctor_id, patient_id, diagnosis, medicines) "
        "VALUES (%s, %s, %s, 'Private', "
        '\'[{"name": "Tab. Testapa 500 mg", "frequency": "1+1+1", "duration": "5 days"}]\')',
        (record_id, doctor_id, person["id"]),
    )
    path = f"/prescriptions/from-record/{record_id}"
    assert client.get(path, headers=person["headers"]).status_code == 404  # Still a draft
    sql(
        "UPDATE public.medical_records SET status = 'sent', sent_at = now() WHERE id = %s",
        (record_id,),
    )
    found = client.get(path, headers=person["headers"]).json()
    assert [(r["match"], r["quantity"]) for r in found] == [("sure", 15)]
    assert client.get(path, headers=patient()["headers"]).status_code == 404

    item = {"medicine_id": shop["napa"], "quantity": 15, "record_id": record_id}
    client.post("/cart/items", headers=person["headers"], json={"items": [item]})
    made = order(client, person)
    assert made.status_code == 201, made.text
    seen = client.get(f"/pharmacy/orders/{made.json()['id']}", headers=shop["headers"])
    source = seen.json()["sources"][0]
    assert (source["kind"], source["doctor_name"]) == ("record", "Dr. Record")
    # The pharmacy sees the medicines and never the diagnosis
    assert "Private" not in seen.text


def test_closing_an_account_waits_for_orders_then_erases_the_address(client, shop, reader):
    email = f"{uuid.uuid4()}@example.com"
    made_account = client.post(
        "/auth/register-patient",
        json={"email": email, "password": "Str0ng-pass-123", "full_name": "Leaving Soon"},
    )
    assert made_account.status_code == 201, made_account.text
    user_id = sql("SELECT id FROM auth.users WHERE email = %s", (email,))[0][0]
    token = create_mock_jwt(user_id, email, UserRole.PATIENT, "Leaving Soon")
    person = {"id": user_id, "headers": {"Authorization": f"Bearer {token}"}}
    fill_cart(client, person, shop)
    made = order(client, person).json()
    assert client.delete("/me", headers=person["headers"]).status_code == 409
    client.post(f"/orders/{made['id']}/cancel", headers=person["headers"], json={})
    closed = client.delete("/me", headers=person["headers"])
    assert closed.status_code == 200, closed.text
    row = sql(
        "SELECT recipient_name, address FROM public.medicine_orders WHERE id = %s", (made["id"],)
    )[0]
    assert ADDRESS["address"] not in row and ADDRESS["recipient_name"] not in row
    assert (
        sql("SELECT count(*) FROM public.prescriptions WHERE patient_id = %s", (person["id"],))[0][
            0
        ]
        == 0
    )
