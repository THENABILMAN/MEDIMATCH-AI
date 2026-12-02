"""Medical records between a doctor and the patients who booked with them.

Reads for a signed-in user go through their own token, so RLS decides what they can see; names
and times are then added with the service role, only to rows RLS let through. Writes use the
service role behind the route's role check, and database triggers repeat the important rules.
"""

import logging
import uuid
from datetime import UTC, datetime
from pathlib import PurePath
from typing import Any

from fastapi import HTTPException, status
from postgrest import APIError, SyncPostgrestClient
from postgrest.types import CountMethod

from app.core.supabase import get_supabase_admin_client
from app.models.enums import UserRole
from app.schemas.profile import UserMeResponse
from app.schemas.record import (
    DoctorMedicalRecord,
    LabReport,
    MedicalRecord,
    PatientDetail,
    PatientSummary,
    PatientVisit,
    RecordCreate,
    RecordDoctor,
    RecordPatient,
    RecordWrite,
)
from app.services.audit_service import log_audit_event
from app.services.doctor_service import get_doctor_profile_by_user_id

logger = logging.getLogger(__name__)

REPORT_BUCKET = "test-reports"
REPORT_URL_SECONDS = 300
MAX_REPORTS_PER_RECORD = 10
# A visit gives the doctor this patient. A hold that was never paid for does not
VISIT_STATUSES = ("booked", "completed")


def _admin() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )
    return client


def _run(query: Any) -> Any:
    """Runs a write. A refusal from a database guard becomes a 400 with its own words."""
    try:
        return query.execute()
    except APIError as e:
        if e.code == "P0001":
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=e.message) from e
        if e.code == "23505":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This record already has a correction",
            ) from e
        raise


def _not_found() -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Record not found")


# ------------------------------------------------------------------------------
# Turning rows into responses
# ------------------------------------------------------------------------------


def _doctors(client: Any, ids: set[str]) -> dict[str, RecordDoctor]:
    if not ids:
        return {}
    rows = (
        client.table("doctor_profiles")
        .select(
            "id, listed_name, qualifications, clinic_name, city, bmdc_number, "
            "profiles(full_name), doctor_specialties(specialties(name))"
        )
        .in_("id", list(ids))
        .execute()
        .data
        or []
    )
    found: dict[str, RecordDoctor] = {}
    for row in rows:
        found[str(row["id"])] = RecordDoctor(
            id=str(row["id"]),
            full_name=(row.get("profiles") or {}).get("full_name")
            or row.get("listed_name")
            or "Doctor",
            specialties=[
                s["specialties"]["name"]
                for s in row.get("doctor_specialties") or []
                if s.get("specialties")
            ],
            qualifications=row.get("qualifications") or [],
            clinic_name=row.get("clinic_name"),
            city=row.get("city"),
            bmdc_number=row.get("bmdc_number"),
        )
    return found


def _names(client: Any, ids: set[str]) -> dict[str, dict[str, Any]]:
    if not ids:
        return {}
    rows = client.table("profiles").select("id, full_name, phone").in_("id", list(ids)).execute()
    return {str(r["id"]): r for r in rows.data or []}


def _visit_times(client: Any, ids: set[str]) -> dict[str, str]:
    if not ids:
        return {}
    rows = (
        client.table("appointments")
        .select("id, scheduled_start")
        .in_("id", list(ids))
        .execute()
        .data
        or []
    )
    return {str(r["id"]): r["scheduled_start"] for r in rows if r.get("scheduled_start")}


def _report(row: dict[str, Any]) -> LabReport:
    return LabReport(
        id=str(row["id"]),
        record_id=str(row["record_id"]),
        file_name=row["file_name"],
        content_type=row["content_type"],
        note=row.get("note"),
        seen_at=row.get("seen_at"),
        created_at=row["created_at"],
    )


def _hydrate(rows: list[dict[str, Any]], for_doctor: bool) -> list[Any]:
    if not rows:
        return []
    client = _admin()
    ids = [str(r["id"]) for r in rows]
    doctors = _doctors(client, {str(r["doctor_id"]) for r in rows})
    patients = _names(client, {str(r["patient_id"]) for r in rows})
    visits = _visit_times(
        client, {str(r["appointment_id"]) for r in rows if r.get("appointment_id")}
    )

    reports: dict[str, list[LabReport]] = {}
    for row in (
        client.table("test_reports").select("*").in_("record_id", ids).order("created_at").execute()
    ).data or []:
        reports.setdefault(str(row["record_id"]), []).append(_report(row))

    # A correction the patient has been sent replaces the record it corrects
    replaced_by = {
        str(r["replaces_id"]): str(r["id"])
        for r in (
            client.table("medical_records")
            .select("id, replaces_id")
            .in_("replaces_id", ids)
            .eq("status", "sent")
            .execute()
        ).data
        or []
    }

    notes: dict[str, str] = {}
    if for_doctor:
        notes = {
            str(n["record_id"]): n["note"]
            for n in (
                client.table("medical_record_notes").select("*").in_("record_id", ids).execute()
            ).data
            or []
        }

    results: list[Any] = []
    for row in rows:
        record_id = str(row["id"])
        patient = patients.get(str(row["patient_id"])) or {}
        fields: dict[str, Any] = {
            "id": record_id,
            "status": row["status"],
            "doctor": doctors.get(str(row["doctor_id"]))
            or RecordDoctor(id=str(row["doctor_id"]), full_name="Doctor"),
            "patient": RecordPatient(
                id=str(row["patient_id"]), full_name=patient.get("full_name") or "Patient"
            ),
            "appointment_id": str(row["appointment_id"]) if row.get("appointment_id") else None,
            "visit_time": visits.get(str(row.get("appointment_id"))),
            "diagnosis": row.get("diagnosis"),
            "medicines": row.get("medicines") or [],
            "tests": row.get("tests") or [],
            "advice": row.get("advice"),
            "follow_up_date": row.get("follow_up_date"),
            "sent_at": row.get("sent_at"),
            "read_at": row.get("read_at"),
            "replaces_id": str(row["replaces_id"]) if row.get("replaces_id") else None,
            "replaced_by_id": replaced_by.get(record_id),
            "created_at": row["created_at"],
            "updated_at": row.get("updated_at"),
            "reports": reports.get(record_id, []),
        }
        if for_doctor:
            results.append(DoctorMedicalRecord(**fields, private_note=notes.get(record_id)))
        else:
            results.append(MedicalRecord(**fields))
    return results


# ------------------------------------------------------------------------------
# Doctors writing and sending
# ------------------------------------------------------------------------------


def _content(payload: RecordWrite) -> dict[str, Any]:
    return {
        "diagnosis": payload.diagnosis or None,
        "medicines": [m.model_dump() for m in payload.medicines],
        "tests": [t.model_dump() for t in payload.tests],
        "advice": payload.advice or None,
        "follow_up_date": payload.follow_up_date.isoformat() if payload.follow_up_date else None,
    }


def _save_note(client: Any, record_id: str, note: str) -> None:
    if note:
        client.table("medical_record_notes").upsert(
            {"record_id": record_id, "note": note}
        ).execute()
    else:
        client.table("medical_record_notes").delete().eq("record_id", record_id).execute()


def _own_record(client: Any, doctor_id: str, record_id: str) -> dict[str, Any]:
    rows = client.table("medical_records").select("*").eq("id", record_id).execute().data
    if not rows or str(rows[0]["doctor_id"]) != doctor_id:
        raise _not_found()
    record: dict[str, Any] = rows[0]
    return record


def _doctor_record(record_id: str) -> DoctorMedicalRecord:
    rows = _admin().table("medical_records").select("*").eq("id", record_id).execute().data
    if not rows:
        raise _not_found()
    record: DoctorMedicalRecord = _hydrate(rows, for_doctor=True)[0]
    return record


def has_visit(doctor_id: str, patient_id: str) -> bool:
    rows = (
        _admin()
        .table("appointments")
        .select("id")
        .eq("doctor_id", doctor_id)
        .eq("patient_id", patient_id)
        .in_("status", list(VISIT_STATUSES))
        .limit(1)
        .execute()
        .data
    )
    return bool(rows)


def create_record(doctor_user_id: str, payload: RecordCreate) -> DoctorMedicalRecord:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    if not has_visit(doctor_id, payload.patient_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You can only write for patients who booked a visit with you",
        )
    client = _admin()
    row = _run(
        client.table("medical_records").insert(
            {
                "doctor_id": doctor_id,
                "patient_id": payload.patient_id,
                "appointment_id": payload.appointment_id,
                **_content(payload),
            }
        )
    ).data[0]
    _save_note(client, str(row["id"]), payload.private_note)
    return _doctor_record(str(row["id"]))


def update_record(doctor_user_id: str, record_id: str, payload: RecordWrite) -> DoctorMedicalRecord:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    record = _own_record(client, doctor_id, record_id)
    if record["status"] == "sent":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This record was sent and cannot be changed. Send a correction instead.",
        )
    _run(client.table("medical_records").update(_content(payload)).eq("id", record_id))
    _save_note(client, record_id, payload.private_note)
    return _doctor_record(record_id)


def delete_draft(doctor_user_id: str, record_id: str) -> None:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    record = _own_record(client, doctor_id, record_id)
    if record["status"] == "sent":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail="A sent record cannot be deleted"
        )
    _run(client.table("medical_records").delete().eq("id", record_id))


def send_record(doctor_user_id: str, record_id: str) -> DoctorMedicalRecord:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    record = _own_record(client, doctor_id, record_id)
    if record["status"] == "sent":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="This record was sent")
    if not any(record.get(key) for key in ("diagnosis", "medicines", "tests", "advice")):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Add a prescription, a test or feedback before sending",
        )

    # Only a draft turns into a sent record, so two sends at once cannot both go through
    sent = _run(
        client.table("medical_records")
        .update({"status": "sent", "sent_at": datetime.now(UTC).isoformat()})
        .eq("id", record_id)
        .eq("status", "draft")
    ).data
    if not sent:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="This record was sent")

    log_audit_event(
        actor_id=doctor_user_id,
        action="MEDICAL_RECORD_SENT",
        target_type="medical_record",
        target_id=record_id,
        metadata={
            "doctor_id": doctor_id,
            "patient_id": str(record["patient_id"]),
            "corrects": str(record["replaces_id"]) if record.get("replaces_id") else None,
        },
    )
    return _doctor_record(record_id)


def start_correction(doctor_user_id: str, record_id: str) -> DoctorMedicalRecord:
    """A draft copy of a sent record. Sending it marks the original as replaced."""
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    client = _admin()
    record = _own_record(client, doctor_id, record_id)
    if record["status"] != "sent":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="A draft can be edited directly",
        )

    existing = (
        client.table("medical_records").select("id").eq("replaces_id", record_id).execute().data
    )
    if existing:
        return _doctor_record(str(existing[0]["id"]))

    copy = {
        key: record.get(key)
        for key in ("diagnosis", "medicines", "tests", "advice", "follow_up_date")
    }
    row = _run(
        client.table("medical_records").insert(
            {
                "doctor_id": doctor_id,
                "patient_id": record["patient_id"],
                "appointment_id": record.get("appointment_id"),
                "replaces_id": record_id,
                **copy,
            }
        )
    ).data[0]
    note = client.table("medical_record_notes").select("note").eq("record_id", record_id).execute()
    if note.data:
        _save_note(client, str(row["id"]), note.data[0]["note"])
    return _doctor_record(str(row["id"]))


# ------------------------------------------------------------------------------
# Reading
# ------------------------------------------------------------------------------


def list_patient_records(patient_id: str, db: SyncPostgrestClient) -> list[MedicalRecord]:
    rows = (
        db.table("medical_records")
        .select("*")
        .eq("patient_id", patient_id)
        .eq("status", "sent")
        .order("sent_at", desc=True)
        .limit(500)
        .execute()
        .data
        or []
    )
    return _hydrate(rows, for_doctor=False)  # type: ignore[arg-type]


def unread_count(patient_id: str, db: SyncPostgrestClient) -> int:
    res = (
        db.table("medical_records")
        .select("id", count=CountMethod.exact)
        .eq("patient_id", patient_id)
        .eq("status", "sent")
        .is_("read_at", "null")
        .limit(1)
        .execute()
    )
    return res.count or 0


def get_record(
    user: UserMeResponse, record_id: str, db: SyncPostgrestClient
) -> MedicalRecord | DoctorMedicalRecord:
    """A patient opening a record marks it read. RLS hides drafts and other people's records."""
    rows = db.table("medical_records").select("*").eq("id", record_id).execute().data or []
    if not rows:
        raise _not_found()
    row: dict[str, Any] = rows[0]  # type: ignore[assignment]

    if user.role == UserRole.DOCTOR:
        doctor_id = str(get_doctor_profile_by_user_id(user.id).id)
        if str(row["doctor_id"]) != doctor_id:
            raise _not_found()
        return _doctor_record(record_id)

    if str(row["patient_id"]) != user.id or row["status"] != "sent":
        raise _not_found()
    if not row.get("read_at"):
        now = datetime.now(UTC).isoformat()
        _admin().table("medical_records").update({"read_at": now}).eq("id", record_id).is_(
            "read_at", "null"
        ).execute()
        row = {**row, "read_at": now}
    record: MedicalRecord = _hydrate([row], for_doctor=False)[0]
    return record


def _visits_by_patient(
    db: SyncPostgrestClient, doctor_id: str, patient_id: str | None = None
) -> dict[str, list[dict[str, Any]]]:
    query = (
        db.table("appointments")
        .select("id, patient_id, status, scheduled_start")
        .eq("doctor_id", doctor_id)
        .in_("status", list(VISIT_STATUSES))
    )
    if patient_id:
        query = query.eq("patient_id", patient_id)
    rows: list[dict[str, Any]] = (
        query.order("scheduled_start", desc=True).limit(5000).execute().data or []  # type: ignore[assignment]
    )
    found: dict[str, list[dict[str, Any]]] = {}
    for row in rows:
        found.setdefault(str(row["patient_id"]), []).append(row)
    return found


def _summaries(doctor_id: str, visits: dict[str, list[dict[str, Any]]]) -> list[PatientSummary]:
    if not visits:
        return []
    client = _admin()
    names = _names(client, set(visits))
    records = (
        client.table("medical_records")
        .select("id, patient_id")
        .eq("doctor_id", doctor_id)
        .in_("patient_id", list(visits))
        .execute()
        .data
        or []
    )
    record_counts: dict[str, int] = {}
    for r in records:
        record_counts[str(r["patient_id"])] = record_counts.get(str(r["patient_id"]), 0) + 1
    unseen: dict[str, int] = {}
    if records:
        for r in (
            client.table("test_reports")
            .select("patient_id")
            .in_("record_id", [str(r["id"]) for r in records])
            .is_("seen_at", "null")
            .execute()
            .data
            or []
        ):
            unseen[str(r["patient_id"])] = unseen.get(str(r["patient_id"]), 0) + 1

    now = datetime.now(UTC).isoformat()
    summaries = []
    for patient_id, rows in visits.items():
        times = [r["scheduled_start"] for r in rows if r.get("scheduled_start")]
        past = [t for t in times if t <= now]
        future = [t for t in times if t > now]
        person = names.get(patient_id) or {}
        summaries.append(
            PatientSummary(
                id=patient_id,
                full_name=person.get("full_name") or "Patient",
                phone=person.get("phone"),
                visits=len(rows),
                last_visit=max(past) if past else None,
                next_visit=min(future) if future else None,
                records=record_counts.get(patient_id, 0),
                new_reports=unseen.get(patient_id, 0),
            )
        )
    return summaries


def list_patients(doctor_user_id: str, db: SyncPostgrestClient) -> list[PatientSummary]:
    """Everyone with a booked or completed visit, most recent first."""
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    summaries = _summaries(doctor_id, _visits_by_patient(db, doctor_id))
    return sorted(
        summaries,
        key=lambda s: s.last_visit or s.next_visit or datetime.min.replace(tzinfo=UTC),
        reverse=True,
    )


def patient_detail(doctor_user_id: str, patient_id: str, db: SyncPostgrestClient) -> PatientDetail:
    doctor_id = str(get_doctor_profile_by_user_id(doctor_user_id).id)
    visits = _visits_by_patient(db, doctor_id, patient_id)
    if not visits:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Patient not found")
    rows = (
        db.table("medical_records")
        .select("*")
        .eq("doctor_id", doctor_id)
        .eq("patient_id", patient_id)
        .order("created_at", desc=True)
        .execute()
        .data
        or []
    )
    return PatientDetail(
        patient=_summaries(doctor_id, visits)[0],
        visits=[
            PatientVisit(
                appointment_id=str(v["id"]), status=v["status"], start_time=v.get("scheduled_start")
            )
            for v in visits[patient_id]
        ],
        records=_hydrate(rows, for_doctor=True),  # type: ignore[arg-type]
    )


# ------------------------------------------------------------------------------
# Test reports
# ------------------------------------------------------------------------------


def _clean_file_name(name: str | None, extension: str) -> str:
    base = PurePath((name or "").replace("\\", "/")).name.strip()
    base = "".join(ch for ch in base if ch.isprintable())[:200]
    return base or f"Report{extension}"


def upload_report(
    patient_id: str,
    record_id: str,
    content: bytes,
    content_type: str,
    extension: str,
    file_name: str | None,
    note: str | None,
) -> LabReport:
    client = _admin()
    rows = client.table("medical_records").select("*").eq("id", record_id).execute().data
    if not rows or str(rows[0]["patient_id"]) != patient_id or rows[0]["status"] != "sent":
        raise _not_found()
    count = (
        client.table("test_reports")
        .select("id", count="exact")
        .eq("record_id", record_id)
        .limit(1)
        .execute()
        .count
        or 0
    )
    if count >= MAX_REPORTS_PER_RECORD:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"A record can hold up to {MAX_REPORTS_PER_RECORD} reports",
        )

    path = f"{patient_id}/{uuid.uuid4()}{extension}"
    try:
        client.storage.from_(REPORT_BUCKET).upload(
            path=path, file=content, file_options={"content-type": content_type}
        )
    except Exception as e:
        logger.error(f"Report upload failed for {patient_id}: {type(e).__name__}")
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Your report could not be uploaded. Please try again.",
        ) from e

    try:
        row = _run(
            client.table("test_reports").insert(
                {
                    "record_id": record_id,
                    "patient_id": patient_id,
                    "file_path": path,
                    "file_name": _clean_file_name(file_name, extension),
                    "content_type": content_type,
                    "note": (note or "").strip()[:500] or None,
                }
            )
        ).data[0]
    except Exception:
        # A file nobody can find is removed rather than left behind
        client.storage.from_(REPORT_BUCKET).remove([path])
        raise

    log_audit_event(
        actor_id=patient_id,
        action="TEST_REPORT_UPLOADED",
        target_type="test_report",
        target_id=str(row["id"]),
        metadata={"record_id": record_id, "doctor_id": str(rows[0]["doctor_id"])},
    )
    return _report(row)


def report_link(user: UserMeResponse, report_id: str, db: SyncPostgrestClient) -> str:
    """A five minute link for the patient who uploaded it or the doctor of its record."""
    rows = db.table("test_reports").select("*").eq("id", report_id).execute().data or []
    if not rows:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found")
    report: dict[str, Any] = rows[0]  # type: ignore[assignment]
    client = _admin()

    if user.role == UserRole.DOCTOR:
        record = (
            client.table("medical_records")
            .select("doctor_id")
            .eq("id", report["record_id"])
            .execute()
            .data
        )
        doctor_id = str(get_doctor_profile_by_user_id(user.id).id)
        if not record or str(record[0]["doctor_id"]) != doctor_id:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found")
        if not report.get("seen_at"):
            client.table("test_reports").update({"seen_at": datetime.now(UTC).isoformat()}).eq(
                "id", report_id
            ).execute()
    elif str(report["patient_id"]) != user.id:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found")

    try:
        signed = client.storage.from_(REPORT_BUCKET).create_signed_url(
            report["file_path"], REPORT_URL_SECONDS
        )
        url = signed.get("signedURL") or signed.get("signedUrl")
    except Exception as e:
        logger.error(f"Could not sign report {report_id}: {type(e).__name__}")
        url = None
    if not url:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="The report could not be opened. Please try again.",
        )
    return str(url)
