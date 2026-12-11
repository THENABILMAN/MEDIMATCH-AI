"""bKash and Nagad payments, checked by hand.

People send money to MediMatch's number and paste the transaction ID. An admin compares it with
the money received, then verifies or rejects it. Every change runs in a locked database function.
"""

import time
from typing import Any, Literal

from fastapi import HTTPException, status
from postgrest import APIError, SyncPostgrestClient

from app.core.config import settings
from app.core.supabase import get_supabase_admin_client
from app.schemas.appointment import AppointmentResponse
from app.schemas.payment import (
    AdminPayment,
    AdminPaymentPage,
    Payment,
    PaymentInfo,
    PaymentSubmit,
)
from app.services.audit_service import log_audit_event

AdminView = Literal["pending", "refunds", "all"]
MY_PAYMENTS_SHOWN = 50


def _client() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Database service unavailable"
        )
    return client


def call(function: str, params: dict[str, Any]) -> dict[str, Any]:
    """Runs a locked function and turns its outcome into an API response."""
    try:
        result = _client().rpc(function, params).execute().data
    except APIError as e:
        if e.code == "23505":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This transaction ID has already been used.",
            ) from e
        raise
    if not result:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The payment could not be saved. Please try again.",
        )
    if not result.get("success"):
        raise HTTPException(
            status_code=result.get("code", 400), detail=result.get("error", "Request failed")
        )
    return result


_last_release = 0.0


def release_expired_holds() -> None:
    """Frees serials whose deposit never arrived, at most every few seconds.

    A hold lasts half an hour, so freeing it a few seconds late changes nothing, and taking a
    serial frees expired holds itself inside its lock. Reads no longer pay a trip each time.
    """
    global _last_release
    now = time.monotonic()
    if now - _last_release < settings.HOLD_RELEASE_EVERY_SECONDS:
        return
    _last_release = now
    _client().rpc("release_expired_holds", {}).execute()


def payment_info() -> PaymentInfo:
    return PaymentInfo(
        pay_to_number=settings.PAYMENT_NUMBER,
        methods=["bkash", "nagad"],
        deposit_percent=settings.DEPOSIT_PERCENT,
        patient_refund_percent=settings.PATIENT_REFUND_PERCENT,
        hold_minutes=settings.PAYMENT_HOLD_MINUTES,
        refund_hours=settings.REFUND_HOURS,
    )


def submit_deposit(
    patient_id: str, appointment_id: str, payment: PaymentSubmit
) -> AppointmentResponse:
    from app.services.appointment_service import get_appointment_by_id

    result = call(
        "submit_deposit_payment",
        {
            "p_appointment_id": appointment_id,
            "p_patient_id": patient_id,
            "p_method": payment.method,
            "p_sender_number": payment.sender_number,
            "p_transaction_id": payment.transaction_id,
        },
    )
    log_audit_event(
        actor_id=patient_id,
        action="PAYMENT_SUBMITTED",
        target_type="payments",
        target_id=str(result["payment_id"]),
        metadata={"purpose": "appointment_deposit", "method": payment.method},
    )
    return get_appointment_by_id(appointment_id)


def submit_dues(doctor_user_id: str, payment: PaymentSubmit) -> Payment:
    result = call(
        "submit_dues_payment",
        {
            "p_doctor_user_id": doctor_user_id,
            "p_method": payment.method,
            "p_sender_number": payment.sender_number,
            "p_transaction_id": payment.transaction_id,
        },
    )
    log_audit_event(
        actor_id=doctor_user_id,
        action="PAYMENT_SUBMITTED",
        target_type="payments",
        target_id=str(result["payment_id"]),
        metadata={"purpose": "doctor_dues", "method": payment.method},
    )
    row = _client().table("payments").select("*").eq("id", result["payment_id"]).execute()
    return Payment.model_validate(row.data[0])


def my_payments(user_id: str, db: SyncPostgrestClient) -> list[Payment]:
    """Read as the caller, so RLS also limits it to their own payments."""
    res = (
        db.table("payments")
        .select("*")
        .eq("payer_id", user_id)
        .order("created_at", desc=True)
        .limit(MY_PAYMENTS_SHOWN)
        .execute()
    )
    return [Payment.model_validate(row) for row in res.data or []]


def deposits_for(appointment_ids: list[str]) -> dict[str, Payment]:
    """The latest deposit for each appointment, to show its payment state."""
    if not appointment_ids:
        return {}
    res = (
        _client()
        .table("payments")
        .select("*")
        .in_("appointment_id", appointment_ids)
        .order("created_at")
        .execute()
    )
    return {str(row["appointment_id"]): Payment.model_validate(row) for row in res.data or []}


ADMIN_COLUMNS = (
    "*, payer:profiles!payments_payer_id_fkey(full_name, phone), "
    "doctor:doctor_profiles(listed_name, profiles(full_name)), "
    "appointment:appointments(scheduled_start, status)"
)


def _to_admin(row: dict[str, Any]) -> AdminPayment:
    payer = row.pop("payer", None) or {}
    doctor = row.pop("doctor", None) or {}
    appointment = row.pop("appointment", None) or {}
    return AdminPayment.model_validate(
        {
            **row,
            "payer_name": payer.get("full_name"),
            "payer_phone": payer.get("phone"),
            "doctor_name": (doctor.get("profiles") or {}).get("full_name")
            or doctor.get("listed_name"),
            "appointment_start": appointment.get("scheduled_start"),
            "appointment_status": appointment.get("status"),
        }
    )


def admin_list(view: AdminView, limit: int, offset: int) -> AdminPaymentPage:
    query = _client().table("payments").select(ADMIN_COLUMNS, count="exact")
    if view == "pending":
        query = query.eq("status", "pending").order("created_at")
    elif view == "refunds":
        query = (
            query.not_.is_("refund_bdt", "null").is_("refunded_at", "null").order("refund_due_by")
        )
    else:
        query = query.order("created_at", desc=True)
    res = query.range(offset, offset + limit - 1).execute()
    items = [_to_admin(row) for row in res.data or []]
    return AdminPaymentPage(items=items, total=res.count or 0, limit=limit, offset=offset)


def _admin_payment(payment_id: str) -> AdminPayment:
    res = _client().table("payments").select(ADMIN_COLUMNS).eq("id", payment_id).execute()
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Payment not found")
    return _to_admin(res.data[0])


def review(admin_id: str, payment_id: str, approve: bool, note: str | None) -> AdminPayment:
    result = call(
        "review_payment",
        {
            "p_payment_id": payment_id,
            "p_admin_id": admin_id,
            "p_approve": approve,
            "p_note": note,
        },
    )
    log_audit_event(
        actor_id=admin_id,
        action="PAYMENT_VERIFIED" if approve else "PAYMENT_REJECTED",
        target_type="payments",
        target_id=payment_id,
        metadata={"purpose": result.get("purpose"), "appointment_id": result.get("appointment_id")},
    )
    return _admin_payment(payment_id)


def refund_sent(admin_id: str, payment_id: str, transaction_id: str) -> AdminPayment:
    call(
        "mark_refund_sent",
        {"p_payment_id": payment_id, "p_admin_id": admin_id, "p_transaction_id": transaction_id},
    )
    log_audit_event(
        actor_id=admin_id,
        action="PAYMENT_REFUND_SENT",
        target_type="payments",
        target_id=payment_id,
    )
    return _admin_payment(payment_id)
