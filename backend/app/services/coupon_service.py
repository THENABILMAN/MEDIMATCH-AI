"""Coupon codes. The pharmacy makes them, and the database checks them again when an order is placed."""

from datetime import datetime
from typing import Any

from fastapi import HTTPException, status
from postgrest import APIError, SyncPostgrestClient

from app.schemas.pharmacy import Coupon, CouponCreate, CouponOffer
from app.services.audit_service import log_audit_event
from app.services.cart_service import get_cart
from app.services.chamber_day import DHAKA
from app.services.pharmacy_service import admin_client, pharmacy_id_of


def check(patient_id: str, code: str, db: SyncPostgrestClient) -> CouponOffer:
    """What a code takes off this patient's cart, or why it can't be used."""
    cart = get_cart(patient_id, db)
    if not cart.pharmacy:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Your cart is empty.")
    client = admin_client()
    rows: Any = (
        client.table("pharmacy_coupons")
        .select("*")
        .eq("pharmacy_id", cart.pharmacy.id)
        .eq("code", code)
        .execute()
        .data
    )
    today = datetime.now(DHAKA).date().isoformat()
    if not rows or (rows[0]["last_day"] and rows[0]["last_day"] < today):
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="This coupon code is not valid."
        )
    offer = CouponOffer.model_validate(rows[0])
    if cart.subtotal_bdt < offer.min_subtotal_bdt:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"This coupon needs medicines worth at least ৳{offer.min_subtotal_bdt}.",
        )
    used = (
        client.table("medicine_orders")
        .select("id")
        .eq("patient_id", patient_id)
        .eq("pharmacy_id", cart.pharmacy.id)
        .eq("coupon_code", code)
        .not_.in_("status", ["rejected", "cancelled"])
        .limit(1)
        .execute()
        .data
    )
    if used:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail="You have already used this coupon."
        )
    return offer


def list_for_pharmacy(user_id: str) -> list[Coupon]:
    rows = (
        admin_client()
        .table("pharmacy_coupons")
        .select("*")
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .order("created_at", desc=True)
        .execute()
        .data
        or []
    )
    return [Coupon.model_validate(r) for r in rows]


def create(user_id: str, payload: CouponCreate) -> list[Coupon]:
    pharmacy_id = pharmacy_id_of(user_id)
    try:
        row = (
            admin_client()
            .table("pharmacy_coupons")
            .insert({"pharmacy_id": pharmacy_id, **payload.model_dump(mode="json")})
            .execute()
            .data[0]
        )
    except APIError as e:
        if e.code != "23505":
            raise
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail="You already have a coupon with this code"
        ) from e
    _log(user_id, str(row["id"]), "CREATED", payload.code)
    return list_for_pharmacy(user_id)


def remove(user_id: str, coupon_id: str) -> list[Coupon]:
    rows = (
        admin_client()
        .table("pharmacy_coupons")
        .delete()
        .eq("id", coupon_id)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .execute()
        .data
    )
    if not rows:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Coupon not found")
    _log(user_id, coupon_id, "REMOVED", rows[0]["code"])
    return list_for_pharmacy(user_id)


def _log(user_id: str, coupon_id: str, action: str, code: str) -> None:
    log_audit_event(
        actor_id=user_id,
        action=f"PHARMACY_COUPON_{action}",
        target_type="pharmacy_coupons",
        target_id=coupon_id,
        metadata={"code": code},
    )
