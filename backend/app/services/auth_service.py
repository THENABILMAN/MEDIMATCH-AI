import logging
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import HTTPException, status

from app.core.cache import forgets_profiles
from app.core.config import settings
from app.core.supabase import create_auth_client, get_supabase_admin_client
from app.models.enums import UserRole, VerificationStatus
from app.schemas.auth import (
    LoginRequest,
    RegisterDoctorRequest,
    RegisterPatientRequest,
    TokenResponse,
)
from app.services.audit_service import log_audit_event
from app.services.profile_service import get_user_profile

logger = logging.getLogger(__name__)

# The same answer whatever went wrong, so this cannot be used to test which emails have accounts
REGISTRATION_FAILED = "We could not create this account. If you already have one, please sign in."
ALREADY_A_PATIENT = (
    "This Google account already has a patient account, so it can't become a doctor account. "
    "Register as a doctor with a different email."
)


def _require_admin_client() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service unavailable",
        )
    return client


def _create_account(
    client: Any, req: RegisterPatientRequest | RegisterDoctorRequest, role: UserRole
) -> str:
    """Creates the sign-in identity and profile together, or leaves neither behind."""
    try:
        auth_res = client.auth.admin.create_user(
            {
                "email": req.email,
                "password": req.password,
                "email_confirm": True,
                "user_metadata": {
                    "full_name": req.full_name,
                    "phone": req.phone,
                    "role": role.value,
                },
            }
        )
        user_id = str(auth_res.user.id)
    except Exception as e:
        logger.warning(f"Sign up failed: {type(e).__name__}")
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=REGISTRATION_FAILED,
        ) from e

    try:
        client.table("profiles").upsert(
            {"id": user_id, "role": role.value, "full_name": req.full_name, "phone": req.phone}
        ).execute()
    except Exception:
        _remove_account(client, user_id)
        raise
    return user_id


def _remove_account(client: Any, user_id: str) -> None:
    try:
        client.auth.admin.delete_user(user_id)
    except Exception as e:
        logger.error(f"Could not remove incomplete account {user_id}: {type(e).__name__}")


@forgets_profiles
def register_patient_service(req: RegisterPatientRequest) -> dict[str, Any]:
    """Register a new patient account."""
    client = _require_admin_client()
    user_id = _create_account(client, req, UserRole.PATIENT)

    log_audit_event(
        actor_id=user_id,
        action="REGISTER_PATIENT",
        target_type="profiles",
        target_id=user_id,
    )

    return {
        "message": "Patient registered successfully",
        "user_id": user_id,
        "role": UserRole.PATIENT.value,
    }


@forgets_profiles
def register_doctor_service(req: RegisterDoctorRequest) -> dict[str, Any]:
    """Register a new doctor account with default 'pending' verification status."""
    client = _require_admin_client()
    user_id = _create_account(client, req, UserRole.DOCTOR)

    try:
        res_doc = (
            client.table("doctor_profiles")
            .insert(
                {
                    "user_id": user_id,
                    "bio": req.bio,
                    "qualifications": req.qualifications,
                    "years_experience": req.years_experience,
                    "consultation_fee": req.consultation_fee,
                    "clinic_name": req.clinic_name,
                    "city": req.city,
                    "verification_status": VerificationStatus.PENDING.value,
                }
            )
            .execute()
        )
        if req.specialty_ids:
            doctor_id = str(res_doc.data[0]["id"])
            client.table("doctor_specialties").insert(
                [{"doctor_id": doctor_id, "specialty_id": s_id} for s_id in req.specialty_ids]
            ).execute()
    except Exception as e:
        logger.warning(f"Doctor profile setup failed: {type(e).__name__}")
        _remove_account(client, user_id)
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=REGISTRATION_FAILED,
        ) from e

    log_audit_event(
        actor_id=user_id,
        action="REGISTER_DOCTOR",
        target_type="doctor_profiles",
        target_id=user_id,
        metadata={"city": req.city},
    )

    return {
        "message": "Doctor registered successfully. Account pending administrative approval.",
        "user_id": user_id,
        "role": UserRole.DOCTOR.value,
        "verification_status": VerificationStatus.PENDING.value,
    }


@forgets_profiles
def become_doctor_service(user_id: str) -> dict[str, Any]:
    """Turns a brand-new patient account into a doctor account.

    Google sign-in creates a patient, because the identity provider cannot carry a role. Someone
    who chose "I'm a doctor" before going to Google is switched here, but only while the account
    is new and has done nothing as a patient. The doctor still needs an admin's approval.
    """
    client = _require_admin_client()
    rows = client.table("profiles").select("role, created_at").eq("id", user_id).execute().data
    if not rows or rows[0]["role"] != UserRole.PATIENT.value:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "Only a new patient account can become a doctor"
        )

    created = datetime.fromisoformat(str(rows[0]["created_at"]).replace("Z", "+00:00"))
    if datetime.now(UTC) - created > timedelta(minutes=settings.NEW_ACCOUNT_ROLE_MINUTES):
        raise HTTPException(status.HTTP_409_CONFLICT, ALREADY_A_PATIENT)

    for table in ("appointments", "payments", "medical_records"):
        column = "payer_id" if table == "payments" else "patient_id"
        if client.table(table).select("id").eq(column, user_id).limit(1).execute().data:
            raise HTTPException(status.HTTP_409_CONFLICT, ALREADY_A_PATIENT)

    client.table("profiles").update({"role": UserRole.DOCTOR.value}).eq("id", user_id).eq(
        "role", UserRole.PATIENT.value
    ).execute()
    log_audit_event(
        actor_id=user_id,
        action="REGISTER_DOCTOR",
        target_type="profiles",
        target_id=user_id,
        metadata={"via": "google"},
    )
    return {
        "message": "Your doctor account is ready. Fill in your profile so an admin can review it.",
        "user_id": user_id,
        "role": UserRole.DOCTOR.value,
    }


def login_service(req: LoginRequest) -> TokenResponse:
    """Authenticate via Supabase Auth and return access token with role."""
    client = create_auth_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service unavailable",
        )

    try:
        auth_res = client.auth.sign_in_with_password(
            {
                "email": req.email,
                "password": req.password,
            }
        )
    except Exception as e:
        logger.info(f"Login failed: {type(e).__name__}")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password",
            headers={"WWW-Authenticate": "Bearer"},
        ) from e

    if not auth_res or not auth_res.session:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication failed: No active session",
        )

    user_id = str(auth_res.user.id)
    token = auth_res.session.access_token

    # Retrieve profile to return current role and name
    profile = get_user_profile(user_id, email=req.email)

    log_audit_event(
        actor_id=user_id,
        action="LOGIN_SUCCESS",
        target_type="auth.users",
        target_id=user_id,
    )

    return TokenResponse(
        access_token=token,
        token_type="bearer",
        user_id=user_id,
        role=profile.role,
        full_name=profile.full_name,
    )
