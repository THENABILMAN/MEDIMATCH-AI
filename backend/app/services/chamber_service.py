"""Running a chamber day: the doctor's status, the call order and moving patients.

The doctor or an active assistant may do all of this. Each change that moves a patient's visit
is posted to that patient's chat, so they always know what changed.
"""

import logging
from datetime import UTC, date, datetime
from typing import Any

from fastapi import HTTPException, status

from app.core.config import settings
from app.core.parallel import together
from app.core.supabase import get_supabase_admin_client
from app.models.enums import UserRole
from app.schemas.appointment import AppointmentResponse
from app.schemas.chamber import ChamberStatusUpdate, DayBoard, QueueEntry
from app.schemas.profile import UserMeResponse
from app.services.appointment_service import _call_atomic, get_appointment_by_id
from app.services.audit_service import log_audit_event
from app.services.chamber_day import DHAKA, WAITING, day_states, parse_time, weekday_of
from app.services.desk_service import post_notice

logger = logging.getLogger(__name__)


def _admin() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Database service unavailable"
        )
    return client


def clock(moment: datetime) -> str:
    """7:20 PM, in Dhaka time."""
    return moment.astimezone(DHAKA).strftime("%I:%M %p").lstrip("0")


def ensure_runs(user: UserMeResponse, doctor_id: str) -> None:
    """The doctor themselves, or one of their active assistants. Anyone else gets 403."""
    client = _admin()
    if user.role == UserRole.DOCTOR:
        own = (
            client.table("doctor_profiles")
            .select("id")
            .eq("id", doctor_id)
            .eq("user_id", user.id)
            .execute()
        )
        if own.data:
            return
    elif user.role == UserRole.ASSISTANT:
        active = (
            client.table("doctor_assistants")
            .select("id")
            .eq("doctor_id", doctor_id)
            .eq("assistant_id", user.id)
            .eq("status", "active")
            .execute()
        )
        if active.data:
            return
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="You do not run this chamber")


def _appointment(client: Any, appointment_id: str) -> dict[str, Any]:
    rows = client.table("appointments").select("*").eq("id", appointment_id).execute().data
    if not rows:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appointment not found")
    row: dict[str, Any] = rows[0]
    return row


def board(user: UserMeResponse, doctor_id: str, day: date) -> DayBoard:
    """Everything the desk needs for one day: status, order, names, phones and turns."""
    client = _admin()
    key = (doctor_id, day.isoformat())
    # Everything loads while the caller is checked; nothing is returned unless the check passes
    _, schedule, closures, rows, states = together(
        lambda: ensure_runs(user, doctor_id),
        lambda: (
            client.table("chamber_schedules")
            .select("start_time, max_serials, minutes_per_patient")
            .eq("doctor_id", doctor_id)
            .eq("weekday", weekday_of(day))
            .execute()
            .data
        ),
        lambda: (
            client.table("chamber_closures")
            .select("closed_on")
            .eq("doctor_id", doctor_id)
            .eq("closed_on", day.isoformat())
            .execute()
            .data
        ),
        lambda: (
            client.table("appointments")
            .select("id, patient_id, status, serial_no, queue_position, session_start")
            .eq("doctor_id", doctor_id)
            .eq("visit_date", day.isoformat())
            .neq("status", "cancelled")
            .execute()
            .data
            or []
        ),
        lambda: day_states(client, {key}),
    )
    closed = bool(closures)
    state = states.get(key)
    patient_rows, payment_rows = together(
        lambda: (
            client.table("profiles")
            .select("id, full_name, phone")
            .in_("id", list({str(r["patient_id"]) for r in rows}))
            .execute()
            .data
            if rows
            else []
        ),
        lambda: (
            client.table("payments")
            .select("appointment_id")
            .in_("appointment_id", [str(r["id"]) for r in rows])
            .eq("status", "verified")
            .execute()
            .data
            if rows
            else []
        ),
    )
    patients = {str(p["id"]): p for p in patient_rows or []}
    checked = {str(p["appointment_id"]) for p in payment_rows or []}

    # Waiting serials in call order first, then the ones already seen or marked
    def order(row: dict[str, Any]) -> tuple[int, int]:
        finished = 0 if row["status"] in WAITING else 1
        return (finished, row.get("queue_position") or row.get("serial_no") or 0)

    entries = [
        QueueEntry(
            appointment_id=str(r["id"]),
            serial_no=r.get("serial_no"),
            queue_position=r.get("queue_position"),
            status=r["status"],
            patient_id=str(r["patient_id"]),
            patient_name=(patients.get(str(r["patient_id"])) or {}).get("full_name") or "Patient",
            patient_phone=(patients.get(str(r["patient_id"])) or {}).get("phone"),
            turn=state.turns.get(str(r["id"])) if state else None,
            ahead=state.ahead.get(str(r["id"])) if state else None,
            deposit_checked=str(r["id"]) in checked,
        )
        for r in sorted(rows, key=order)
    ]
    opening = state.session_start if state else None
    if opening is None and schedule:
        opening = datetime.combine(day, parse_time(schedule[0]["start_time"]), tzinfo=DHAKA)
    return DayBoard(
        doctor_id=doctor_id,
        day=day,
        sits=bool(schedule),
        closed=closed,
        status=state.status if state else "not_started",
        back_at=state.back_at if state else None,
        delay_minutes=state.delay_minutes if state else 0,
        note=state.note if state else None,
        session_start=opening,
        minutes_per_patient=schedule[0]["minutes_per_patient"] if schedule else 10,
        max_serials=schedule[0]["max_serials"] if schedule else 0,
        now_serving=state.now_serving if state else None,
        entries=entries,
    )


def _waiting_patients(client: Any, doctor_id: str, day: date) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = (
        client.table("appointments")
        .select("id, patient_id")
        .eq("doctor_id", doctor_id)
        .eq("visit_date", day.isoformat())
        .in_("status", list(WAITING))
        .execute()
        .data
        or []
    )
    return rows


def set_status(
    user: UserMeResponse, doctor_id: str, day: date, update: ChamberStatusUpdate
) -> DayBoard:
    """Sets the doctor's status for a day, and tells waiting patients about breaks and delays."""
    ensure_runs(user, doctor_id)
    client = _admin()
    if update.status in ("on_break", "away") and update.back_at is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Say when the doctor is expected back",
        )
    before = (
        client.table("chamber_days")
        .select("status, delay_minutes, back_at")
        .eq("doctor_id", doctor_id)
        .eq("day", day.isoformat())
        .execute()
        .data
    )
    previous = (
        before[0] if before else {"status": "not_started", "delay_minutes": 0, "back_at": None}
    )

    client.table("chamber_days").upsert(
        {
            "doctor_id": doctor_id,
            "day": day.isoformat(),
            "status": update.status,
            "back_at": update.back_at.isoformat()
            if update.status in ("on_break", "away") and update.back_at
            else None,
            "delay_minutes": update.delay_minutes,
            "note": update.note or None,
            "updated_by": user.id,
        },
        on_conflict="doctor_id,day",
    ).execute()
    log_audit_event(
        actor_id=user.id,
        action="CHAMBER_STATUS_CHANGED",
        target_type="doctor_profiles",
        target_id=doctor_id,
        metadata={"day": day.isoformat(), "status": update.status, "delay": update.delay_minutes},
    )

    _tell_waiting(client, doctor_id, day, previous, update)
    return board(user, doctor_id, day)


def _tell_waiting(
    client: Any, doctor_id: str, day: date, previous: dict[str, Any], update: ChamberStatusUpdate
) -> None:
    """Posts what changed to each waiting patient, with their new turn."""
    went_off = update.status in ("on_break", "away") and (
        previous["status"] != update.status
        or str(previous.get("back_at") or "") != str(update.back_at or "")
    )
    came_back = update.status == "in_chamber" and previous["status"] in ("on_break", "away")
    delay_changed = update.delay_minutes != int(previous.get("delay_minutes") or 0)
    if not (went_off or came_back or delay_changed):
        return

    state = day_states(client, {(doctor_id, day.isoformat())}).get((doctor_id, day.isoformat()))
    note = f" ({update.note})" if update.note else ""
    for row in _waiting_patients(client, doctor_id, day):
        turn = state.turns.get(str(row["id"])) if state else None
        when = f" Your turn is now about {clock(turn)}." if turn else ""
        if went_off and update.back_at:
            what = "on a break" if update.status == "on_break" else "away from the chamber"
            text = f"The doctor is {what}{note} and should be back about {clock(update.back_at)}.{when}"
        elif came_back:
            text = f"The doctor is back in the chamber.{when}"
        elif update.delay_minutes:
            text = f"The doctor is running about {update.delay_minutes} minutes late today{note}.{when}"
        else:
            text = f"The doctor is on time again.{when}"
        post_notice(doctor_id, str(row["patient_id"]), text)


def move(user: UserMeResponse, appointment_id: str, direction: str) -> DayBoard:
    """Moves a waiting serial up or down the call order, or to the end for a late arrival."""
    client = _admin()
    row = _appointment(client, appointment_id)
    ensure_runs(user, str(row["doctor_id"]))
    _call_atomic("move_in_queue", {"p_appointment_id": appointment_id, "p_direction": direction})
    log_audit_event(
        actor_id=user.id,
        action="SERIAL_REORDERED",
        target_type="appointment",
        target_id=appointment_id,
        metadata={"direction": direction},
    )
    return board(user, str(row["doctor_id"]), date.fromisoformat(row["visit_date"]))


def reschedule(user: UserMeResponse, appointment_id: str, new_date: date) -> AppointmentResponse:
    """Moves a waiting serial to another day the doctor sits. Its deposit carries over."""
    client = _admin()
    row = _appointment(client, appointment_id)
    ensure_runs(user, str(row["doctor_id"]))
    result = _call_atomic(
        "move_to_day",
        {
            "p_appointment_id": appointment_id,
            "p_new_date": new_date.isoformat(),
            "p_max_days_ahead": settings.SERIAL_DAYS_AHEAD,
        },
    )
    moved = get_appointment_by_id(appointment_id)
    opens = clock(moved.session_start) if moved.session_start else "the usual time"
    post_notice(
        str(row["doctor_id"]),
        str(row["patient_id"]),
        f"Your visit was moved from {date.fromisoformat(row['visit_date']).strftime('%a %d %b')} "
        f"to {new_date.strftime('%a %d %b')}. Your new serial is {result.get('serial_no')}, "
        f"and the chamber opens at {opens}. Your deposit carries over.",
    )
    log_audit_event(
        actor_id=user.id,
        action="SERIAL_MOVED_DAY",
        target_type="appointment",
        target_id=appointment_id,
        metadata={
            "from": row["visit_date"],
            "to": new_date.isoformat(),
            "serial_no": result.get("serial_no"),
        },
    )
    return moved


def today() -> date:
    return datetime.now(UTC).astimezone(DHAKA).date()
