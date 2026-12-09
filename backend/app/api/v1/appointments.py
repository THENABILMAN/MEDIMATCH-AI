from datetime import date

from fastapi import APIRouter, Depends, Query, status
from postgrest import SyncPostgrestClient

from app.api.deps import get_current_user, get_user_db, require_doctor, require_patient
from app.models.enums import AppointmentStatus
from app.schemas.appointment import (
    AppointmentCancelRequest,
    AppointmentCreate,
    AppointmentResponse,
)
from app.schemas.common import UuidStr
from app.schemas.payment import PaymentSubmit
from app.schemas.profile import UserMeResponse
from app.services.appointment_service import (
    book_serial,
    cancel_appointment,
    complete_appointment,
    get_user_appointments,
    mark_no_show,
)
from app.services.payment_service import submit_deposit

router = APIRouter(prefix="/appointments", tags=["Appointments"])


@router.post(
    "",
    response_model=AppointmentResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Take the next serial on a doctor's chamber day",
)
def book_appointment(
    payload: AppointmentCreate,
    current_user: UserMeResponse = Depends(require_patient),
) -> AppointmentResponse:
    """Gives the next serial for that day. It is held while the deposit is paid.

    Serials come out of a locked database function and a unique index, so two patients booking
    at the same moment never get the same number.
    """
    return book_serial(current_user.id, payload.doctor_id, payload.visit_date)


@router.get(
    "/me",
    response_model=list[AppointmentResponse],
    summary="List current user's appointments",
)
def get_my_appointments(
    status: AppointmentStatus | None = Query(
        default=None, description="Optional appointment status filter"
    ),
    visit_date: date | None = Query(default=None, description="Only this chamber day"),
    limit: int = Query(default=100, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    current_user: UserMeResponse = Depends(get_current_user),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[AppointmentResponse]:
    """A patient's appointments, or a doctor's in day and serial order."""
    return get_user_appointments(
        user_id=current_user.id,
        role=current_user.role,
        status_filter=status,
        db=db,
        limit=limit,
        offset=offset,
        visit_date=visit_date,
    )


@router.post(
    "/{id}/cancel",
    response_model=AppointmentResponse,
    summary="Cancel an appointment",
)
def cancel_my_appointment(
    id: UuidStr,
    payload: AppointmentCancelRequest | None = None,
    current_user: UserMeResponse = Depends(get_current_user),
) -> AppointmentResponse:
    """Cancels an appointment, frees the associated slot, and logs an audit log entry.

    Allowed only for the involved patient or doctor (or system admin).
    """
    reason = payload.reason if payload else None
    return cancel_appointment(
        user_id=current_user.id,
        role=current_user.role,
        appointment_id=id,
        reason=reason,
    )


@router.post(
    "/{id}/complete",
    response_model=AppointmentResponse,
    summary="Mark an appointment as completed",
)
def complete_my_appointment(
    id: UuidStr,
    current_user: UserMeResponse = Depends(require_doctor),
) -> AppointmentResponse:
    """Marks an appointment as completed. Allowed only for the assigned doctor."""
    return complete_appointment(
        doctor_user_id=current_user.id,
        appointment_id=id,
    )


@router.post(
    "/{id}/no-show",
    response_model=AppointmentResponse,
    summary="Mark that the patient did not come",
)
def mark_my_no_show(
    id: UuidStr,
    current_user: UserMeResponse = Depends(require_doctor),
) -> AppointmentResponse:
    """Allowed once the chamber has opened. The deposit is kept, because it held the serial."""
    return mark_no_show(doctor_user_id=current_user.id, appointment_id=id)


@router.post(
    "/{id}/payment",
    response_model=AppointmentResponse,
    summary="Send the bKash or Nagad transaction ID for an appointment's deposit",
)
def pay_deposit(
    id: UuidStr,
    payment: PaymentSubmit,
    current_user: UserMeResponse = Depends(require_patient),
) -> AppointmentResponse:
    """The appointment is confirmed once an admin has checked the payment."""
    return submit_deposit(current_user.id, id, payment)
