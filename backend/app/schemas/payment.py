"""bKash and Nagad payments. Amounts are whole taka. No money moves through the app."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

PaymentMethod = Literal["bkash", "nagad"]
PaymentPurpose = Literal["appointment_deposit", "doctor_dues"]
PaymentStatus = Literal["pending", "verified", "rejected"]


def _transaction_id(value: str) -> str:
    """bKash and Nagad IDs are letters and digits. Spaces and case from copying are tidied."""
    cleaned = "".join(value.split()).upper()
    if not 6 <= len(cleaned) <= 20 or not cleaned.isalnum() or not cleaned.isascii():
        raise ValueError("Enter the transaction ID exactly as bKash or Nagad shows it")
    return cleaned


class PaymentInfo(BaseModel):
    """What the apps show before someone pays."""

    pay_to_number: str
    methods: list[PaymentMethod]
    deposit_percent: int
    patient_refund_percent: int
    hold_minutes: int
    refund_hours: int


class PaymentSubmit(BaseModel):
    model_config = ConfigDict(extra="forbid")

    method: PaymentMethod
    sender_number: str = Field(description="The bKash or Nagad number the money was sent from")
    transaction_id: str

    @field_validator("sender_number")
    @classmethod
    def _sender(cls, value: str) -> str:
        digits = "".join(ch for ch in value if ch.isdigit())
        if digits.startswith("880"):
            digits = digits[2:]
        if len(digits) != 11 or not digits.startswith("01") or digits[2] not in "3456789":
            raise ValueError("Enter the 11 digit number you sent from, such as 01712345678")
        return digits

    @field_validator("transaction_id")
    @classmethod
    def _txid(cls, value: str) -> str:
        return _transaction_id(value)


class PaymentReview(BaseModel):
    model_config = ConfigDict(extra="forbid")

    note: str | None = Field(default=None, max_length=500)


class PaymentRejection(BaseModel):
    model_config = ConfigDict(extra="forbid")

    note: str = Field(min_length=3, max_length=500, description="Why, shown to the payer")


class RefundSent(BaseModel):
    model_config = ConfigDict(extra="forbid")

    transaction_id: str

    @field_validator("transaction_id")
    @classmethod
    def _txid(cls, value: str) -> str:
        return _transaction_id(value)


class Payment(BaseModel):
    id: str
    purpose: PaymentPurpose
    appointment_id: str | None = None
    amount_bdt: int
    method: PaymentMethod
    sender_number: str
    transaction_id: str
    status: PaymentStatus
    review_note: str | None = None
    reviewed_at: datetime | None = None
    refund_bdt: int | None = None
    refund_due_by: datetime | None = None
    refund_transaction_id: str | None = None
    refunded_at: datetime | None = None
    created_at: datetime


class AdminPayment(Payment):
    payer_id: str
    payer_name: str | None = None
    payer_phone: str | None = None
    doctor_name: str | None = None
    appointment_start: datetime | None = None
    appointment_status: str | None = None


class AdminPaymentPage(BaseModel):
    items: list[AdminPayment]
    total: int
    limit: int
    offset: int
