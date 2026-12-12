import logging
from math import ceil
from typing import Any

from fastapi import HTTPException, status
from postgrest import SyncPostgrestClient

from app.core.cache import forgets_profiles
from app.core.supabase import (
    any_contains_filter,
    contains_pattern,
    get_supabase_admin_client,
    get_supabase_client,
    search_words,
)
from app.models.enums import VerificationStatus
from app.schemas.doctor import (
    DoctorCredentialRead,
    DoctorProfileCreateOrUpdate,
    DoctorSearchResult,
    PublicDoctorRead,
)
from app.schemas.profile import DoctorProfileRead, SpecialtyRead
from app.search.cities import city_spellings
from app.services.audit_service import log_audit_event
from app.services.doctor_events import on_doctor_updated

logger = logging.getLogger(__name__)

CREDENTIAL_BUCKET = "doctor-credentials"
CREDENTIAL_URL_SECONDS = 300
VERIFICATION_ACTIONS = [
    "CREATE_DOCTOR_PROFILE",
    "DOCTOR_MATERIAL_PROFILE_UPDATE",
    "APPROVE_DOCTOR",
    "REJECT_DOCTOR",
    "SUSPEND_DOCTOR",
]


def detect_document_type(content: bytes) -> tuple[str, str] | None:
    """Identifies a file from its bytes. A client's filename and content type are only claims."""
    if content.startswith(b"%PDF-"):
        return "application/pdf", ".pdf"
    if content.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png", ".png"
    if content.startswith(b"\xff\xd8\xff"):
        return "image/jpeg", ".jpg"
    if content[:4] == b"RIFF" and content[8:12] == b"WEBP":
        return "image/webp", ".webp"
    return None


def get_doctor_profile_by_user_id(user_id: str) -> DoctorProfileRead:
    """Fetch complete doctor profile for the authenticated doctor."""
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )

    resp = (
        client.table("doctor_profiles")
        .select("*, doctor_specialties(specialties(*))")
        .eq("user_id", user_id)
        .execute()
    )

    if not resp.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Doctor profile not found for this user",
        )

    raw_doc = resp.data[0]
    specialties = []
    for ds in raw_doc.get("doctor_specialties", []):
        spec = ds.get("specialties")
        if spec:
            specialties.append(spec)

    return DoctorProfileRead(
        id=str(raw_doc["id"]),
        user_id=str(raw_doc["user_id"]),
        bio=raw_doc.get("bio"),
        qualifications=raw_doc.get("qualifications") or [],
        years_experience=raw_doc.get("years_experience", 0),
        consultation_fee=float(raw_doc.get("consultation_fee", 0.0)),
        clinic_name=raw_doc.get("clinic_name"),
        city=raw_doc.get("city", "Dhaka"),
        verification_status=raw_doc.get("verification_status", "pending"),
        specialties=specialties,
        created_at=raw_doc.get("created_at"),
        updated_at=raw_doc.get("updated_at"),
    )


@forgets_profiles
def upsert_doctor_profile(user_id: str, payload: DoctorProfileCreateOrUpdate) -> DoctorProfileRead:
    """Create or update a doctor profile.

    A new or edited profile transitions to 'pending'; saving without changes keeps its status.
    A suspended doctor cannot edit, since that would clear the suspension.
    Material edits to an approved profile are tracked in audit_logs and trigger on_doctor_updated.
    """
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )

    # Check if doctor profile already exists
    existing = client.table("doctor_profiles").select("*").eq("user_id", user_id).execute()
    doc_data = {
        "user_id": user_id,
        "bio": payload.bio,
        "qualifications": payload.qualifications,
        "years_experience": payload.years_experience,
        "consultation_fee": payload.consultation_fee,
        "clinic_name": payload.clinic_name,
        "city": payload.city,
        "verification_status": VerificationStatus.PENDING.value,  # Reset to pending on any update
    }

    if existing.data:
        old_doc = existing.data[0]
        doctor_id = str(old_doc["id"])
        if old_doc.get("verification_status") == VerificationStatus.SUSPENDED.value:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This profile is suspended. Please contact support.",
            )

        was_approved = old_doc.get("verification_status") == VerificationStatus.APPROVED.value

        # Identify changed fields
        changed_fields = [
            k
            for k in [
                "bio",
                "qualifications",
                "years_experience",
                "consultation_fee",
                "clinic_name",
                "city",
            ]
            if old_doc.get(k) != doc_data[k]
        ]

        # Only a request that sends specialty_ids may change them
        specialties_sent = "specialty_ids" in payload.model_fields_set
        old_specialties = (
            client.table("doctor_specialties")
            .select("specialty_id")
            .eq("doctor_id", doctor_id)
            .execute()
        )
        old_specialty_ids = {str(row["specialty_id"]) for row in old_specialties.data or []}
        if specialties_sent and set(payload.specialty_ids) != old_specialty_ids:
            changed_fields.append("specialties")

        if not changed_fields:
            return get_doctor_profile_by_user_id(user_id)

        # Update doctor profile table
        client.table("doctor_profiles").update(doc_data).eq("id", doctor_id).execute()

        if "specialties" in changed_fields:
            client.table("doctor_specialties").delete().eq("doctor_id", doctor_id).execute()
            if payload.specialty_ids:
                entries = [
                    {"doctor_id": doctor_id, "specialty_id": sid} for sid in payload.specialty_ids
                ]
                client.table("doctor_specialties").insert(entries).execute()

        # Material edit audit log
        if was_approved:
            log_audit_event(
                actor_id=user_id,
                action="DOCTOR_MATERIAL_PROFILE_UPDATE",
                target_type="doctor_profiles",
                target_id=doctor_id,
                metadata={
                    "previous_status": VerificationStatus.APPROVED.value,
                    "new_status": VerificationStatus.PENDING.value,
                    "changed_fields": changed_fields,
                },
            )
            on_doctor_updated(doctor_id=doctor_id, updated_fields=changed_fields)
    else:
        # Create new doctor profile
        res = client.table("doctor_profiles").insert(doc_data).execute()
        doctor_id = str(res.data[0]["id"])
        if payload.specialty_ids:
            entries = [
                {"doctor_id": doctor_id, "specialty_id": sid} for sid in payload.specialty_ids
            ]
            client.table("doctor_specialties").insert(entries).execute()

        log_audit_event(
            actor_id=user_id,
            action="CREATE_DOCTOR_PROFILE",
            target_type="doctor_profiles",
            target_id=doctor_id,
            metadata={"city": payload.city, "status": VerificationStatus.PENDING.value},
        )

    return get_doctor_profile_by_user_id(user_id)


def add_doctor_credential(user_id: str, file_path: str, document_type: str) -> DoctorCredentialRead:
    """Store record of uploaded credential document in doctor_credentials table."""
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )

    # Get doctor ID
    doc_res = client.table("doctor_profiles").select("id").eq("user_id", user_id).execute()
    if not doc_res.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Doctor profile not found. Please create doctor profile first.",
        )
    doctor_id = str(doc_res.data[0]["id"])

    data = {
        "doctor_id": doctor_id,
        "file_path": file_path,
        "document_type": document_type,
    }
    res = client.table("doctor_credentials").insert(data).execute()
    created = res.data[0]

    log_audit_event(
        actor_id=user_id,
        action="UPLOAD_CREDENTIAL",
        target_type="doctor_credentials",
        target_id=str(created["id"]),
        metadata={"document_type": document_type},
    )

    return DoctorCredentialRead(
        id=str(created["id"]),
        doctor_id=str(created["doctor_id"]),
        file_path=created["file_path"],
        document_type=created["document_type"],
        uploaded_at=created["uploaded_at"],
    )


def list_my_credentials(user_id: str, db: SyncPostgrestClient) -> list[DoctorCredentialRead]:
    """Lists the doctor's own uploaded credential records, newest first, as the caller."""
    try:
        doctor = get_doctor_profile_by_user_id(user_id)
    except HTTPException as e:
        # No profile yet means nothing uploaded yet
        if e.status_code == status.HTTP_404_NOT_FOUND:
            return []
        raise
    res = (
        db.table("doctor_credentials")
        .select("*")
        .eq("doctor_id", doctor.id)
        .order("uploaded_at", desc=True)
        .execute()
    )
    return [DoctorCredentialRead.model_validate(row) for row in res.data or []]


def get_credential_url(credential_id: str, user_id: str, is_admin: bool) -> dict[str, str]:
    """Creates a short-lived link to a credential file for its owner or an admin."""
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Credential storage is unavailable",
        )

    res = (
        client.table("doctor_credentials")
        .select("file_path, doctor_profiles(user_id)")
        .eq("id", credential_id)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Credential not found")

    credential = res.data[0]
    owner_id = (credential.get("doctor_profiles") or {}).get("user_id")
    if not is_admin and str(owner_id) != str(user_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You do not have access to this document",
        )

    try:
        signed = client.storage.from_(CREDENTIAL_BUCKET).create_signed_url(
            credential["file_path"], CREDENTIAL_URL_SECONDS
        )
        url = signed.get("signedURL") or signed.get("signedUrl")
    except Exception as e:
        logger.error(f"Could not sign credential {credential_id}: {type(e).__name__}")
        url = None

    if not url:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="This document could not be opened. Please try again.",
        )

    log_audit_event(
        actor_id=user_id,
        action="VIEW_CREDENTIAL",
        target_type="doctor_credentials",
        target_id=credential_id,
        metadata={"by_admin": is_admin},
    )
    return {"url": url}


def get_verification_history(user_id: str) -> list[dict[str, Any]]:
    """Returns status events for the doctor's timeline, without exposing which admin acted."""
    try:
        doctor = get_doctor_profile_by_user_id(user_id)
    except HTTPException as e:
        # No profile yet means nothing has happened to it yet
        if e.status_code == status.HTTP_404_NOT_FOUND:
            return []
        raise
    client = get_supabase_admin_client()
    res = (
        client.table("audit_logs")
        .select("action, created_at, metadata")
        .eq("target_type", "doctor_profiles")
        .eq("target_id", doctor.id)
        .in_("action", VERIFICATION_ACTIONS)
        .order("created_at", desc=False)
        .execute()
    )
    return [
        {
            "action": row["action"],
            "created_at": row["created_at"],
            "reason": (row.get("metadata") or {}).get("reason"),
        }
        for row in res.data or []
    ]


def _public_doctor(doc: dict[str, Any], specialties: list[dict[str, Any]]) -> PublicDoctorRead:
    fee = doc.get("consultation_fee")
    return PublicDoctorRead(
        id=str(doc["id"]),
        full_name=doc["full_name"],
        bio=doc.get("bio"),
        qualifications=doc.get("qualifications") or [],
        years_experience=doc.get("years_experience"),
        consultation_fee=float(fee) if fee is not None else None,
        clinic_name=doc.get("clinic_name"),
        city=doc.get("city"),
        verification_status=VerificationStatus.APPROVED,
        specialties=[
            SpecialtyRead(id=str(s["id"]), name=s["name"], description=s.get("description"))
            for s in specialties
        ],
        listing_source=doc.get("listing_source") or "registered",
        source_url=doc.get("source_url"),
        bmdc_number=doc.get("bmdc_number"),
        designation=doc.get("designation"),
        specialty_text=doc.get("specialty_text"),
    )


def _specialties_by_doctor(client: Any, doctor_ids: list[str]) -> dict[str, list[dict[str, Any]]]:
    """Every specialty of the given doctors, in one query."""
    if not doctor_ids:
        return {}
    rows = (
        client.table("doctor_specialties")
        .select("doctor_id, specialties(id, name, description)")
        .in_("doctor_id", doctor_ids)
        .execute()
        .data
        or []
    )
    found: dict[str, list[dict[str, Any]]] = {}
    for row in rows:
        if row.get("specialties"):
            found.setdefault(str(row["doctor_id"]), []).append(row["specialties"])
    return found


def _specialty_ids_matching(client: Any, specialty: str) -> list[str]:
    """The specialty with exactly this name or id, else those whose name contains the text.

    An exact name wins, because "ENT" is also inside "Gastroenterology" and "Dentistry".
    """
    s_filter = specialty.lower().strip()
    specialties = client.table("specialties").select("id, name").execute().data or []
    exact = [
        str(s["id"]) for s in specialties if s_filter in (s["name"].lower(), str(s["id"]).lower())
    ]
    if exact:
        return exact
    return [
        str(s["id"])
        for s in specialties
        if s_filter in s["name"].lower() or s_filter == str(s["id"])
    ]


# Free-text search looks in these columns of public_doctors
TEXT_SEARCH_COLUMNS = ("full_name", "clinic_name", "designation", "specialty_text")


def search_public_doctors(
    q: str | None = None,
    specialty: str | None = None,
    city: str | None = None,
    max_fee: float | None = None,
    min_experience: int | None = None,
    sort_by: str | None = None,
    page: int = 1,
    page_size: int = 10,
) -> DoctorSearchResult:
    """Search doctors available to the public.

    CRITICAL NON-NEGOTIABLE RULE:
    Strictly returns ONLY doctors where verification_status = 'approved'.
    Never returns credential files, private phone numbers, or unapproved records.
    """
    client = get_supabase_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )

    # The specialty filter runs inside the query, so pages and totals stay correct at any size
    select = "*"
    specialty_ids: list[str] = []
    if specialty:
        specialty_ids = _specialty_ids_matching(client, specialty)
        if not specialty_ids:
            return DoctorSearchResult(
                items=[], total=0, page=page, page_size=page_size, total_pages=1
            )
        select = "*, doctor_specialties!inner(specialty_id)"

    query = (
        client.table("public_doctors")
        .select(select, count="exact")
        .eq("verification_status", VerificationStatus.APPROVED.value)
    )
    if specialty_ids:
        query = query.in_("doctor_specialties.specialty_id", specialty_ids)
    spellings = city_spellings(city)
    if spellings:
        query = query.or_(any_contains_filter("city", spellings))
    # Every word must appear in the name, hospital, job title or listed specialty
    for word in search_words(q):
        query = query.or_(
            ",".join(f"{column}.ilike.{contains_pattern(word)}" for column in TEXT_SEARCH_COLUMNS)
        )
    if max_fee is not None:
        query = query.lte("consultation_fee", max_fee)
    if min_experience is not None:
        query = query.gte("years_experience", min_experience)

    # Unknown fees and experience go last whichever way the list is sorted
    if sort_by == "fee_asc":
        query = query.order("consultation_fee", desc=False, nullsfirst=False)
    elif sort_by == "fee_desc":
        query = query.order("consultation_fee", desc=True, nullsfirst=False)
    elif sort_by == "experience_desc":
        query = query.order("years_experience", desc=True, nullsfirst=False)
    else:
        # Doctors who joined MediMatch come before directory listings
        query = query.order("listing_source", desc=True).order("created_at", desc=True)
    query = query.order("id")

    offset = (page - 1) * page_size
    result = query.range(offset, offset + page_size - 1).execute()
    total = result.count or 0
    raw_doctors = result.data or []
    specialties = _specialties_by_doctor(client, [str(doc["id"]) for doc in raw_doctors])

    items = [_public_doctor(doc, specialties.get(str(doc["id"]), [])) for doc in raw_doctors]
    total_pages = max(1, ceil(total / page_size)) if page_size else 1
    return DoctorSearchResult(
        items=items,
        total=total,
        page=page,
        page_size=page_size,
        total_pages=total_pages,
    )


def get_public_doctor_by_id(doctor_id: str) -> PublicDoctorRead:
    """Fetch public profile for a single doctor.

    Returns 404 if doctor is not found OR verification_status != 'approved'.
    """
    client = get_supabase_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database service unavailable",
        )

    res = (
        client.table("public_doctors")
        .select("*")
        .eq("id", doctor_id)
        .eq("verification_status", VerificationStatus.APPROVED.value)
        .execute()
    )

    if not res.data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Doctor not found or not currently approved for public search",
        )

    raw_doc = res.data[0]
    specialties = _specialties_by_doctor(client, [str(raw_doc["id"])])
    return _public_doctor(raw_doc, specialties.get(str(raw_doc["id"]), []))
