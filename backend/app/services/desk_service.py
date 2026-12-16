"""Chat between a patient and a doctor's chamber desk.

The desk is the doctor's assistants, who answer, and the doctor, who can read. MediMatch also
posts notices here when the chamber changes a patient's visit, so the chat is the patient's
record of what changed. Reads go through the caller's token, so RLS applies; writes use the
service role behind these checks.
"""

import logging
from datetime import UTC, datetime
from typing import Any

from fastapi import HTTPException, status
from postgrest import SyncPostgrestClient

from app.core.parallel import together
from app.core.supabase import get_supabase_admin_client
from app.models.enums import UserRole
from app.schemas.chamber import DeskMessage, DeskThread
from app.schemas.profile import UserMeResponse

logger = logging.getLogger(__name__)

MESSAGE_PAGE = 200


def _admin() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Database service unavailable"
        )
    return client


def _not_found() -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Conversation not found")


def _thread_for(client: Any, doctor_id: str, patient_id: str) -> dict[str, Any]:
    """The pair's thread, made on first use."""
    rows = (
        client.table("desk_threads")
        .select("*")
        .eq("doctor_id", doctor_id)
        .eq("patient_id", patient_id)
        .execute()
        .data
    )
    if rows:
        thread: dict[str, Any] = rows[0]
        return thread
    created = (
        client.table("desk_threads")
        .upsert(
            {"doctor_id": doctor_id, "patient_id": patient_id}, on_conflict="doctor_id,patient_id"
        )
        .execute()
        .data
    )
    made: dict[str, Any] = created[0]
    return made


def post_notice(doctor_id: str, patient_id: str, body: str) -> None:
    """Tells a patient what the chamber changed. A failure is logged, never raised."""
    try:
        client = _admin()
        thread = _thread_for(client, doctor_id, patient_id)
        client.table("desk_messages").insert(
            {"thread_id": thread["id"], "sender_role": "notice", "body": body[:2000]}
        ).execute()
    except Exception as e:
        logger.error(f"Notice to {patient_id} failed: {type(e).__name__}")


def _has_visit(client: Any, doctor_id: str, patient_id: str) -> bool:
    rows = (
        client.table("appointments")
        .select("id")
        .eq("doctor_id", doctor_id)
        .eq("patient_id", patient_id)
        .limit(1)
        .execute()
        .data
    )
    return bool(rows)


def _runs(client: Any, user: UserMeResponse, doctor_id: str) -> str | None:
    """'doctor' or 'assistant' when the user may see this chamber's chats, else None."""
    if user.role == UserRole.DOCTOR:
        own = (
            client.table("doctor_profiles")
            .select("id")
            .eq("id", doctor_id)
            .eq("user_id", user.id)
            .execute()
            .data
        )
        return "doctor" if own else None
    if user.role == UserRole.ASSISTANT:
        active = (
            client.table("doctor_assistants")
            .select("id")
            .eq("doctor_id", doctor_id)
            .eq("assistant_id", user.id)
            .eq("status", "active")
            .execute()
            .data
        )
        return "assistant" if active else None
    return None


def _side(client: Any, user: UserMeResponse, thread: dict[str, Any]) -> str:
    """Which side of the thread the user is on, or 404 if they are not part of it."""
    if user.role == UserRole.PATIENT and str(thread["patient_id"]) == user.id:
        return "patient"
    side = _runs(client, user, str(thread["doctor_id"]))
    if side:
        return side
    raise _not_found()


def _names(client: Any, ids: set[str]) -> dict[str, str]:
    if not ids:
        return {}
    rows = (
        client.table("profiles").select("id, full_name").in_("id", list(ids)).execute().data or []
    )
    return {str(r["id"]): r.get("full_name") or "" for r in rows}


def _doctor_names(client: Any, ids: set[str]) -> dict[str, str]:
    if not ids:
        return {}
    rows = (
        client.table("doctor_profiles")
        .select("id, listed_name, profiles(full_name)")
        .in_("id", list(ids))
        .execute()
        .data
        or []
    )
    return {
        str(r["id"]): (r.get("profiles") or {}).get("full_name") or r.get("listed_name") or "Doctor"
        for r in rows
    }


def _to_threads(client: Any, rows: list[dict[str, Any]], side: str) -> list[DeskThread]:
    if not rows:
        return []
    ids = [str(r["id"]) for r in rows]
    recent, doctors, patients = together(
        lambda: (
            client.table("desk_messages")
            .select("thread_id, sender_role, body, created_at")
            .in_("thread_id", ids)
            .order("created_at", desc=True)
            .limit(len(ids) * 20)
            .execute()
            .data
            or []
        ),
        lambda: _doctor_names(client, {str(r["doctor_id"]) for r in rows}),
        lambda: _names(client, {str(r["patient_id"]) for r in rows}),
    )
    latest: dict[str, dict[str, Any]] = {}
    for message in recent:
        latest.setdefault(str(message["thread_id"]), message)

    threads = []
    for row in rows:
        last = latest.get(str(row["id"])) or {}
        read_at = row.get("patient_read_at") if side == "patient" else row.get("desk_read_at")
        sender = last.get("sender_role")
        from_other = bool(sender) and (
            sender != "patient" if side == "patient" else sender == "patient"
        )
        threads.append(
            DeskThread(
                id=str(row["id"]),
                doctor_id=str(row["doctor_id"]),
                doctor_name=doctors.get(str(row["doctor_id"]), "Doctor"),
                patient_id=str(row["patient_id"]),
                patient_name=patients.get(str(row["patient_id"]), "Patient"),
                last_message_at=row["last_message_at"],
                last_message=last.get("body"),
                unread=bool(from_other and (not read_at or read_at < last["created_at"])),
            )
        )
    return threads


def patient_threads(user: UserMeResponse, db: SyncPostgrestClient) -> list[DeskThread]:
    rows = (
        db.table("desk_threads")
        .select("*")
        .eq("patient_id", user.id)
        .order("last_message_at", desc=True)
        .execute()
        .data
        or []
    )
    return _to_threads(_admin(), rows, "patient")  # type: ignore[arg-type]


def desk_threads(user: UserMeResponse, doctor_id: str, db: SyncPostgrestClient) -> list[DeskThread]:
    client = _admin()
    side, rows = together(
        lambda: _runs(client, user, doctor_id),
        lambda: (
            db.table("desk_threads")
            .select("*")
            .eq("doctor_id", doctor_id)
            .order("last_message_at", desc=True)
            .limit(200)
            .execute()
            .data
            or []
        ),
    )
    if not side:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN, detail="You do not run this chamber"
        )
    return _to_threads(client, rows, "desk")


def open_thread(user: UserMeResponse, doctor_id: str) -> DeskThread:
    """A patient opens their chat with a doctor's chamber, once they have a serial with them."""
    client = _admin()
    if not _has_visit(client, doctor_id, user.id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You can message a chamber once you have a serial with the doctor",
        )
    listing = client.table("doctor_profiles").select("user_id").eq("id", doctor_id).execute().data
    if not listing or not listing[0].get("user_id"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This doctor's chamber does not take messages on Chikitsync. Call the chamber instead",
        )
    thread = _thread_for(client, doctor_id, user.id)
    return _to_threads(client, [thread], "patient")[0]


def _thread(client: Any, thread_id: str) -> dict[str, Any]:
    rows = client.table("desk_threads").select("*").eq("id", thread_id).execute().data
    if not rows:
        raise _not_found()
    thread: dict[str, Any] = rows[0]
    return thread


def messages(
    user: UserMeResponse, thread_id: str, after: datetime | None = None
) -> list[DeskMessage]:
    """The thread's messages, oldest first. Reading marks the other side's messages read."""
    client = _admin()
    query = client.table("desk_messages").select("*").eq("thread_id", thread_id)
    if after:
        query = query.gt("created_at", after.isoformat())
    # The messages load while the caller is checked; nothing is returned unless the check passes
    side, rows = together(
        lambda: _side(client, user, _thread(client, thread_id)),
        lambda: query.order("created_at", desc=True).limit(MESSAGE_PAGE).execute().data or [],
    )
    rows.reverse()

    # A doctor only reads, so it does not clear what the assistants still have to answer.
    # A poll that brings nothing new has nothing new to mark read.
    mark_read = side != "doctor" and (rows or after is None)
    column = "patient_read_at" if side == "patient" else "desk_read_at"
    _, names = together(
        lambda: (
            client.table("desk_threads")
            .update({column: datetime.now(UTC).isoformat()})
            .eq("id", thread_id)
            .execute()
            if mark_read
            else None
        ),
        lambda: _names(client, {str(r["sender_id"]) for r in rows if r.get("sender_id")}),
    )
    return [
        DeskMessage(
            id=str(r["id"]),
            thread_id=str(r["thread_id"]),
            sender_role=r["sender_role"],
            sender_name=names.get(str(r.get("sender_id"))) if r.get("sender_id") else None,
            body=r["body"],
            created_at=r["created_at"],
        )
        for r in rows
    ]


def send(user: UserMeResponse, thread_id: str, body: str) -> DeskMessage:
    client = _admin()
    thread = _thread(client, thread_id)
    side = _side(client, user, thread)
    if side == "doctor":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Doctors read the chamber chat. Your assistants answer patients.",
        )
    row = (
        client.table("desk_messages")
        .insert({"thread_id": thread_id, "sender_id": user.id, "sender_role": side, "body": body})
        .execute()
        .data[0]
    )
    column = "patient_read_at" if side == "patient" else "desk_read_at"
    client.table("desk_threads").update({column: row["created_at"]}).eq("id", thread_id).execute()
    return DeskMessage(
        id=str(row["id"]),
        thread_id=thread_id,
        sender_role=side,  # type: ignore[arg-type]
        sender_name=user.full_name,
        body=row["body"],
        created_at=row["created_at"],
    )


def unread_for_patient(user: UserMeResponse, db: SyncPostgrestClient) -> int:
    return sum(1 for t in patient_threads(user, db) if t.unread)
