from datetime import date, datetime, time

from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.models.enums import AppointmentStatus
from app.schemas.common import UuidStr
from app.schemas.payment import Payment


class ChamberDay(BaseModel):
    """One weekday the doctor sits. Weekday 0 is Sunday and 6 is Saturday; times are Dhaka time."""

    weekday: int = Field(ge=0, le=6)
    start_time: time = Field(description="When the chamber opens, Dhaka time")
    max_serials: int = Field(default=30, ge=1, le=200)
    minutes_per_patient: int = Field(default=10, ge=2, le=120)

    model_config = ConfigDict(extra="forbid")


class ChamberSchedule(BaseModel):
    days: list[ChamberDay] = Field(default_factory=list, max_length=7)

    model_config = ConfigDict(extra="forbid")

    @model_validator(mode="after")
    def one_sitting_a_day(self) -> "ChamberSchedule":
        weekdays = [day.weekday for day in self.days]
        if len(weekdays) != len(set(weekdays)):
            raise ValueError("Each weekday can appear once.")
        return self


class ClosureCreate(BaseModel):
    closed_on: date
    reason: str | None = Field(default=None, max_length=200)

    model_config = ConfigDict(extra="forbid")


class Closure(BaseModel):
    closed_on: date
    reason: str | None = None


class SerialDay(BaseModel):
    """A day patients can take a serial with this doctor."""

    visit_date: date
    session_start: datetime
    max_serials: int
    serials_left: int
    minutes_per_patient: int
    next_serial: int


class AppointmentCreate(BaseModel):
    doctor_id: UuidStr
    visit_date: date = Field(description="The day to take a serial for, Dhaka time")

    model_config = ConfigDict(extra="forbid")


class AppointmentCancelRequest(BaseModel):
    reason: str | None = Field(
        default=None, max_length=500, description="Optional cancellation reason"
    )

    model_config = ConfigDict(extra="forbid")


class AppointmentDoctorInfo(BaseModel):
    id: str
    full_name: str
    clinic_name: str | None = None
    city: str | None = None
    consultation_fee: float | None = None
    specialties: list[str] = Field(default_factory=list)
    has_desk: bool = False

    model_config = ConfigDict(from_attributes=True)


class AppointmentPatientInfo(BaseModel):
    id: str
    full_name: str
    phone: str | None = None
    email: str | None = None

    model_config = ConfigDict(from_attributes=True)


class AppointmentResponse(BaseModel):
    id: str
    patient_id: str
    doctor_id: str
    status: AppointmentStatus
    visit_date: date | None = None
    serial_no: int | None = None
    session_start: datetime | None = None
    # Where the serial is in the call order, which the chamber can change
    queue_position: int | None = None
    # The serial the doctor is seeing now, on the day of the visit
    now_serving: int | None = None
    # How many waiting patients are ahead in the call order
    patients_ahead: int | None = None
    # The doctor's day: not_started, in_chamber, on_break, away or done
    chamber_status: str | None = None
    back_at: datetime | None = None
    delay_minutes: int = 0
    chamber_note: str | None = None
    created_at: datetime
    updated_at: datetime | None = None
    start_time: datetime | None = None
    end_time: datetime | None = None
    doctor: AppointmentDoctorInfo | None = None
    patient: AppointmentPatientInfo | None = None
    deposit_bdt: int | None = None
    hold_expires_at: datetime | None = None
    cancelled_by: str | None = None
    payment: Payment | None = None

    model_config = ConfigDict(from_attributes=True)
