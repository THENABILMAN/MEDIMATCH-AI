"""Medicine orders, from the patient's cart to their door.

Every step runs in a locked database function, so the patient and the pharmacy can never move an
order two ways at once.
"""

from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import HTTPException, status
from postgrest import SyncPostgrestClient
from postgrest.types import CountMethod

from app.core.config import settings
from app.core.parallel import together
from app.schemas.pharmacy import (
    Cart,
    CartAdd,
    Order,
    OrderCreate,
    OrderItem,
    OrderRefund,
    OrderReject,
    OrderView,
    Pharmacy,
    PharmacyOrder,
    PrescriptionSource,
)
from app.services.audit_service import log_audit_event
from app.services.cart_service import add, get_cart
from app.services.delivery_areas import is_place
from app.services.payment_service import call
from app.services.pharmacy_service import PHARMACY_FIELDS, admin_client, pharmacy_id_of

ORDER_FIELDS = f"*, pharmacies({PHARMACY_FIELDS}), medicine_order_items(*)"
LIST_SIZE = 100
MONTH = timedelta(days=30)
VIEWS: dict[str, tuple[str, list[str]]] = {
    "new": ("status", ["placed"]),
    "active": ("status", ["accepted", "packed", "on_the_way"]),
    "refunds": ("payment_status", ["refund_due"]),
    "done": ("status", ["delivered", "rejected", "cancelled"]),
}


def _order(row: dict[str, Any]) -> Order:
    items = sorted(row["medicine_order_items"], key=lambda i: (i["name"], i["id"]))
    return Order(
        **{k: v for k, v in row.items() if k not in ("pharmacies", "medicine_order_items")},
        pharmacy=Pharmacy.model_validate(row["pharmacies"]),
        items=[OrderItem.model_validate(i) for i in items],
    )


def _not_found() -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Order not found")


def _log(actor_id: str, order_id: str, action: str) -> None:
    log_audit_event(
        actor_id=actor_id,
        action=f"MEDICINE_ORDER_{action}",
        target_type="medicine_orders",
        target_id=order_id,
    )


# ------------------------------------------------------------------------------
# The patient
# ------------------------------------------------------------------------------


def place(patient_id: str, payload: OrderCreate, db: SyncPostgrestClient) -> Order:
    if not is_place(payload.region, payload.district):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Choose a region and a city or district from the list.",
        )
    cart = get_cart(patient_id, db)
    if not cart.pharmacy:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Your cart is empty.")
    payment = payload.payment
    result = call(
        "place_medicine_order",
        {
            "p_patient_id": patient_id,
            "p_pharmacy_id": cart.pharmacy.id,
            "p_recipient_name": payload.recipient_name,
            "p_phone": payload.phone,
            "p_address": payload.address,
            "p_region": payload.region,
            "p_district": payload.district,
            "p_area": payload.area or None,
            "p_note": payload.note or None,
            "p_monthly": payload.monthly,
            "p_coupon_code": payload.coupon_code,
            "p_method": payment.method if payment else "cash",
            "p_sender_number": payment.sender_number if payment else None,
            "p_transaction_id": payment.transaction_id if payment else None,
            "p_expected_total": payload.expected_total_bdt,
            "p_max_active": settings.MAX_ACTIVE_ORDERS,
        },
    )
    _log(patient_id, result["order_id"], "PLACED")
    return get_mine(patient_id, result["order_id"], db)


def list_mine(patient_id: str, db: SyncPostgrestClient) -> list[Order]:
    rows: Any = (
        db.table("medicine_orders")
        .select(ORDER_FIELDS)
        .eq("patient_id", patient_id)
        .order("placed_at", desc=True)
        .limit(LIST_SIZE)
        .execute()
        .data
        or []
    )
    orders = [_order(r) for r in rows]
    kept = [o for o in orders if o.status not in ("rejected", "cancelled")]
    monthly = next((o for o in kept if o.monthly), None)
    if monthly and monthly.status == "delivered":
        due_at = monthly.placed_at + MONTH
        # A small order during the month changes nothing. Any order after it is up ends the reminder
        monthly.repeat_due = due_at <= datetime.now(UTC) and all(o.placed_at < due_at for o in kept)
    return orders


def repeat(patient_id: str, order_id: str, db: SyncPostgrestClient) -> Cart:
    """Puts an earlier order's medicines back in the cart, at today's prices. Nothing is ordered."""
    order = get_mine(patient_id, order_id, db)
    items = [
        CartAdd(
            medicine_id=i.medicine_id,
            quantity=i.quantity,
            prescription_id=i.prescription_id,
            record_id=i.record_id,
        )
        for i in order.items
        if i.medicine_id
    ]
    if not items:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail="The pharmacy no longer sells these."
        )
    return add(patient_id, items, db)


def stop_monthly(patient_id: str, order_id: str, db: SyncPostgrestClient) -> Order:
    get_mine(patient_id, order_id, db)
    admin_client().table("medicine_orders").update({"monthly": False}).eq("id", order_id).eq(
        "patient_id", patient_id
    ).execute()
    _log(patient_id, order_id, "STOP_MONTHLY")
    return get_mine(patient_id, order_id, db)


def get_mine(patient_id: str, order_id: str, db: SyncPostgrestClient) -> Order:
    rows: Any = (
        db.table("medicine_orders")
        .select(ORDER_FIELDS)
        .eq("id", order_id)
        .eq("patient_id", patient_id)
        .execute()
        .data
    )
    if not rows:
        raise _not_found()
    return _order(rows[0])


def cancel(patient_id: str, order_id: str, reason: str, db: SyncPostgrestClient) -> Order:
    call(
        "step_medicine_order",
        {
            "p_order_id": order_id,
            "p_action": "cancel",
            "p_patient_id": patient_id,
            "p_reason": reason or None,
        },
    )
    _log(patient_id, order_id, "CANCEL")
    return get_mine(patient_id, order_id, db)


# ------------------------------------------------------------------------------
# The pharmacy
# ------------------------------------------------------------------------------


def waiting_count(user_id: str) -> int:
    res = (
        admin_client()
        .table("medicine_orders")
        .select("id", count=CountMethod.exact)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .eq("status", "placed")
        .limit(1)
        .execute()
    )
    return res.count or 0


def list_for_pharmacy(user_id: str, view: OrderView) -> list[Order]:
    column, values = VIEWS[view]
    rows = (
        admin_client()
        .table("medicine_orders")
        .select(ORDER_FIELDS)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .in_(column, values)
        # Whoever has waited longest is first. Finished orders show the latest
        .order("placed_at", desc=view == "done")
        .limit(LIST_SIZE)
        .execute()
        .data
        or []
    )
    return [_order(r) for r in rows]


def _photo_line(line: dict[str, str]) -> str:
    medicine = " ".join(filter(None, (line["form"], line["name"], line["strength"])))
    return " · ".join(filter(None, (medicine, line["dose"], line["duration"])))


def _record_line(medicine: dict[str, str]) -> str:
    keys = ("name", "dose", "frequency", "duration", "instructions")
    return " · ".join(medicine[key] for key in keys if medicine.get(key))


def _sources(client: Any, order: Order) -> list[PrescriptionSource]:
    """What was prescribed, for the pharmacist to compare. Never the diagnosis or advice."""

    def rows(table: str, fields: str, ids: set[str | None]) -> Any:
        wanted = [i for i in ids if i]
        if not wanted:
            return []
        return client.table(table).select(fields).in_("id", wanted).execute().data or []

    photos, records = together(
        lambda: rows("prescriptions", "id, lines", {i.prescription_id for i in order.items}),
        lambda: rows(
            "medical_records",
            "id, sent_at, medicines, doctor_profiles(listed_name, profiles(full_name))",
            {i.record_id for i in order.items},
        ),
    )
    sources = [
        PrescriptionSource(
            kind="photo", id=str(r["id"]), lines=[_photo_line(line) for line in r["lines"]]
        )
        for r in photos
    ]
    for r in records:
        doctor = r.get("doctor_profiles") or {}
        sources.append(
            PrescriptionSource(
                kind="record",
                id=str(r["id"]),
                doctor_name=(doctor.get("profiles") or {}).get("full_name")
                or doctor.get("listed_name"),
                written_at=r.get("sent_at"),
                lines=[_record_line(m) for m in r["medicines"] or []],
            )
        )
    return sources


def get_for_pharmacy(user_id: str, order_id: str) -> PharmacyOrder:
    client = admin_client()
    rows = (
        client.table("medicine_orders")
        .select(ORDER_FIELDS)
        .eq("id", order_id)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .execute()
        .data
    )
    if not rows:
        raise _not_found()
    order = _order(rows[0])
    return PharmacyOrder(**order.model_dump(), sources=_sources(client, order))


def step(user_id: str, order_id: str, action: str, **details: Any) -> PharmacyOrder:
    call(
        "step_medicine_order",
        {
            "p_order_id": order_id,
            "p_action": action,
            "p_pharmacy_id": pharmacy_id_of(user_id),
            **details,
        },
    )
    _log(user_id, order_id, action.upper())
    return get_for_pharmacy(user_id, order_id)


def reject(user_id: str, order_id: str, payload: OrderReject) -> PharmacyOrder:
    return step(
        user_id,
        order_id,
        "reject",
        p_reason=payload.reason,
        p_money_received=payload.money_received,
    )


def refund(user_id: str, order_id: str, payload: OrderRefund) -> PharmacyOrder:
    return step(
        user_id,
        order_id,
        "refund",
        p_refund_transaction_id=payload.transaction_id,
        p_money_received=not payload.never_received,
    )
