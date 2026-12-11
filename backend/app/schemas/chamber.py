"""Chamber assistants, the day board they run, and chat between patients and the chamber desk."""

from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, StringConstraints, field_validator

from app.schemas.common import UuidStr

ChamberStatus = Literal["not_started", "in_chamber", "on_break", "away", "done"]


class AssistantInvite(BaseModel):
    email: Annotated[str, StringConstraints(strip_whitespace=True, max_length=254)]

    model_config = ConfigDict(extra="forbid")

    @field_validator("email")
    @classmethod
    def plain_email(cls, value: str) -> str:
        value = value.lower()
        local, _, domain = value.partition("@")
        if not local or "." not in domain or " " in value:
            raise ValueError("Enter an email address, such as name@gmail.com")
        return value


class AssistantRow(BaseModel):
    id: str
    email: str
    status: Literal["invited", "active"]
    full_name: str | None = None
    invited_at: datetime
    joined_at: datetime | None = None


class ClaimResult(BaseModel):
    role: str
    linked: int


class AssistedDoctor(BaseModel):
    doctor_id: str
    full_name: str
    clinic_name: str | None = None
    city: str | None = None
    specialties: list[str] = Field(default_factory=list)


class ChamberStatusUpdate(BaseModel):
    status: ChamberStatus
    # When a doctor on a break or away is expected back
    back_at: AwareDatetime | None = None
    delay_minutes: int = Field(default=0, ge=0, le=600)
    note: Annotated[str, StringConstraints(strip_whitespace=True, max_length=200)] | None = None

    model_config = ConfigDict(extra="forbid")


class QueueEntry(BaseModel):
    appointment_id: str
    serial_no: int | None = None
    queue_position: int | None = None
    status: str
    patient_id: str
    patient_name: str
    patient_phone: str | None = None
    turn: datetime | None = None
    ahead: int | None = None
    deposit_checked: bool = False


class DayBoard(BaseModel):
    doctor_id: str
    day: date
    sits: bool
    closed: bool
    status: ChamberStatus
    back_at: datetime | None = None
    delay_minutes: int = 0
    note: str | None = None
    session_start: datetime | None = None
    minutes_per_patient: int = 10
    max_serials: int = 0
    now_serving: int | None = None
    entries: list[QueueEntry] = Field(default_factory=list)


class MoveRequest(BaseModel):
    direction: Literal["up", "down", "end"]

    model_config = ConfigDict(extra="forbid")


class RescheduleRequest(BaseModel):
    visit_date: date

    model_config = ConfigDict(extra="forbid")


class ThreadOpen(BaseModel):
    doctor_id: UuidStr

    model_config = ConfigDict(extra="forbid")


class DeskThread(BaseModel):
    id: str
    doctor_id: str
    doctor_name: str
    patient_id: str
    patient_name: str
    last_message_at: datetime
    last_message: str | None = None
    unread: bool = False


class DeskMessage(BaseModel):
    id: str
    thread_id: str
    sender_role: Literal["patient", "assistant", "doctor", "notice"]
    sender_name: str | None = None
    body: str
    created_at: datetime


class MessageCreate(BaseModel):
    body: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=2000)]

    model_config = ConfigDict(extra="forbid")
