from fastapi import APIRouter, Depends
from postgrest import SyncPostgrestClient

from app.api.deps import get_user_db, require_doctor
from app.schemas.billing import BillingPlanChoice, BillingPricing, MyBilling
from app.schemas.payment import Payment, PaymentInfo, PaymentSubmit
from app.schemas.profile import UserMeResponse
from app.services.billing_service import choose_plan, get_my_billing, get_pricing
from app.services.payment_service import my_payments, payment_info, submit_dues

router = APIRouter(prefix="/billing", tags=["Billing"])


@router.get("/pricing", response_model=BillingPricing, summary="Current prices for doctors")
def read_pricing() -> BillingPricing:
    return get_pricing()


@router.get("/me", response_model=MyBilling, summary="Own billing plan and charges")
def read_my_billing(
    current_doctor: UserMeResponse = Depends(require_doctor),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> MyBilling:
    return get_my_billing(str(current_doctor.id), db)


@router.put("/me/plan", response_model=MyBilling, summary="Choose a billing plan")
def update_my_plan(
    choice: BillingPlanChoice,
    current_doctor: UserMeResponse = Depends(require_doctor),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> MyBilling:
    return choose_plan(str(current_doctor.id), choice.plan, db)


@router.get(
    "/payment-info", response_model=PaymentInfo, summary="Where to send money, and the rules"
)
def read_payment_info() -> PaymentInfo:
    return payment_info()


@router.get("/me/payments", response_model=list[Payment], summary="Own payments")
def read_my_payments(
    current_doctor: UserMeResponse = Depends(require_doctor),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[Payment]:
    return my_payments(str(current_doctor.id), db)


@router.post(
    "/me/payments",
    response_model=Payment,
    status_code=201,
    summary="Send the transaction ID for everything owed",
)
def pay_dues(
    payment: PaymentSubmit,
    current_doctor: UserMeResponse = Depends(require_doctor),
) -> Payment:
    return submit_dues(str(current_doctor.id), payment)
