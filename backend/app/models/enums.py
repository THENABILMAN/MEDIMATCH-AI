from enum import Enum


class UserRole(str, Enum):
    PATIENT = "patient"
    DOCTOR = "doctor"
    # Runs a doctor's chamber day and chats with patients. Never sees medical records
    ASSISTANT = "assistant"
    # Packs and delivers medicine orders. Sees only the prescriptions in orders sent to it
    PHARMACY = "pharmacy"
    ADMIN = "admin"


class VerificationStatus(str, Enum):
    PENDING = "pending"
    APPROVED = "approved"
    REJECTED = "rejected"
    SUSPENDED = "suspended"


class BillingPlan(str, Enum):
    BOOKING_FEE = "booking_fee"
    SUBSCRIPTION = "subscription"


class ChargeKind(str, Enum):
    BOOKING_FEE = "booking_fee"
    SUBSCRIPTION = "subscription"


class ChargeStatus(str, Enum):
    OWED = "owed"
    PAID = "paid"
    WAIVED = "waived"


class AppointmentStatus(str, Enum):
    PENDING_PAYMENT = "pending_payment"
    BOOKED = "booked"
    CANCELLED = "cancelled"
    COMPLETED = "completed"
    # The patient did not come. The deposit is kept, because it held the serial
    NO_SHOW = "no_show"
