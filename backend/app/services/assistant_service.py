"""Doctors invite chamber assistants by email; the invite is claimed when that person signs in.

An invited Gmail that already belongs to an assistant links at once. A brand-new account that
signs in with an invited email becomes an assistant. An email already used by a patient with
history, or by a doctor or admin, cannot become an assistant: they use another address, so
nobody's patient history is mixed into a chamber account.
"""

import logging
from datetime import UTC, datetime
from typing import Any

from fastapi import HTTPException, status

from app.core.cache import forgets_profiles
from app.core.supabase import get_supabase_admin_client
from app.models.enums import UserRole
from app.schemas.chamber import AssistantRow, AssistedDoctor, ClaimResult
from app.schemas.profile import UserMeResponse
from app.services.audit_service import log_audit_event
from app.services.doctor_service import get_doctor_profile_by_user_id

logger = logging.getLogger(__name__)

# Anything a patient has done, and the column that names them in each table
PATIENT_HISTORY = {
    "appointments": "patient_id",
    "payments": "payer_id",
    "medical_records": "patient_id",
    "desk_threads": "patient_id",
    "conversations": "patient_id",
    "medicine_orders": "patient_id",
    "prescriptions": "patient_id",
}


def _admin() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Database service unavailable"
        )
    return client


def _rows_to_assistants(client: Any, rows: list[dict[str, Any]]) -> list[AssistantRow]:
    ids = [str(r["assistant_id"]) for r in rows if r.get("assistant_id")]
    names = {
        str(p["id"]): p.get("full_name")
        for p in (
            client.table("profiles").select("id, full_name").in_("id", ids).execute().data
            if ids
            else []
        )
        or []
    }
    return [
        AssistantRow(
            id=str(r["id"]),
            email=r["email"],
            status=r["status"],
            full_name=names.get(str(r.get("assistant_id"))),
            invited_at=r["invited_at"],
            joined_at=r.get("joined_at"),
        )
        for r in rows
    ]


def list_assistants(doctor_user_id: str) -> list[AssistantRow]:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    rows = (
        client.table("doctor_assistants")
        .select("*")
        .eq("doctor_id", doctor_id)
        .order("invited_at")
        .execute()
        .data
        or []
    )
    return _rows_to_assistants(client, rows)


def _role_of(client: Any, user_id: str) -> str | None:
    rows = client.table("profiles").select("role").eq("id", user_id).execute().data
    return rows[0]["role"] if rows else None


def invite(doctor_user: UserMeResponse, email: str) -> list[AssistantRow]:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user.id).id)
    client = _admin()
    if doctor_user.email and email == doctor_user.email.lower():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="That is your own email"
        )

    existing = client.rpc("user_id_by_email", {"p_email": email}).execute().data
    row: dict[str, Any] = {"doctor_id": doctor_id, "email": email, "status": "invited"}
    if existing:
        role = _role_of(client, str(existing))
        if role in (UserRole.DOCTOR.value, UserRole.ADMIN.value):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This email belongs to a doctor or admin account. Ask your assistant for another Gmail.",
            )
        if role == UserRole.ASSISTANT.value:
            # Already an assistant elsewhere: they start working for this doctor at once
            row.update(
                assistant_id=str(existing), status="active", joined_at=datetime.now(UTC).isoformat()
            )

    try:
        client.table("doctor_assistants").insert(row).execute()
    except Exception as e:
        if "one_invite_an_email" in str(e) or "23505" in str(e):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT, detail="This email is already invited"
            ) from e
        raise

    log_audit_event(
        actor_id=doctor_user.id,
        action="ASSISTANT_INVITED",
        target_type="doctor_profiles",
        target_id=doctor_id,
        metadata={"linked": row["status"] == "active"},
    )
    return list_assistants(doctor_user.id)


def remove(doctor_user_id: str, invite_id: str) -> list[AssistantRow]:
    """Ends the assistant's access to this doctor's chamber at once."""
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    removed = (
        client.table("doctor_assistants")
        .delete()
        .eq("id", invite_id)
        .eq("doctor_id", doctor_id)
        .execute()
        .data
    )
    if not removed:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Assistant not found")
    log_audit_event(
        actor_id=doctor_user_id,
        action="ASSISTANT_REMOVED",
        target_type="doctor_profiles",
        target_id=doctor_id,
    )
    return list_assistants(doctor_user_id)


def has_patient_history(client: Any, user_id: str) -> bool:
    return any(
        client.table(table).select("id").eq(column, user_id).limit(1).execute().data
        for table, column in PATIENT_HISTORY.items()
    )


@forgets_profiles
def claim(user: UserMeResponse) -> ClaimResult:
    """Links the invites for this account's email. Called after every sign in, so it is cheap."""
    if not user.email:
        return ClaimResult(role=user.role.value, linked=0)
    client = _admin()
    invites = (
        client.table("doctor_assistants")
        .select("id")
        .eq("email", user.email.lower())
        .eq("status", "invited")
        .execute()
        .data
        or []
    )
    if not invites:
        return ClaimResult(role=user.role.value, linked=0)

    if user.role == UserRole.PATIENT:
        if has_patient_history(client, user.id):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This Gmail already has a patient account, so it can't be an assistant. "
                "Ask the doctor to invite another Gmail.",
            )
        client.table("profiles").update({"role": UserRole.ASSISTANT.value}).eq("id", user.id).eq(
            "role", UserRole.PATIENT.value
        ).execute()
    elif user.role != UserRole.ASSISTANT:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A doctor or admin account can't be an assistant. Ask the doctor to invite another Gmail.",
        )

    client.table("doctor_assistants").update(
        {"assistant_id": user.id, "status": "active", "joined_at": datetime.now(UTC).isoformat()}
    ).in_("id", [i["id"] for i in invites]).execute()
    log_audit_event(
        actor_id=user.id,
        action="ASSISTANT_JOINED",
        target_type="profiles",
        target_id=user.id,
        metadata={"doctors": len(invites)},
    )
    return ClaimResult(role=UserRole.ASSISTANT.value, linked=len(invites))


def assisted_doctors(user_id: str) -> list[AssistedDoctor]:
    client = _admin()
    links = (
        client.table("doctor_assistants")
        .select("doctor_id")
        .eq("assistant_id", user_id)
        .eq("status", "active")
        .execute()
        .data
        or []
    )
    ids = [str(link["doctor_id"]) for link in links]
    if not ids:
        return []
    rows = (
        client.table("doctor_profiles")
        .select(
            "id, clinic_name, city, listed_name, profiles(full_name), doctor_specialties(specialties(name))"
        )
        .in_("id", ids)
        .execute()
        .data
        or []
    )
    return [
        AssistedDoctor(
            doctor_id=str(r["id"]),
            full_name=(r.get("profiles") or {}).get("full_name")
            or r.get("listed_name")
            or "Doctor",
            clinic_name=r.get("clinic_name"),
            city=r.get("city"),
            specialties=[
                s["specialties"]["name"]
                for s in r.get("doctor_specialties") or []
                if s.get("specialties")
            ],
        )
        for r in rows
    ]
