"""Prescription photos, the medicine cart, orders, and the pharmacy that fills them."""

from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StringConstraints,
    computed_field,
    field_validator,
    model_validator,
)

from app.schemas.common import UuidStr
from app.schemas.payment import PaymentSubmit, RefundSent

Match = Literal["sure", "check", "none"]
Suggestion = Literal["exact", "same", "closest"]
OrderStatus = Literal[
    "placed", "accepted", "packed", "on_the_way", "delivered", "rejected", "cancelled"
]
OrderPayment = Literal["on_delivery", "checking", "paid", "not_paid", "refund_due", "refunded"]
OrderMethod = Literal["cash", "bkash", "nagad"]
OrderView = Literal["new", "active", "refunds", "done"]
Quantity = Annotated[int, Field(ge=1, le=500)]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


def bd_phone(value: str) -> str:
    """An 11 digit Bangladeshi mobile number, however it was typed."""
    digits = "".join(ch for ch in value if ch.isascii() and ch.isdigit())
    if digits.startswith("880"):
        digits = digits[2:]
    if len(digits) != 11 or not digits.startswith("01") or digits[2] not in "3456789":
        raise ValueError("Enter an 11 digit mobile number, such as 01712345678")
    return digits


class Pharmacy(BaseModel):
    id: str
    name: str
    address: str | None = None
    phone: str | None = None
    is_open: bool
    # Inside Dhaka City
    delivery_fee_bdt: int
    delivery_fee_outside_bdt: int
    # Null means cash on delivery only
    payment_number: str | None = None


class PharmacyMedicine(BaseModel):
    id: str
    name: str
    generic_name: str | None = None
    strength: str | None = None
    form: str | None = None
    manufacturer: str | None = None
    price_bdt: float
    in_stock: bool


class ReadLine(BaseModel):
    """One prescribed medicine, with the pharmacy's products that could be it."""

    written: str
    name: str
    strength: str = ""
    form: str = ""
    dose: str = ""
    duration: str = ""
    # "sure" is safe to preselect. "check" must be chosen by the patient. "none" has no options
    match: Match
    options: list[PharmacyMedicine]
    # Why the first option is recommended, or null when no option is clearly the right one
    suggestion: Suggestion | None = None
    # For the whole course, or null when the dose or duration is not clear
    quantity: int | None = None


class PrescriptionRead(BaseModel):
    id: str
    created_at: datetime
    was_read: bool
    lines: list[ReadLine]


class FileLink(BaseModel):
    url: str


class CartAdd(Strict):
    medicine_id: UuidStr
    quantity: Quantity = 1
    prescription_id: UuidStr | None = None
    record_id: UuidStr | None = None


class CartAddMany(Strict):
    items: list[CartAdd] = Field(min_length=1, max_length=40)


class CartChange(Strict):
    quantity: Quantity | None = None
    swap_to: UuidStr | None = Field(default=None, description="Another brand, in its place")

    @model_validator(mode="after")
    def _one(self) -> "CartChange":
        if self.quantity is None and self.swap_to is None:
            raise ValueError("Say what to change")
        return self


class CartItem(BaseModel):
    medicine: PharmacyMedicine
    quantity: int
    prescription_id: str | None = None
    record_id: str | None = None
    line_total_bdt: float


class Cart(BaseModel):
    pharmacy: Pharmacy | None = None
    items: list[CartItem]
    # Delivery is added at checkout, once the patient says where
    subtotal_bdt: int
    # An order needs at least one medicine from a prescription
    has_prescription: bool


CouponCode = Annotated[
    str, StringConstraints(strip_whitespace=True, to_upper=True, pattern=r"^[A-Za-z0-9]{3,20}$")
]


class CouponCheck(Strict):
    code: CouponCode


class CouponOffer(BaseModel):
    """What a valid code takes off the medicines."""

    code: str
    percent_off: int
    min_subtotal_bdt: int


class CouponCreate(Strict):
    code: CouponCode
    percent_off: int = Field(ge=1, le=90)
    min_subtotal_bdt: int = Field(default=0, ge=0, le=1_000_000)
    last_day: date | None = None


class Coupon(CouponOffer):
    id: str
    last_day: date | None = None


class DeliveryDistrict(BaseModel):
    name: str
    # Empty where the patient writes the area in the address
    areas: list[str]


class DeliveryRegion(BaseModel):
    name: str
    districts: list[DeliveryDistrict]


class OrderCreate(Strict):
    recipient_name: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=2, max_length=100)
    ]
    phone: str
    address: Annotated[str, StringConstraints(strip_whitespace=True, min_length=10, max_length=300)]
    region: Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)]
    district: Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)]
    area: Annotated[str, StringConstraints(strip_whitespace=True, max_length=100)] = ""
    note: Annotated[str, StringConstraints(strip_whitespace=True, max_length=300)] = ""
    monthly: bool = Field(default=False, description="Remind me to buy these again every month")
    coupon_code: CouponCode | None = None
    expected_total_bdt: int = Field(ge=1, description="The total the patient was shown")
    # Left out for cash on delivery
    payment: PaymentSubmit | None = None

    @field_validator("phone")
    @classmethod
    def _phone(cls, value: str) -> str:
        return bd_phone(value)


class OrderItem(BaseModel):
    id: str
    # Null when the pharmacy no longer sells it
    medicine_id: str | None = None
    name: str
    generic_name: str | None = None
    strength: str | None = None
    form: str | None = None
    unit_price_bdt: float
    quantity: int
    prescription_id: str | None = None
    record_id: str | None = None


class Order(BaseModel):
    id: str
    order_no: int
    status: OrderStatus
    pharmacy: Pharmacy
    recipient_name: str
    phone: str
    address: str
    # Empty on orders from before checkout asked for them
    region: str | None = None
    district: str | None = None
    area: str | None = None
    note: str | None = None
    monthly: bool = False
    # A monthly order that was last delivered a month ago
    repeat_due: bool = False
    items: list[OrderItem]
    subtotal_bdt: int
    discount_bdt: int = 0
    coupon_code: str | None = None
    delivery_fee_bdt: int
    total_bdt: int
    payment_method: OrderMethod
    payment_status: OrderPayment
    sender_number: str | None = None
    transaction_id: str | None = None
    refund_transaction_id: str | None = None
    closed_reason: str | None = None
    placed_at: datetime
    accepted_at: datetime | None = None
    packed_at: datetime | None = None
    sent_at: datetime | None = None
    closed_at: datetime | None = None

    @computed_field  # type: ignore[prop-decorator]
    @property
    def full_address(self) -> str:
        return ", ".join(filter(None, (self.address, self.area, self.district, self.region)))


class PrescriptionSource(BaseModel):
    """What was prescribed, for the pharmacist to compare with the order."""

    kind: Literal["photo", "record"]
    id: str
    # The MediMatch doctor who wrote it. A photo carries its own name
    doctor_name: str | None = None
    written_at: datetime | None = None
    lines: list[str]


class PharmacyOrder(Order):
    sources: list[PrescriptionSource] = Field(default_factory=list)


class OrderCancel(Strict):
    reason: Annotated[str, StringConstraints(strip_whitespace=True, max_length=300)] = ""


class OrderReject(Strict):
    reason: Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=300)]
    money_received: bool = Field(
        default=True, description="False when a bKash or Nagad payment never arrived"
    )


class OrderRefund(Strict):
    """Either the refund's transaction ID, or that the money never arrived."""

    transaction_id: str | None = None
    never_received: bool = False

    @field_validator("transaction_id")
    @classmethod
    def _txid(cls, value: str | None) -> str | None:
        return None if value is None else RefundSent(transaction_id=value).transaction_id

    @model_validator(mode="after")
    def _one(self) -> "OrderRefund":
        if self.never_received == (self.transaction_id is not None):
            raise ValueError("Enter the refund's transaction ID, or say the money never arrived")
        return self


class PharmacyUpdate(Strict):
    is_open: bool
    delivery_fee_bdt: int = Field(ge=0, le=5000)
    delivery_fee_outside_bdt: int = Field(ge=0, le=5000)
    address: Annotated[str, StringConstraints(strip_whitespace=True, max_length=300)] = ""
    phone: Annotated[str, StringConstraints(strip_whitespace=True, max_length=30)] = ""
    payment_number: str = ""

    @field_validator("payment_number")
    @classmethod
    def _number(cls, value: str) -> str:
        return bd_phone(value) if value.strip() else ""


class MedicineUpdate(Strict):
    price_bdt: float = Field(ge=0.01, le=1_000_000)
    in_stock: bool


class MedicinePage(BaseModel):
    items: list[PharmacyMedicine]
    total: int
    limit: int
    offset: int


class NewOrders(BaseModel):
    waiting: int


class StaffRow(BaseModel):
    id: str
    email: str
    status: Literal["invited", "active"]
    full_name: str | None = None
    invited_at: datetime
    joined_at: datetime | None = None


class AdminPharmacy(Pharmacy):
    medicine_count: int
    staff: list[StaffRow]
