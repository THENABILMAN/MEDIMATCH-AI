"""Patient privacy controls: erase chat history and anonymize accounts."""

import logging
import secrets
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import HTTPException, status

from app.core.cache import forgets_profiles
from app.core.config import settings
from app.core.supabase import get_supabase_admin_client
from app.models.enums import AppointmentStatus, UserRole
from app.services.audit_service import log_audit_event

logger = logging.getLogger(__name__)

DELETED_PATIENT_NAME = "Deleted Patient"


def _get_admin_client() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )
    return client


def _erase_chat_data(client: Any, user_id: str) -> int:
    """Removes conversations, their messages (by cascade) and symptom sessions."""
    conversations = client.table("conversations").select("id").eq("patient_id", user_id).execute()

    # Messages and saved assistant state go with their conversation
    client.table("conversations").delete().eq("patient_id", user_id).execute()
    client.table("patient_symptom_sessions").delete().eq("patient_id", user_id).execute()

    return len(conversations.data or [])


def purge_expired_chats() -> int:
    """Erases chats and symptom sessions past the retention period. Run on a schedule."""
    client = _get_admin_client()
    cutoff = (datetime.now(UTC) - timedelta(days=settings.CHAT_RETENTION_DAYS)).isoformat()

    expired = client.table("conversations").delete().lt("updated_at", cutoff).execute()
    client.table("patient_symptom_sessions").delete().lt("created_at", cutoff).execute()

    count = len(expired.data or [])
    log_audit_event(
        actor_id=None,
        action="PURGE_EXPIRED_CHATS",
        target_type="conversations",
        metadata={"conversations_deleted": count, "retention_days": settings.CHAT_RETENTION_DAYS},
    )
    return count


def delete_chat_history(user_id: str) -> dict[str, Any]:
    """Permanently erases the user's conversations and symptom sessions."""
    client = _get_admin_client()
    deleted = _erase_chat_data(client, user_id)

    log_audit_event(
        actor_id=user_id,
        action="DELETE_CHAT_HISTORY",
        target_type="profiles",
        target_id=user_id,
        metadata={"conversations_deleted": deleted},
    )
    return {"conversations_deleted": deleted}


def _has_upcoming_appointment(client: Any, user_id: str) -> bool:
    res = (
        client.table("appointments")
        .select("id")
        .eq("patient_id", user_id)
        .in_("status", [AppointmentStatus.BOOKED.value, AppointmentStatus.PENDING_PAYMENT.value])
        .gt("scheduled_start", datetime.now(UTC).isoformat())
        .limit(1)
        .execute()
    )
    return bool(res.data)


def _has_active_order(client: Any, user_id: str) -> bool:
    res = (
        client.table("medicine_orders")
        .select("id")
        .eq("patient_id", user_id)
        .or_("status.in.(placed,accepted,packed,on_the_way),payment_status.eq.refund_due")
        .limit(1)
        .execute()
    )
    return bool(res.data)


def _erase_medicine_data(client: Any, user_id: str) -> None:
    """Removes prescription photos and the cart, and the person's details from old orders.

    The orders stay, so the pharmacy's own sales record is kept.
    """
    photos = client.table("prescriptions").select("file_path").eq("patient_id", user_id).execute()
    paths = [p["file_path"] for p in photos.data or []]
    if paths:
        client.storage.from_("prescriptions").remove(paths)
    client.table("prescriptions").delete().eq("patient_id", user_id).execute()
    client.table("cart_items").delete().eq("patient_id", user_id).execute()
    client.table("medicine_orders").update(
        {
            "recipient_name": DELETED_PATIENT_NAME,
            "phone": "01300000000",
            "address": "Removed when the account was closed",
            "district": None,
            "area": None,
            "monthly": False,
            "note": None,
        }
    ).eq("patient_id", user_id).execute()


@forgets_profiles
def anonymize_patient_account(user_id: str, role: UserRole) -> dict[str, Any]:
    """Closes a patient account while keeping doctors' appointment records intact.

    The profile row must stay because appointments reference it, so identifying fields are
    cleared and the sign-in identity is replaced and banned.
    """
    if role != UserRole.PATIENT:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only patient accounts can be closed here. Please contact support.",
        )

    client = _get_admin_client()
    if _has_upcoming_appointment(client, user_id):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cancel your upcoming appointments before closing your account.",
        )

    if _has_active_order(client, user_id):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Wait for your medicine order to finish, or cancel it, before closing your account.",
        )

    # Identity first: if this fails, nothing has been erased and the patient can retry
    try:
        client.auth.admin.update_user_by_id(
            user_id,
            {
                "email": f"deleted-{user_id}@deleted.medimatch.invalid",
                "password": secrets.token_urlsafe(32),
                "user_metadata": {},
                "ban_duration": "876000h",
            },
        )
    except Exception as e:
        logger.error(f"Could not anonymize auth user {user_id}: {type(e).__name__}")
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Your account could not be closed. Please try again.",
        ) from e

    # A Google link would keep the Gmail and send its next sign in to this banned account
    try:
        client.rpc("forget_sign_in_links", {"p_user_id": user_id}).execute()
    except Exception as e:
        logger.error(f"Could not remove sign-in links for {user_id}: {type(e).__name__}")

    _erase_chat_data(client, user_id)
    _erase_medicine_data(client, user_id)
    client.table("profiles").update(
        {
            "full_name": DELETED_PATIENT_NAME,
            "phone": None,
            "ai_consent_at": None,
            "deleted_at": datetime.now(UTC).isoformat(),
        }
    ).eq("id", user_id).execute()

    log_audit_event(
        actor_id=user_id,
        action="ANONYMIZE_PATIENT_ACCOUNT",
        target_type="profiles",
        target_id=user_id,
    )
    return {"message": "Your account has been closed."}
