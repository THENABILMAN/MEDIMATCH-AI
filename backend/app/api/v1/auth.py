from typing import Any

from fastapi import APIRouter, Depends, status

from app.api.deps import require_patient
from app.core.rate_limit import limit_by_ip
from app.schemas.auth import (
    LoginRequest,
    RegisterDoctorRequest,
    RegisterPatientRequest,
    TokenResponse,
)
from app.schemas.profile import UserMeResponse
from app.schemas.responses import RegisterResponse
from app.services.auth_service import (
    become_doctor_service,
    login_service,
    register_doctor_service,
    register_patient_service,
)

router = APIRouter(prefix="/auth", tags=["Authentication"])


@router.post(
    "/register-patient",
    status_code=status.HTTP_201_CREATED,
    response_model=RegisterResponse,
    summary="Register a new patient account",
    dependencies=[Depends(limit_by_ip("register", "RATE_LIMIT_REGISTER"))],
)
def register_patient(payload: RegisterPatientRequest) -> dict[str, Any]:
    return register_patient_service(payload)


@router.post(
    "/register-doctor",
    status_code=status.HTTP_201_CREATED,
    response_model=RegisterResponse,
    summary="Register a new doctor account with pending verification",
    dependencies=[Depends(limit_by_ip("register", "RATE_LIMIT_REGISTER"))],
)
def register_doctor(payload: RegisterDoctorRequest) -> dict[str, Any]:
    return register_doctor_service(payload)


@router.post(
    "/become-doctor",
    response_model=RegisterResponse,
    summary="Make a brand-new Google sign up a doctor account, pending review",
)
def become_doctor(current_user: UserMeResponse = Depends(require_patient)) -> dict[str, Any]:
    return become_doctor_service(current_user.id)


@router.post(
    "/login",
    response_model=TokenResponse,
    summary="Authenticate and receive JWT access token",
    dependencies=[Depends(limit_by_ip("login", "RATE_LIMIT_LOGIN"))],
)
def login(payload: LoginRequest) -> TokenResponse:
    return login_service(payload)
