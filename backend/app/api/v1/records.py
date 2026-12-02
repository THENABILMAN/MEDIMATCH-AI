"""Prescriptions, test orders and feedback a doctor sends a patient, and reports sent back."""

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from postgrest import SyncPostgrestClient

from app.api.deps import get_user_db, require_doctor, require_patient, require_role
from app.core.config import settings
from app.core.rate_limit import limit_by_user
from app.models.enums import UserRole
from app.schemas.common import UuidStr
from app.schemas.profile import UserMeResponse
from app.schemas.record import (
    DoctorMedicalRecord,
    LabReport,
    MedicalRecord,
    RecordCreate,
    RecordWrite,
    ReportLink,
    UnreadCount,
)
from app.services import record_service
from app.services.doctor_service import detect_document_type

router = APIRouter(prefix="/records", tags=["Medical records"])

require_party = require_role([UserRole.PATIENT, UserRole.DOCTOR])


@router.post(
    "",
    response_model=DoctorMedicalRecord,
    status_code=status.HTTP_201_CREATED,
    summary="Start a record for one of your patients, saved as a draft",
)
def create_record(
    payload: RecordCreate,
    current_user: UserMeResponse = Depends(require_doctor),
) -> DoctorMedicalRecord:
    return record_service.create_record(current_user.id, payload)


@router.get("/me", response_model=list[MedicalRecord], summary="Records your doctors sent you")
def my_records(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[MedicalRecord]:
    return record_service.list_patient_records(current_user.id, db)


@router.get(
    "/me/unread", response_model=UnreadCount, summary="How many records you have not opened"
)
def my_unread(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> UnreadCount:
    return UnreadCount(unread=record_service.unread_count(current_user.id, db))


@router.get(
    "/reports/{report_id}/url",
    response_model=ReportLink,
    summary="A short-lived link to a test report",
)
def report_url(
    report_id: UuidStr,
    current_user: UserMeResponse = Depends(require_party),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> ReportLink:
    return ReportLink(url=record_service.report_link(current_user, report_id, db))


@router.get(
    "/{record_id}",
    response_model=DoctorMedicalRecord | MedicalRecord,
    summary="Open a record. A patient opening it marks it read",
)
def get_record(
    record_id: UuidStr,
    current_user: UserMeResponse = Depends(require_party),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> MedicalRecord | DoctorMedicalRecord:
    return record_service.get_record(current_user, record_id, db)


@router.put("/{record_id}", response_model=DoctorMedicalRecord, summary="Edit a draft")
def update_record(
    record_id: UuidStr,
    payload: RecordWrite,
    current_user: UserMeResponse = Depends(require_doctor),
) -> DoctorMedicalRecord:
    return record_service.update_record(current_user.id, record_id, payload)


@router.delete("/{record_id}", status_code=status.HTTP_204_NO_CONTENT, summary="Delete a draft")
def delete_record(
    record_id: UuidStr,
    current_user: UserMeResponse = Depends(require_doctor),
) -> None:
    record_service.delete_draft(current_user.id, record_id)


@router.post(
    "/{record_id}/send",
    response_model=DoctorMedicalRecord,
    summary="Send a draft to the patient. It cannot be changed afterwards",
)
def send_record(
    record_id: UuidStr,
    current_user: UserMeResponse = Depends(require_doctor),
) -> DoctorMedicalRecord:
    return record_service.send_record(current_user.id, record_id)


@router.post(
    "/{record_id}/correct",
    response_model=DoctorMedicalRecord,
    summary="Start a correction of a sent record, as a draft copy of it",
)
def correct_record(
    record_id: UuidStr,
    current_user: UserMeResponse = Depends(require_doctor),
) -> DoctorMedicalRecord:
    return record_service.start_correction(current_user.id, record_id)


@router.post(
    "/{record_id}/reports",
    response_model=LabReport,
    status_code=status.HTTP_201_CREATED,
    summary="Upload a test report for your doctor",
    dependencies=[Depends(limit_by_user("upload", "RATE_LIMIT_UPLOAD"))],
)
def upload_report(
    record_id: UuidStr,
    file: UploadFile = File(...),
    note: str | None = Form(default=None, max_length=500),
    current_user: UserMeResponse = Depends(require_patient),
) -> LabReport:
    content = file.file.read(settings.MAX_UPLOAD_BYTES + 1)
    if len(content) > settings.MAX_UPLOAD_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail="This file is too large. The limit is 10 MB.",
        )
    detected = detect_document_type(content)
    if not detected:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail="Please upload a PDF, PNG, JPEG or WebP file.",
        )
    content_type, extension = detected
    return record_service.upload_report(
        current_user.id, record_id, content, content_type, extension, file.filename, note
    )
