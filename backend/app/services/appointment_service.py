"""Chamber schedules, serial numbers and the appointments made with them.

Chambers in Bangladesh give serials, not times: a doctor sits on set weekdays from a set hour and
patients take the next number. Taking a serial, cancelling and marking a visit run in locked
database functions, so two patients can never get the same number.
"""

import logging
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from fastapi import HTTPException, status
from postgrest import APIError, SyncPostgrestClient

from app.core.config import settings
from app.core.parallel import together
from app.core.supabase import get_supabase_admin_client
from app.models.enums import AppointmentStatus, UserRole, VerificationStatus
from app.schemas.appointment import (
    AppointmentDoctorInfo,
    AppointmentPatientInfo,
    AppointmentResponse,
    ChamberDay,
    ChamberSchedule,
    Closure,
    ClosureCreate,
    SerialDay,
)
from app.services.audit_service import log_audit_event
from app.services.chamber_day import day_states
from app.services.doctor_service import get_doctor_profile_by_user_id
from app.services.payment_service import deposits_for, release_expired_holds

logger = logging.getLogger(__name__)

DHAKA = ZoneInfo("Asia/Dhaka")
# Statuses that hold a serial for an upcoming visit
ACTIVE = (AppointmentStatus.PENDING_PAYMENT.value, AppointmentStatus.BOOKED.value)


def _get_client() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )
    return client


def dhaka_today() -> date:
    return datetime.now(DHAKA).date()


def weekday_of(day: date) -> int:
    """0 is Sunday and 6 is Saturday, as Postgres and JavaScript count them."""
    return (day.weekday() + 1) % 7


def session_start(day: date, opens: time) -> datetime:
    return datetime.combine(day, opens, tzinfo=DHAKA)


def _time(value: Any) -> time:
    return value if isinstance(value, time) else time.fromisoformat(str(value))


# ------------------------------------------------------------------------------
# The weekly plan and closed dates (doctor)
# ------------------------------------------------------------------------------


def _schedule_rows(client: Any, doctor_id: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = (
        client.table("chamber_schedules")
        .select("weekday, start_time, max_serials, minutes_per_patient")
        .eq("doctor_id", doctor_id)
        .order("weekday")
        .execute()
        .data
        or []
    )
    return rows


def _to_schedule(rows: list[dict[str, Any]]) -> ChamberSchedule:
    return ChamberSchedule(
        days=[
            ChamberDay(
                weekday=row["weekday"],
                start_time=_time(row["start_time"]),
                max_serials=row["max_serials"],
                minutes_per_patient=row["minutes_per_patient"],
            )
            for row in rows
        ]
    )


def get_my_schedule(doctor_user_id: str) -> ChamberSchedule:
    doctor = get_doctor_profile_by_user_id(doctor_user_id)
    return _to_schedule(_schedule_rows(_get_client(), str(doctor.id)))


def _future_active_weekdays(client: Any, doctor_id: str) -> set[int]:
    rows = (
        client.table("appointments")
        .select("visit_date")
        .eq("doctor_id", doctor_id)
        .in_("status", list(ACTIVE))
        .gte("visit_date", dhaka_today().isoformat())
        .execute()
        .data
        or []
    )
    return {weekday_of(date.fromisoformat(r["visit_date"])) for r in rows if r.get("visit_date")}


def save_my_schedule(doctor_user_id: str, schedule: ChamberSchedule) -> ChamberSchedule:
    """Replaces the weekly plan. A weekday with serials still to come cannot be dropped."""
    doctor = get_doctor_profile_by_user_id(doctor_user_id)
    doctor_id = str(doctor.id)
    client = _get_client()

    kept = {day.weekday for day in schedule.days}
    dropped_with_patients = _future_active_weekdays(client, doctor_id) - kept
    if dropped_with_patients:
        names = ", ".join(WEEKDAY_NAMES[d] for d in sorted(dropped_with_patients))
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Patients already have serials on {names}. Close those dates instead.",
        )

    # Existing serials keep the time they were given; changes apply to serials taken afterwards
    client.table("chamber_schedules").delete().eq("doctor_id", doctor_id).not_.in_(
        "weekday", list(kept) or [-1]
    ).execute()
    if schedule.days:
        client.table("chamber_schedules").upsert(
            [
                {
                    "doctor_id": doctor_id,
                    "weekday": day.weekday,
                    "start_time": day.start_time.isoformat(timespec="minutes"),
                    "max_serials": day.max_serials,
                    "minutes_per_patient": day.minutes_per_patient,
                }
                for day in schedule.days
            ],
            on_conflict="doctor_id,weekday",
        ).execute()

    log_audit_event(
        actor_id=doctor_user_id,
        action="CHAMBER_SCHEDULE_UPDATED",
        target_type="doctor_profiles",
        target_id=doctor_id,
        metadata={"weekdays": sorted(kept)},
    )
    return _to_schedule(_schedule_rows(client, doctor_id))


WEEKDAY_NAMES = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]


def list_my_closures(doctor_user_id: str) -> list[Closure]:
    return closures_for(str(get_doctor_profile_by_user_id(doctor_user_id).id))


def closures_for(doctor_id: str) -> list[Closure]:
    rows = (
        _get_client()
        .table("chamber_closures")
        .select("closed_on, reason")
        .eq("doctor_id", doctor_id)
        .gte("closed_on", dhaka_today().isoformat())
        .order("closed_on")
        .execute()
        .data
        or []
    )
    return [Closure(closed_on=r["closed_on"], reason=r.get("reason")) for r in rows]


def close_date(
    doctor_user_id: str, closure: ClosureCreate, doctor_id: str | None = None
) -> list[Closure]:
    """Closes one date. Everyone with a serial that day is cancelled and refunded in full.

    An assistant passes the doctor's id, which the caller has already checked.
    """
    doctor_id = doctor_id or str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _get_client()
    if closure.closed_on < dhaka_today():
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="That date has passed")

    affected = (
        client.table("appointments")
        .select("id, patient_id")
        .eq("doctor_id", doctor_id)
        .eq("visit_date", closure.closed_on.isoformat())
        .in_("status", list(ACTIVE))
        .execute()
        .data
        or []
    )
    checking = (
        client.table("payments")
        .select("id")
        .in_(
            "appointment_id",
            [a["id"] for a in affected] or ["00000000-0000-0000-0000-000000000000"],
        )
        .eq("status", "pending")
        .execute()
        .data
    )
    if checking:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A deposit for that day is still being checked. Try again once it is confirmed.",
        )

    client.table("chamber_closures").upsert(
        {
            "doctor_id": doctor_id,
            "closed_on": closure.closed_on.isoformat(),
            "reason": closure.reason,
        }
    ).execute()
    for appointment in affected:
        _call_atomic(
            "cancel_appointment_atomic",
            {
                "p_appointment_id": appointment["id"],
                "p_cancelled_by": "doctor",
                "p_patient_refund_percent": settings.PATIENT_REFUND_PERCENT,
                "p_refund_hours": settings.REFUND_HOURS,
            },
        )

    log_audit_event(
        actor_id=doctor_user_id,
        action="CHAMBER_DATE_CLOSED",
        target_type="doctor_profiles",
        target_id=doctor_id,
        metadata={"closed_on": closure.closed_on.isoformat(), "cancelled": len(affected)},
    )
    if affected:
        from app.services.desk_service import post_notice

        reason = f" ({closure.reason})" if closure.reason else ""
        for patient_id in {str(a["patient_id"]) for a in affected}:
            post_notice(
                doctor_id,
                patient_id,
                f"The chamber is closed on {closure.closed_on.strftime('%a %d %b')}{reason}. "
                "Your serial was cancelled, and your deposit will be returned in full.",
            )
    return closures_for(doctor_id)


def reopen_date(
    doctor_user_id: str, closed_on: date, doctor_id: str | None = None
) -> list[Closure]:
    doctor_id = doctor_id or str(get_doctor_profile_by_user_id(doctor_user_id).id)
    _get_client().table("chamber_closures").delete().eq("doctor_id", doctor_id).eq(
        "closed_on", closed_on.isoformat()
    ).execute()
    return closures_for(doctor_id)


# ------------------------------------------------------------------------------
# Days a patient can take a serial (public)
# ------------------------------------------------------------------------------


def serial_days(doctor_ids: list[str], days_ahead: int | None = None) -> dict[str, list[SerialDay]]:
    """The coming days each doctor sits, with how many serials are left. Closed days are left out."""
    if not doctor_ids:
        return {}
    client = _get_client()
    release_expired_holds()
    days_ahead = settings.SERIAL_DAYS_AHEAD if days_ahead is None else days_ahead
    today = dhaka_today()
    last = today + timedelta(days=days_ahead)
    now = datetime.now(UTC)

    plans, closures, booked = together(
        lambda: (
            client.table("chamber_schedules")
            .select("doctor_id, weekday, start_time, max_serials, minutes_per_patient")
            .in_("doctor_id", doctor_ids)
            .execute()
            .data
            or []
        ),
        lambda: (
            client.table("chamber_closures")
            .select("doctor_id, closed_on")
            .in_("doctor_id", doctor_ids)
            .gte("closed_on", today.isoformat())
            .lte("closed_on", last.isoformat())
            .execute()
            .data
            or []
        ),
        lambda: (
            client.table("appointments")
            .select("doctor_id, visit_date, serial_no, status")
            .in_("doctor_id", doctor_ids)
            .gte("visit_date", today.isoformat())
            .lte("visit_date", last.isoformat())
            .execute()
            .data
            or []
        ),
    )
    schedules: dict[str, dict[int, dict[str, Any]]] = {}
    for row in plans:
        schedules.setdefault(str(row["doctor_id"]), {})[row["weekday"]] = row
    if not schedules:
        return {}

    closed = {(str(r["doctor_id"]), r["closed_on"]) for r in closures}
    taken: dict[tuple[str, str], int] = {}
    highest: dict[tuple[str, str], int] = {}
    for row in booked:
        key = (str(row["doctor_id"]), row["visit_date"])
        highest[key] = max(highest.get(key, 0), row.get("serial_no") or 0)
        if row["status"] != AppointmentStatus.CANCELLED.value:
            taken[key] = taken.get(key, 0) + 1

    found: dict[str, list[SerialDay]] = {}
    for doctor_id, weekdays in schedules.items():
        for offset in range(days_ahead + 1):
            day = today + timedelta(days=offset)
            row = weekdays.get(weekday_of(day))
            if not row or (doctor_id, day.isoformat()) in closed:
                continue
            opens = session_start(day, _time(row["start_time"]))
            if opens <= now:
                continue
            key = (doctor_id, day.isoformat())
            found.setdefault(doctor_id, []).append(
                SerialDay(
                    visit_date=day,
                    session_start=opens,
                    max_serials=row["max_serials"],
                    serials_left=max(0, row["max_serials"] - taken.get(key, 0)),
                    minutes_per_patient=row["minutes_per_patient"],
                    next_serial=highest.get(key, 0) + 1,
                )
            )
    return found


def public_serial_days(doctor_id: str) -> list[SerialDay]:
    """The days patients can take a serial with an approved, bookable doctor."""
    # The days load while the doctor is checked; nothing is returned unless the check passes
    rows, days = together(
        lambda: (
            _get_client()
            .table("doctor_profiles")
            .select("id, verification_status, listing_source")
            .eq("id", doctor_id)
            .execute()
            .data
        ),
        lambda: serial_days([doctor_id]),
    )
    if not rows or rows[0]["verification_status"] != VerificationStatus.APPROVED.value:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Doctor not found or not approved"
        )
    if rows[0].get("listing_source") == "directory":
        return []
    found: list[SerialDay] = days.get(doctor_id, [])
    return found


# ------------------------------------------------------------------------------
# Booking, cancelling and marking visits
# ------------------------------------------------------------------------------


def _call_atomic(function: str, params: dict[str, Any]) -> dict[str, Any]:
    """Runs a stored procedure and turns its outcome into an API response."""
    try:
        result = _get_client().rpc(function, params).execute().data
    except APIError as e:
        # The unique serial index is the second guard behind the sitting lock
        if e.code == "23505":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="That serial was just taken. Please try again.",
            ) from e
        raise

    if not result:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The appointment could not be updated. Please try again.",
        )
    if not result.get("success"):
        raise HTTPException(
            status_code=result.get("code", 400), detail=result.get("error", "Request failed")
        )
    return result


def book_serial(patient_user_id: str, doctor_id: str, visit_date: date) -> AppointmentResponse:
    """Takes the next serial on a doctor's day. It is held while the deposit is paid."""
    result = _call_atomic(
        "book_serial_atomic",
        {
            "p_doctor_id": str(doctor_id),
            "p_visit_date": visit_date.isoformat(),
            "p_patient_id": str(patient_user_id),
            "p_max_active": settings.MAX_ACTIVE_BOOKINGS,
            "p_deposit_percent": settings.DEPOSIT_PERCENT,
            "p_hold_minutes": settings.PAYMENT_HOLD_MINUTES,
            "p_max_days_ahead": settings.SERIAL_DAYS_AHEAD,
        },
    )
    appointment_id = result["appointment_id"]

    log_audit_event(
        actor_id=patient_user_id,
        action="APPOINTMENT_BOOKED",
        target_type="appointment",
        target_id=str(appointment_id),
        metadata={
            "doctor_id": str(doctor_id),
            "visit_date": visit_date.isoformat(),
            "serial_no": result.get("serial_no"),
        },
    )
    return get_appointment_by_id(appointment_id)


def _hydrate_appointments(raw_appointments: list[dict[str, Any]]) -> list[AppointmentResponse]:
    """Adds doctor and patient details, the deposit, and today's serial being seen."""
    if not raw_appointments:
        return []

    client = _get_client()

    doc_ids = list({str(a["doctor_id"]) for a in raw_appointments if a.get("doctor_id")})
    patient_ids = list({str(a["patient_id"]) for a in raw_appointments if a.get("patient_id")})

    doctor_rows, patient_rows, payments, days = together(
        lambda: (
            client.table("doctor_profiles")
            .select(
                "id, user_id, consultation_fee, clinic_name, city, listed_name, profiles(full_name), "
                "doctor_specialties(specialties(name))"
            )
            .in_("id", doc_ids)
            .execute()
            .data
            if doc_ids
            else []
        ),
        lambda: (
            client.table("profiles")
            .select("id, full_name, phone")
            .in_("id", patient_ids)
            .execute()
            .data
            if patient_ids
            else []
        ),
        lambda: deposits_for([str(a["id"]) for a in raw_appointments]),
        lambda: day_states(
            client,
            {
                (str(a["doctor_id"]), a["visit_date"])
                for a in raw_appointments
                if a.get("visit_date")
            },
        ),
    )

    doctors_map: dict[str, AppointmentDoctorInfo] = {}
    if doc_ids:
        for d in doctor_rows or []:
            d_id = str(d["id"])
            p_info = d.get("profiles") or {}
            specs = [
                ds["specialties"]["name"]
                for ds in d.get("doctor_specialties", [])
                if ds.get("specialties") and ds["specialties"].get("name")
            ]
            fee = d.get("consultation_fee")
            doctors_map[d_id] = AppointmentDoctorInfo(
                id=d_id,
                # A partner doctor has no account, so the name is on the listing
                full_name=p_info.get("full_name") or d.get("listed_name") or "Doctor",
                clinic_name=d.get("clinic_name"),
                city=d.get("city"),
                consultation_fee=float(fee) if fee is not None else None,
                specialties=specs,
                # Only a doctor with an account has a chamber desk patients can write to
                has_desk=bool(d.get("user_id")),
            )

    patients_map: dict[str, AppointmentPatientInfo] = {}
    if patient_ids:
        for p in patient_rows or []:
            p_id = str(p["id"])
            patients_map[p_id] = AppointmentPatientInfo(
                id=p_id,
                full_name=p.get("full_name", "Patient"),
                phone=p.get("phone"),
                email=None,
            )

    results: list[AppointmentResponse] = []
    for row in raw_appointments:
        a_id = str(row["id"])
        d_id = str(row["doctor_id"])
        p_id = str(row["patient_id"])
        day = days.get((d_id, row.get("visit_date") or ""))
        results.append(
            AppointmentResponse(
                id=a_id,
                patient_id=p_id,
                doctor_id=d_id,
                status=AppointmentStatus(row["status"]),
                visit_date=row.get("visit_date"),
                serial_no=row.get("serial_no"),
                queue_position=row.get("queue_position"),
                session_start=row.get("session_start"),
                now_serving=day.now_serving if day else None,
                chamber_status=day.status if day else None,
                back_at=day.back_at if day else None,
                delay_minutes=day.delay_minutes if day else 0,
                chamber_note=day.note if day else None,
                patients_ahead=day.ahead.get(a_id) if day else None,
                created_at=row["created_at"],
                updated_at=row.get("updated_at"),
                # A waiting serial's turn moves with the day; a finished one keeps its estimate
                start_time=(day.turns.get(a_id) if day else None) or row.get("scheduled_start"),
                end_time=row.get("scheduled_end"),
                doctor=doctors_map.get(d_id),
                patient=patients_map.get(p_id),
                deposit_bdt=row.get("deposit_bdt"),
                hold_expires_at=row.get("hold_expires_at"),
                cancelled_by=row.get("cancelled_by"),
                payment=payments.get(a_id),
            )
        )

    return results


def get_appointment_by_id(appointment_id: str) -> AppointmentResponse:
    """Fetch single appointment with doctor, patient and serial details."""
    client = _get_client()
    res = client.table("appointments").select("*").eq("id", appointment_id).execute()
    if not res.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Appointment not found",
        )
    return _hydrate_appointments(res.data)[0]


def get_user_appointments(
    user_id: str,
    role: UserRole,
    status_filter: AppointmentStatus | None,
    db: SyncPostgrestClient,
    limit: int = 100,
    offset: int = 0,
    visit_date: date | None = None,
) -> list[AppointmentResponse]:
    """Retrieves appointments as the caller. Names are added only to rows RLS let through."""
    release_expired_holds()
    query = db.table("appointments").select("*")

    if role == UserRole.PATIENT:
        query = query.eq("patient_id", user_id).order("created_at", desc=True)
    elif role == UserRole.DOCTOR:
        try:
            doctor = get_doctor_profile_by_user_id(user_id)
        except HTTPException as e:
            # A doctor who has not filled in a profile yet simply has no visits
            if e.status_code == status.HTTP_404_NOT_FOUND:
                return []
            raise
        # A doctor works through a day in serial order
        query = (
            query.eq("doctor_id", doctor.id)
            .order("visit_date", desc=False)
            .order("serial_no", desc=False)
        )
    else:
        # Admins see every appointment, and RLS lets only them do so
        query = query.order("created_at", desc=True)

    if status_filter:
        query = query.eq("status", status_filter.value)
    if visit_date:
        query = query.eq("visit_date", visit_date.isoformat())

    res = query.range(offset, offset + limit - 1).execute()
    rows: list[dict[str, Any]] = res.data or []  # type: ignore[assignment]
    return _hydrate_appointments(rows)


def _own_appointment(user_id: str, role: UserRole, appointment_id: str) -> dict[str, Any]:
    """The appointment, if the caller is its patient, its doctor or an admin."""
    res = _get_client().table("appointments").select("*").eq("id", appointment_id).execute()
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appointment not found")
    app: dict[str, Any] = res.data[0]
    if role == UserRole.PATIENT and str(app["patient_id"]) != str(user_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You do not have permission to change this appointment",
        )
    if role == UserRole.DOCTOR:
        doctor = get_doctor_profile_by_user_id(user_id)
        if str(app["doctor_id"]) != str(doctor.id):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not have permission to change this appointment",
            )
    if role == UserRole.ASSISTANT and not assists(user_id, str(app["doctor_id"])):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You do not have permission to change this appointment",
        )
    return app


def assists(user_id: str, doctor_id: str) -> bool:
    """True while this account is an active assistant of the doctor."""
    rows = (
        _get_client()
        .table("doctor_assistants")
        .select("id")
        .eq("doctor_id", doctor_id)
        .eq("assistant_id", user_id)
        .eq("status", "active")
        .limit(1)
        .execute()
        .data
    )
    return bool(rows)


def cancel_appointment(
    user_id: str,
    role: UserRole,
    appointment_id: str,
    reason: str | None = None,
) -> AppointmentResponse:
    """Cancels a serial before the chamber opens. A paid deposit is refunded by the rules."""
    app = _own_appointment(user_id, role, appointment_id)
    outcome = _call_atomic(
        "cancel_appointment_atomic",
        {
            "p_appointment_id": appointment_id,
            # An assistant cancels for the doctor, so the patient gets everything back
            "p_cancelled_by": "doctor" if role == UserRole.ASSISTANT else role.value,
            "p_patient_refund_percent": settings.PATIENT_REFUND_PERCENT,
            "p_refund_hours": settings.REFUND_HOURS,
        },
    )

    log_audit_event(
        actor_id=user_id,
        action="APPOINTMENT_CANCELLED",
        target_type="appointment",
        target_id=str(appointment_id),
        metadata={
            "reason": reason,
            "cancelled_by_role": role.value,
            "serial_no": app.get("serial_no"),
            "doctor_id": str(app.get("doctor_id")),
            "patient_id": str(app.get("patient_id")),
            "refund_bdt": outcome.get("refund_bdt", 0),
        },
    )
    return get_appointment_by_id(appointment_id)


def _mark(
    doctor_user_id: str,
    appointment_id: str,
    function: str,
    action: str,
    role: UserRole = UserRole.DOCTOR,
) -> AppointmentResponse:
    app = _own_appointment(doctor_user_id, role, appointment_id)
    _call_atomic(function, {"p_appointment_id": appointment_id})
    log_audit_event(
        actor_id=doctor_user_id,
        action=action,
        target_type="appointment",
        target_id=str(appointment_id),
        metadata={"doctor_id": str(app["doctor_id"]), "patient_id": str(app.get("patient_id"))},
    )
    return get_appointment_by_id(appointment_id)


def complete_appointment(
    doctor_user_id: str, appointment_id: str, role: UserRole = UserRole.DOCTOR
) -> AppointmentResponse:
    """The doctor saw this serial. Allowed once the chamber has opened that day."""
    return _mark(
        doctor_user_id, appointment_id, "complete_appointment_atomic", "APPOINTMENT_COMPLETED", role
    )


def mark_no_show(
    doctor_user_id: str, appointment_id: str, role: UserRole = UserRole.DOCTOR
) -> AppointmentResponse:
    """The patient did not come. The deposit is kept, because it held the serial."""
    return _mark(doctor_user_id, appointment_id, "mark_no_show_atomic", "APPOINTMENT_NO_SHOW", role)
