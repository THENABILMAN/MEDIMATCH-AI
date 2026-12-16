"""Medicines from a prescription: photo, cart, order, and the pharmacy that delivers it."""

from typing import Annotated, Literal

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from postgrest import SyncPostgrestClient

from app.api.deps import (
    get_user_db,
    require_admin,
    require_patient,
    require_pharmacy,
    require_role,
)
from app.core.config import settings
from app.core.rate_limit import limit_by_user
from app.models.enums import UserRole
from app.schemas.chamber import AssistantInvite
from app.schemas.common import ShortText, UuidStr
from app.schemas.pharmacy import (
    AdminPharmacy,
    Cart,
    CartAddMany,
    CartChange,
    Coupon,
    CouponCheck,
    CouponCreate,
    CouponOffer,
    DeliveryRegion,
    FileLink,
    MedicinePage,
    MedicineUpdate,
    NewOrders,
    Order,
    OrderCancel,
    OrderCreate,
    OrderRefund,
    OrderReject,
    OrderView,
    Pharmacy,
    PharmacyMedicine,
    PharmacyOrder,
    PharmacyUpdate,
    PrescriptionRead,
    ReadLine,
)
from app.schemas.profile import UserMeResponse
from app.services import (
    cart_service,
    coupon_service,
    delivery_areas,
    order_service,
    pharmacy_service,
    prescription_service,
)

prescriptions_router = APIRouter(prefix="/prescriptions", tags=["Medicines"])
cart_router = APIRouter(prefix="/cart", tags=["Medicines"])
orders_router = APIRouter(prefix="/orders", tags=["Medicines"])
catalogue_router = APIRouter(prefix="/medicines", tags=["Medicines"])
router = APIRouter(prefix="/pharmacy", tags=["Pharmacy"])
admin_router = APIRouter(prefix="/admin/pharmacies", tags=["Admin"])

require_photo_reader = require_role([UserRole.PATIENT, UserRole.PHARMACY])


# ------------------------------------------------------------------------------
# The patient's prescription
# ------------------------------------------------------------------------------


@prescriptions_router.post(
    "",
    response_model=PrescriptionRead,
    status_code=status.HTTP_201_CREATED,
    summary="Upload a prescription photo and read its medicines",
    dependencies=[Depends(limit_by_user("upload", "RATE_LIMIT_UPLOAD"))],
)
def upload_prescription(
    file: UploadFile = File(...),
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> PrescriptionRead:
    """Takes about 20 seconds. Nothing joins the cart here: the patient checks every line first."""
    content = file.file.read(settings.MAX_UPLOAD_BYTES + 1)
    if len(content) > settings.MAX_UPLOAD_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail="This photo is too large. The limit is 10 MB.",
        )
    return prescription_service.upload(current_user.id, content, db)


@prescriptions_router.get(
    "/from-record/{record_id}",
    response_model=list[ReadLine],
    summary="The medicines in a record your doctor sent, matched to the pharmacy",
)
def lines_from_record(
    record_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[ReadLine]:
    return prescription_service.from_record(current_user.id, record_id, db)


@prescriptions_router.get(
    "/{prescription_id}", response_model=PrescriptionRead, summary="Open a prescription again"
)
def get_prescription(
    prescription_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> PrescriptionRead:
    return prescription_service.get(current_user.id, prescription_id, db)


@prescriptions_router.get(
    "/{prescription_id}/url", response_model=FileLink, summary="A short-lived link to the photo"
)
def prescription_url(
    prescription_id: UuidStr,
    current_user: UserMeResponse = Depends(require_photo_reader),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> FileLink:
    return FileLink(url=prescription_service.photo_link(current_user, prescription_id, db))


# ------------------------------------------------------------------------------
# Medicines, the cart and orders
# ------------------------------------------------------------------------------


@catalogue_router.get(
    "", response_model=list[PharmacyMedicine], summary="Search the pharmacy's medicines"
)
def search_medicines(
    search: Annotated[str, Query(min_length=2, max_length=100)],
    _: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[PharmacyMedicine]:
    return pharmacy_service.search_medicines(db, search)


@catalogue_router.get(
    "/delivery-areas",
    response_model=list[DeliveryRegion],
    summary="Regions, districts and areas an order can go to",
)
def list_delivery_areas(_: UserMeResponse = Depends(require_patient)) -> list[DeliveryRegion]:
    return delivery_areas.regions()


@catalogue_router.get(
    "/{medicine_id}/alternatives",
    response_model=list[PharmacyMedicine],
    summary="Other brands with the same generic, strength and form",
)
def medicine_alternatives(
    medicine_id: UuidStr,
    _: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[PharmacyMedicine]:
    return pharmacy_service.alternatives(db, medicine_id)


@cart_router.get("", response_model=Cart, summary="Your cart, at today's prices")
def get_cart(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Cart:
    return cart_service.get_cart(current_user.id, db)


@cart_router.post("/items", response_model=Cart, summary="Add medicines to the cart")
def add_to_cart(
    payload: CartAddMany,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Cart:
    return cart_service.add(current_user.id, payload.items, db)


@cart_router.patch(
    "/items/{medicine_id}", response_model=Cart, summary="Change a quantity, or swap the brand"
)
def change_cart_item(
    medicine_id: UuidStr,
    payload: CartChange,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Cart:
    return cart_service.change(current_user.id, medicine_id, payload, db)


@cart_router.delete("/items/{medicine_id}", response_model=Cart, summary="Remove a medicine")
def remove_cart_item(
    medicine_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Cart:
    return cart_service.remove(current_user.id, medicine_id, db)


@cart_router.post(
    "/coupon",
    response_model=CouponOffer,
    summary="Check a coupon code against your cart",
    dependencies=[Depends(limit_by_user("coupon", "RATE_LIMIT_COUPON"))],
)
def check_coupon(
    payload: CouponCheck,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> CouponOffer:
    return coupon_service.check(current_user.id, payload.code, db)


@orders_router.post(
    "",
    response_model=Order,
    status_code=status.HTTP_201_CREATED,
    summary="Order everything in the cart, delivered to an address",
)
def place_order(
    payload: OrderCreate,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Order:
    return order_service.place(current_user.id, payload, db)


@orders_router.get("/me", response_model=list[Order], summary="Your medicine orders, newest first")
def my_orders(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[Order]:
    return order_service.list_mine(current_user.id, db)


@orders_router.get("/{order_id}", response_model=Order, summary="One of your orders")
def my_order(
    order_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Order:
    return order_service.get_mine(current_user.id, order_id, db)


@orders_router.post(
    "/{order_id}/cancel", response_model=Order, summary="Cancel an order not packed yet"
)
def cancel_order(
    order_id: UuidStr,
    payload: OrderCancel,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Order:
    return order_service.cancel(current_user.id, order_id, payload.reason, db)


@orders_router.post(
    "/{order_id}/repeat", response_model=Cart, summary="Put an earlier order back in your cart"
)
def repeat_order(
    order_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Cart:
    return order_service.repeat(current_user.id, order_id, db)


@orders_router.post(
    "/{order_id}/stop-monthly", response_model=Order, summary="Stop the monthly reminder"
)
def stop_monthly(
    order_id: UuidStr,
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> Order:
    return order_service.stop_monthly(current_user.id, order_id, db)


# ------------------------------------------------------------------------------
# The pharmacy
# ------------------------------------------------------------------------------


@router.get("/me", response_model=Pharmacy, summary="The pharmacy you run")
def my_pharmacy(current_user: UserMeResponse = Depends(require_pharmacy)) -> Pharmacy:
    return pharmacy_service.my_pharmacy(current_user.id)


@router.put("/me", response_model=Pharmacy, summary="Open or close, delivery fee and contact")
def update_pharmacy(
    payload: PharmacyUpdate, current_user: UserMeResponse = Depends(require_pharmacy)
) -> Pharmacy:
    return pharmacy_service.update_pharmacy(current_user.id, payload)


@router.get("/orders", response_model=list[Order], summary="Orders sent to your pharmacy")
def pharmacy_orders(
    view: OrderView = "new", current_user: UserMeResponse = Depends(require_pharmacy)
) -> list[Order]:
    return order_service.list_for_pharmacy(current_user.id, view)


@router.get("/orders/waiting", response_model=NewOrders, summary="How many orders are new")
def waiting_orders(current_user: UserMeResponse = Depends(require_pharmacy)) -> NewOrders:
    return NewOrders(waiting=order_service.waiting_count(current_user.id))


@router.get(
    "/orders/{order_id}", response_model=PharmacyOrder, summary="An order and its prescription"
)
def pharmacy_order(
    order_id: UuidStr, current_user: UserMeResponse = Depends(require_pharmacy)
) -> PharmacyOrder:
    return order_service.get_for_pharmacy(current_user.id, order_id)


@router.post("/orders/{order_id}/reject", response_model=PharmacyOrder, summary="Turn it down")
def reject_order(
    order_id: UuidStr,
    payload: OrderReject,
    current_user: UserMeResponse = Depends(require_pharmacy),
) -> PharmacyOrder:
    return order_service.reject(current_user.id, order_id, payload)


@router.post(
    "/orders/{order_id}/refund", response_model=PharmacyOrder, summary="Record a refund you sent"
)
def refund_order(
    order_id: UuidStr,
    payload: OrderRefund,
    current_user: UserMeResponse = Depends(require_pharmacy),
) -> PharmacyOrder:
    return order_service.refund(current_user.id, order_id, payload)


@router.post(
    "/orders/{order_id}/{action}",
    response_model=PharmacyOrder,
    summary="Move an order on: accept, pack, send, then deliver",
)
def step_order(
    order_id: UuidStr,
    action: Literal["accept", "pack", "send", "deliver"],
    current_user: UserMeResponse = Depends(require_pharmacy),
) -> PharmacyOrder:
    return order_service.step(current_user.id, order_id, action)


@router.get("/coupons", response_model=list[Coupon], summary="Your coupon codes")
def pharmacy_coupons(current_user: UserMeResponse = Depends(require_pharmacy)) -> list[Coupon]:
    return coupon_service.list_for_pharmacy(current_user.id)


@router.post(
    "/coupons",
    response_model=list[Coupon],
    status_code=status.HTTP_201_CREATED,
    summary="Make a coupon code",
)
def create_coupon(
    payload: CouponCreate, current_user: UserMeResponse = Depends(require_pharmacy)
) -> list[Coupon]:
    return coupon_service.create(current_user.id, payload)


@router.delete("/coupons/{coupon_id}", response_model=list[Coupon], summary="Remove a coupon")
def remove_coupon(
    coupon_id: UuidStr, current_user: UserMeResponse = Depends(require_pharmacy)
) -> list[Coupon]:
    return coupon_service.remove(current_user.id, coupon_id)


@router.get("/medicines", response_model=MedicinePage, summary="Your medicines and prices")
def pharmacy_medicines(
    search: ShortText | None = None,
    limit: int = Query(default=25, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    current_user: UserMeResponse = Depends(require_pharmacy),
) -> MedicinePage:
    return pharmacy_service.list_medicines(current_user.id, search, limit, offset)


@router.put(
    "/medicines/{medicine_id}", response_model=PharmacyMedicine, summary="Change price or stock"
)
def update_medicine(
    medicine_id: UuidStr,
    payload: MedicineUpdate,
    current_user: UserMeResponse = Depends(require_pharmacy),
) -> PharmacyMedicine:
    return pharmacy_service.update_medicine(current_user.id, medicine_id, payload)


# ------------------------------------------------------------------------------
# Admins choose who runs a pharmacy
# ------------------------------------------------------------------------------


@admin_router.get("", response_model=list[AdminPharmacy], summary="Pharmacies and their staff")
def admin_pharmacies(_: UserMeResponse = Depends(require_admin)) -> list[AdminPharmacy]:
    return pharmacy_service.admin_pharmacies()


@admin_router.post(
    "/{pharmacy_id}/staff",
    response_model=list[AdminPharmacy],
    status_code=status.HTTP_201_CREATED,
    summary="Invite a Gmail to run this pharmacy",
)
def invite_staff(
    pharmacy_id: UuidStr,
    payload: AssistantInvite,
    current_user: UserMeResponse = Depends(require_admin),
) -> list[AdminPharmacy]:
    return pharmacy_service.invite_staff(current_user.id, pharmacy_id, payload.email)


@admin_router.delete(
    "/staff/{staff_id}", response_model=list[AdminPharmacy], summary="End someone's access"
)
def remove_staff(
    staff_id: UuidStr, current_user: UserMeResponse = Depends(require_admin)
) -> list[AdminPharmacy]:
    return pharmacy_service.remove_staff(current_user.id, staff_id)
