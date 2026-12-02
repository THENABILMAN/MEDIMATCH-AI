"""Medical records: what a doctor sends a patient, and the test reports sent back."""

from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from app.schemas.common import UuidStr

MAX_MEDICINES = 30
MAX_TESTS = 30

Line = Annotated[str, StringConstraints(strip_whitespace=True, max_length=200)]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Short = Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)]


class Medicine(BaseModel):
    name: Name = Field(description="For example, Napa 500 mg")
    dose: Short = Field(default="", description="For example, 1 tablet")
    frequency: Short = Field(default="", description="For example, 1+0+1")
    duration: Short = Field(default="", description="For example, 7 days")
    instructions: Line = Field(default="", description="For example, after meals")

    model_config = ConfigDict(extra="forbid")


class LabTest(BaseModel):
    name: Name = Field(description="For example, CBC")
    note: Line = ""

    model_config = ConfigDict(extra="forbid")


class RecordWrite(BaseModel):
    """A draft as the doctor writes it. Every field can be saved empty; sending needs content."""

    diagnosis: Annotated[str, StringConstraints(strip_whitespace=True, max_length=2000)] = ""
    medicines: list[Medicine] = Field(default_factory=list, max_length=MAX_MEDICINES)
    tests: list[LabTest] = Field(default_factory=list, max_length=MAX_TESTS)
    advice: Annotated[str, StringConstraints(strip_whitespace=True, max_length=4000)] = ""
    follow_up_date: date | None = None
    private_note: Annotated[str, StringConstraints(strip_whitespace=True, max_length=4000)] = ""

    model_config = ConfigDict(extra="forbid")


class RecordCreate(RecordWrite):
    patient_id: UuidStr
    appointment_id: UuidStr | None = None


class RecordDoctor(BaseModel):
    id: str
    full_name: str
    specialties: list[str] = Field(default_factory=list)
    qualifications: list[str] = Field(default_factory=list)
    clinic_name: str | None = None
    city: str | None = None
    bmdc_number: str | None = None


class RecordPatient(BaseModel):
    id: str
    full_name: str


class LabReport(BaseModel):
    id: str
    record_id: str
    file_name: str
    content_type: str
    note: str | None = None
    seen_at: datetime | None = None
    created_at: datetime


class MedicalRecord(BaseModel):
    """As the patient sees it. The doctor's private note is never in here."""

    id: str
    status: Literal["draft", "sent"]
    doctor: RecordDoctor
    patient: RecordPatient
    appointment_id: str | None = None
    visit_time: datetime | None = None
    diagnosis: str | None = None
    medicines: list[Medicine] = Field(default_factory=list)
    tests: list[LabTest] = Field(default_factory=list)
    advice: str | None = None
    follow_up_date: date | None = None
    sent_at: datetime | None = None
    read_at: datetime | None = None
    replaces_id: str | None = None
    replaced_by_id: str | None = None
    created_at: datetime
    updated_at: datetime | None = None
    reports: list[LabReport] = Field(default_factory=list)


class DoctorMedicalRecord(MedicalRecord):
    private_note: str | None = None


class UnreadCount(BaseModel):
    unread: int


class ReportLink(BaseModel):
    url: str


class PatientVisit(BaseModel):
    appointment_id: str
    status: str
    start_time: datetime | None = None


class PatientSummary(BaseModel):
    id: str
    full_name: str
    phone: str | None = None
    visits: int
    last_visit: datetime | None = None
    next_visit: datetime | None = None
    records: int
    new_reports: int


class PatientDetail(BaseModel):
    patient: PatientSummary
    visits: list[PatientVisit]
    records: list[DoctorMedicalRecord]
