"""The patient's medicine cart. Prices are read from the pharmacy each time, never stored."""

from datetime import UTC, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

from fastapi import HTTPException, status
from postgrest import SyncPostgrestClient

from app.schemas.pharmacy import Cart, CartAdd, CartChange, CartItem, Pharmacy, PharmacyMedicine
from app.services.pharmacy_service import MEDICINE_FIELDS, PHARMACY_FIELDS, admin_client

MAX_CART_ITEMS = 40


def get_cart(patient_id: str, db: SyncPostgrestClient) -> Cart:
    rows: Any = (
        db.table("cart_items")
        .select(f"*, pharmacy_medicines({MEDICINE_FIELDS}, pharmacies({PHARMACY_FIELDS}))")
        .eq("patient_id", patient_id)
        .order("added_at")
        .order("medicine_id")
        .execute()
        .data
        or []
    )
    if not rows:
        return Cart(
            items=[], subtotal_bdt=0, delivery_fee_bdt=0, total_bdt=0, has_prescription=False
        )
    items, total = [], Decimal(0)
    for row in rows:
        line = Decimal(str(row["pharmacy_medicines"]["price_bdt"])) * row["quantity"]
        total += line
        items.append(
            CartItem(
                medicine=PharmacyMedicine.model_validate(row["pharmacy_medicines"]),
                quantity=row["quantity"],
                prescription_id=row["prescription_id"],
                record_id=row["record_id"],
                line_total_bdt=float(line),
            )
        )
    pharmacy = Pharmacy.model_validate(rows[0]["pharmacy_medicines"]["pharmacies"])
    # The same rounding as the database uses when the order is placed
    subtotal = max(1, int(total.quantize(Decimal(1), rounding=ROUND_HALF_UP)))
    return Cart(
        pharmacy=pharmacy,
        items=items,
        subtotal_bdt=subtotal,
        delivery_fee_bdt=pharmacy.delivery_fee_bdt,
        total_bdt=subtotal + pharmacy.delivery_fee_bdt,
        has_prescription=any(i.prescription_id or i.record_id for i in items),
    )


def _check_sources(patient_id: str, items: list[CartAdd], db: SyncPostgrestClient) -> None:
    """A medicine may only point at the patient's own prescription or a record sent to them."""
    for table, ids in (
        ("prescriptions", {i.prescription_id for i in items if i.prescription_id}),
        ("medical_records", {i.record_id for i in items if i.record_id}),
    ):
        if not ids:
            continue
        query = db.table(table).select("id").in_("id", list(ids)).eq("patient_id", patient_id)
        if table == "medical_records":
            query = query.eq("status", "sent")
        if len(query.execute().data or []) != len(ids):
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Prescription not found"
            )


def _pharmacies_of(client: Any, medicine_ids: set[str]) -> set[str]:
    rows = (
        client.table("pharmacy_medicines")
        .select("id, pharmacy_id")
        .in_("id", list(medicine_ids))
        .execute()
        .data
        or []
    )
    if len(rows) != len(medicine_ids):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Medicine not found")
    return {str(r["pharmacy_id"]) for r in rows}


def add(patient_id: str, items: list[CartAdd], db: SyncPostgrestClient) -> Cart:
    """Adds medicines. One already in the cart takes the new quantity rather than doubling."""
    client = admin_client()
    _check_sources(patient_id, items, db)
    cart = get_cart(patient_id, db)
    wanted = {i.medicine_id: i.model_dump() for i in items}
    pharmacies = _pharmacies_of(client, set(wanted))
    if cart.pharmacy:
        pharmacies.add(cart.pharmacy.id)
    if len(pharmacies) > 1:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="One order goes to one pharmacy. Finish or empty this cart first.",
        )
    in_cart = {i.medicine.id: i for i in cart.items}
    if len(set(in_cart) | set(wanted)) > MAX_CART_ITEMS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"A cart holds up to {MAX_CART_ITEMS} medicines",
        )
    for medicine_id, row in wanted.items():
        # Searching for a prescribed medicine again must not make it lose its prescription
        if medicine_id in in_cart and not row["prescription_id"] and not row["record_id"]:
            row["prescription_id"] = in_cart[medicine_id].prescription_id
            row["record_id"] = in_cart[medicine_id].record_id
    # A moment apart, so the cart keeps the order of the prescription, even after a brand is swapped
    now = datetime.now(UTC)
    client.table("cart_items").upsert(
        [
            {
                "patient_id": patient_id,
                **row,
                "added_at": (now + timedelta(milliseconds=place)).isoformat(),
            }
            for place, row in enumerate(wanted.values())
        ]
    ).execute()
    return get_cart(patient_id, db)


def change(patient_id: str, medicine_id: str, payload: CartChange, db: SyncPostgrestClient) -> Cart:
    client = admin_client()
    cart = get_cart(patient_id, db)
    item = next((i for i in cart.items if i.medicine.id == medicine_id), None)
    if not item:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="This medicine isn't in your cart"
        )
    changes: dict[str, Any] = {"quantity": payload.quantity or item.quantity}
    if payload.swap_to and payload.swap_to != medicine_id:
        if any(i.medicine.id == payload.swap_to for i in cart.items):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT, detail="That brand is already in your cart"
            )
        if cart.pharmacy and _pharmacies_of(client, {payload.swap_to}) != {cart.pharmacy.id}:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Medicine not found")
        changes["medicine_id"] = payload.swap_to
    # One update, so a swapped medicine keeps its place and its prescription
    client.table("cart_items").update(changes).eq("patient_id", patient_id).eq(
        "medicine_id", medicine_id
    ).execute()
    return get_cart(patient_id, db)


def remove(patient_id: str, medicine_id: str, db: SyncPostgrestClient) -> Cart:
    admin_client().table("cart_items").delete().eq("patient_id", patient_id).eq(
        "medicine_id", medicine_id
    ).execute()
    return get_cart(patient_id, db)
