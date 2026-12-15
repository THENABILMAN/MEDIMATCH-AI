"""Running a chamber day, for the doctor and their assistants, and the assistant's own routes."""

from datetime import date

from fastapi import APIRouter, Depends

from app.api.deps import get_current_user, require_assistant, require_chamber
from app.models.enums import UserRole
from app.schemas.appointment import AppointmentResponse, Closure, ClosureCreate, SerialDay
from app.schemas.chamber import (
    AssistedDoctor,
    ChamberStatusUpdate,
    ClaimResult,
    DayBoard,
    MoveRequest,
    RescheduleRequest,
)
from app.schemas.common import UuidStr
from app.schemas.profile import UserMeResponse
from app.services import assistant_service, chamber_service, pharmacy_service
from app.services.appointment_service import (
    cancel_appointment,
    close_date,
    closures_for,
    complete_appointment,
    mark_no_show,
    reopen_date,
    serial_days,
)

router = APIRouter(prefix="/chamber", tags=["Chamber desk"])
assistant_router = APIRouter(prefix="/assistant", tags=["Chamber assistants"])


@assistant_router.post(
    "/claim",
    response_model=ClaimResult,
    summary="Link any assistant or pharmacy invites sent to this account's email",
)
def claim_invites(current_user: UserMeResponse = Depends(get_current_user)) -> ClaimResult:
    """Called after sign in. An invited Gmail becomes a doctor's assistant or a pharmacy account."""
    claimed = assistant_service.claim(current_user)
    return claimed if claimed.linked else pharmacy_service.claim(current_user)


@assistant_router.get(
    "/doctors", response_model=list[AssistedDoctor], summary="The doctors you assist"
)
def my_doctors(current_user: UserMeResponse = Depends(require_assistant)) -> list[AssistedDoctor]:
    return assistant_service.assisted_doctors(current_user.id)


@router.get(
    "/{doctor_id}/days/{day}",
    response_model=DayBoard,
    summary="One chamber day: status, call order, patients and turns",
)
def day_board(
    doctor_id: UuidStr,
    day: date,
    current_user: UserMeResponse = Depends(require_chamber),
) -> DayBoard:
    return chamber_service.board(current_user, doctor_id, day)


@router.put(
    "/{doctor_id}/days/{day}/status",
    response_model=DayBoard,
    summary="Set the doctor's status or delay. Waiting patients are told",
)
def set_day_status(
    doctor_id: UuidStr,
    day: date,
    payload: ChamberStatusUpdate,
    current_user: UserMeResponse = Depends(require_chamber),
) -> DayBoard:
    return chamber_service.set_status(current_user, doctor_id, day, payload)


@router.get(
    "/{doctor_id}/serial-days",
    response_model=list[SerialDay],
    summary="The coming days this chamber gives serials, with how many are left",
)
def coming_days(
    doctor_id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
) -> list[SerialDay]:
    chamber_service.ensure_runs(current_user, doctor_id)
    return serial_days([doctor_id]).get(doctor_id, [])


@router.get(
    "/{doctor_id}/closures", response_model=list[Closure], summary="Dates closed, from today"
)
def closed_dates(
    doctor_id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
) -> list[Closure]:
    chamber_service.ensure_runs(current_user, doctor_id)
    return closures_for(doctor_id)


@router.post(
    "/{doctor_id}/closures",
    response_model=list[Closure],
    summary="Close a date. Its serials are cancelled, refunded in full, and patients told",
)
def close_a_date(
    doctor_id: UuidStr,
    payload: ClosureCreate,
    current_user: UserMeResponse = Depends(require_chamber),
) -> list[Closure]:
    chamber_service.ensure_runs(current_user, doctor_id)
    return close_date(current_user.id, payload, doctor_id)


@router.delete(
    "/{doctor_id}/closures/{closed_on}", response_model=list[Closure], summary="Open a date again"
)
def reopen_a_date(
    doctor_id: UuidStr,
    closed_on: date,
    current_user: UserMeResponse = Depends(require_chamber),
) -> list[Closure]:
    chamber_service.ensure_runs(current_user, doctor_id)
    return reopen_date(current_user.id, closed_on, doctor_id)


@router.post(
    "/appointments/{id}/move",
    response_model=DayBoard,
    summary="Move a waiting serial up, down, or to the end of the call order",
)
def move_serial(
    id: UuidStr,
    payload: MoveRequest,
    current_user: UserMeResponse = Depends(require_chamber),
) -> DayBoard:
    return chamber_service.move(current_user, id, payload.direction)


@router.post(
    "/appointments/{id}/reschedule",
    response_model=AppointmentResponse,
    summary="Move a waiting serial to another day. The patient is told",
)
def reschedule_serial(
    id: UuidStr,
    payload: RescheduleRequest,
    current_user: UserMeResponse = Depends(require_chamber),
) -> AppointmentResponse:
    return chamber_service.reschedule(current_user, id, payload.visit_date)


@router.post("/appointments/{id}/complete", response_model=AppointmentResponse, summary="Mark seen")
def mark_seen(
    id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
) -> AppointmentResponse:
    return complete_appointment(current_user.id, id, current_user.role)


@router.post(
    "/appointments/{id}/no-show", response_model=AppointmentResponse, summary="Mark did not come"
)
def mark_not_coming(
    id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
) -> AppointmentResponse:
    return mark_no_show(current_user.id, id, current_user.role)


@router.post(
    "/appointments/{id}/cancel",
    response_model=AppointmentResponse,
    summary="Cancel for the doctor. The deposit is returned in full",
)
def cancel_for_doctor(
    id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
) -> AppointmentResponse:
    role = UserRole.ASSISTANT if current_user.role == UserRole.ASSISTANT else UserRole.DOCTOR
    return cancel_appointment(current_user.id, role, id, reason="Cancelled by the chamber")
