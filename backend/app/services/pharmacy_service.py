"""A pharmacy's own details, medicines and staff.

Staff are invited by Gmail, like chamber assistants: the invite is claimed at the next sign in, and
an account that already has patient history cannot be used, so the two are never mixed.
"""

from datetime import UTC, datetime
from typing import Any

from fastapi import HTTPException, status
from postgrest import APIError, SyncPostgrestClient
from postgrest.types import CountMethod

from app.core.cache import forgets_profiles
from app.core.parallel import together
from app.core.supabase import contains_pattern, get_supabase_admin_client, search_words
from app.models.enums import UserRole
from app.schemas.chamber import ClaimResult
from app.schemas.pharmacy import (
    AdminPharmacy,
    MedicinePage,
    MedicineUpdate,
    Pharmacy,
    PharmacyMedicine,
    PharmacyUpdate,
    StaffRow,
)
from app.schemas.profile import UserMeResponse
from app.services.assistant_service import has_patient_history
from app.services.audit_service import log_audit_event
from app.services.medicine_rules import generic_key, same_strength

MEDICINE_FIELDS = "id, name, generic_name, strength, form, manufacturer, price_bdt, in_stock"
PHARMACY_FIELDS = (
    "id, name, address, phone, is_open, delivery_fee_bdt, delivery_fee_outside_bdt, payment_number"
)
SEARCH_RESULTS = 20
MAX_ALTERNATIVES = 12


def admin_client() -> Any:
    client = get_supabase_admin_client()
    if not client:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="Database service unavailable"
        )
    return client


# ------------------------------------------------------------------------------
# What patients see
# ------------------------------------------------------------------------------


def list_pharmacies(db: SyncPostgrestClient) -> list[Pharmacy]:
    rows = db.table("pharmacies").select(PHARMACY_FIELDS).order("created_at").execute().data or []
    return [Pharmacy.model_validate(r) for r in rows]


def first_pharmacy_id(db: SyncPostgrestClient) -> str:
    """The pharmacy prescriptions are matched against: the first one that is taking orders."""
    pharmacies = list_pharmacies(db)
    if not pharmacies:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="No pharmacy has joined yet"
        )
    return next((p.id for p in pharmacies if p.is_open), pharmacies[0].id)


def _matching(query: Any, search: str | None) -> Any:
    """Every word must appear in the brand, the generic or the strength."""
    for word in search_words(search):
        pattern = contains_pattern(word)
        query = query.or_(
            f"name.ilike.{pattern},generic_name.ilike.{pattern},strength.ilike.{pattern}"
        )
    return query


def search_medicines(db: SyncPostgrestClient, search: str) -> list[PharmacyMedicine]:
    if not search_words(search):
        return []
    query = (
        db.table("pharmacy_medicines")
        .select(MEDICINE_FIELDS)
        .eq("pharmacy_id", first_pharmacy_id(db))
    )
    rows = (
        _matching(query, search)
        .order("in_stock", desc=True)
        .order("name")
        .order("price_bdt")
        .limit(SEARCH_RESULTS * 10)
        .execute()
        .data
        or []
    )
    # Someone typing "napa" wants Napa before a medicine that only contains those letters
    start = search.strip().lower()
    rows.sort(key=lambda r: (not r["name"].lower().startswith(start), not r["in_stock"]))
    return [PharmacyMedicine.model_validate(r) for r in rows[:SEARCH_RESULTS]]


def alternatives(db: SyncPostgrestClient, medicine_id: str) -> list[PharmacyMedicine]:
    """Other brands in stock with the same generic, strength and form, cheapest first."""
    found: Any = db.table("pharmacy_medicines").select("*").eq("id", medicine_id).execute().data
    if not found:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Medicine not found")
    medicine: dict[str, Any] = found[0]
    key = generic_key(medicine.get("generic_name"))
    words = search_words(key)
    if not words or not medicine.get("form"):
        return []
    rows: Any = (
        db.table("pharmacy_medicines")
        .select(MEDICINE_FIELDS)
        .eq("pharmacy_id", medicine["pharmacy_id"])
        .eq("form", medicine["form"])
        .eq("in_stock", True)
        .neq("id", medicine_id)
        .ilike("generic_name", contains_pattern(words[0]))
        .order("price_bdt")
        .limit(300)
        .execute()
        .data
        or []
    )
    same = [
        r
        for r in rows
        if generic_key(r.get("generic_name")) == key
        and same_strength(r.get("strength"), medicine.get("strength"))
    ]
    return [PharmacyMedicine.model_validate(r) for r in same[:MAX_ALTERNATIVES]]


# ------------------------------------------------------------------------------
# The pharmacy's own side
# ------------------------------------------------------------------------------


def pharmacy_id_of(user_id: str) -> str:
    rows = (
        admin_client()
        .table("pharmacy_staff")
        .select("pharmacy_id")
        .eq("user_id", user_id)
        .eq("status", "active")
        .execute()
        .data
    )
    if not rows:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is no longer linked to a pharmacy",
        )
    return str(rows[0]["pharmacy_id"])


def my_pharmacy(user_id: str) -> Pharmacy:
    rows = (
        admin_client()
        .table("pharmacies")
        .select(PHARMACY_FIELDS)
        .eq("id", pharmacy_id_of(user_id))
        .execute()
        .data
    )
    return Pharmacy.model_validate(rows[0])


def update_pharmacy(user_id: str, payload: PharmacyUpdate) -> Pharmacy:
    pharmacy_id = pharmacy_id_of(user_id)
    changes = {
        "is_open": payload.is_open,
        "delivery_fee_bdt": payload.delivery_fee_bdt,
        "delivery_fee_outside_bdt": payload.delivery_fee_outside_bdt,
        "address": payload.address or None,
        "phone": payload.phone or None,
        "payment_number": payload.payment_number or None,
    }
    rows = admin_client().table("pharmacies").update(changes).eq("id", pharmacy_id).execute().data
    log_audit_event(
        actor_id=user_id,
        action="PHARMACY_UPDATED",
        target_type="pharmacies",
        target_id=pharmacy_id,
        metadata={k: changes[k] for k in changes if k == "is_open" or k.startswith("delivery")},
    )
    return Pharmacy.model_validate(rows[0])


def list_medicines(user_id: str, search: str | None, limit: int, offset: int) -> MedicinePage:
    query = (
        admin_client()
        .table("pharmacy_medicines")
        .select(MEDICINE_FIELDS, count=CountMethod.exact)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
    )
    res = (
        _matching(query, search)
        .order("name")
        .order("strength")
        .order("id")
        .range(offset, offset + limit - 1)
        .execute()
    )
    return MedicinePage(
        items=[PharmacyMedicine.model_validate(r) for r in res.data or []],
        total=res.count or 0,
        limit=limit,
        offset=offset,
    )


def update_medicine(user_id: str, medicine_id: str, payload: MedicineUpdate) -> PharmacyMedicine:
    rows = (
        admin_client()
        .table("pharmacy_medicines")
        .update({"price_bdt": round(payload.price_bdt, 2), "in_stock": payload.in_stock})
        .eq("id", medicine_id)
        .eq("pharmacy_id", pharmacy_id_of(user_id))
        .execute()
        .data
    )
    if not rows:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Medicine not found")
    return PharmacyMedicine.model_validate(rows[0])


# ------------------------------------------------------------------------------
# Staff, invited by an admin
# ------------------------------------------------------------------------------


def admin_pharmacies() -> list[AdminPharmacy]:
    client = admin_client()
    pharmacies, staff = together(
        lambda: (
            client.table("pharmacies")
            .select(f"{PHARMACY_FIELDS}, pharmacy_medicines(count)")
            .order("created_at")
            .execute()
            .data
            or []
        ),
        lambda: (
            client.table("pharmacy_staff")
            .select("*, profiles(full_name)")
            .order("invited_at")
            .execute()
            .data
            or []
        ),
    )
    return [
        AdminPharmacy(
            **{k: v for k, v in p.items() if k != "pharmacy_medicines"},
            medicine_count=p["pharmacy_medicines"][0]["count"] if p["pharmacy_medicines"] else 0,
            staff=[
                StaffRow(**{**s, "full_name": (s.get("profiles") or {}).get("full_name")})
                for s in staff
                if s["pharmacy_id"] == p["id"]
            ],
        )
        for p in pharmacies
    ]


def invite_staff(admin_id: str, pharmacy_id: str, email: str) -> list[AdminPharmacy]:
    client = admin_client()
    existing = client.rpc("user_id_by_email", {"p_email": email}).execute().data
    if existing:
        role = client.table("profiles").select("role").eq("id", existing).execute().data
        if (role and role[0]["role"] not in ("patient", "pharmacy")) or has_patient_history(
            client, str(existing)
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This email already has another kind of account. Use a different Gmail.",
            )
    try:
        client.table("pharmacy_staff").insert(
            {"pharmacy_id": pharmacy_id, "email": email}
        ).execute()
    except APIError as e:
        if e.code == "23505":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT, detail="This email is already invited"
            ) from e
        if e.code == "23503":
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Pharmacy not found"
            ) from e
        raise
    log_audit_event(
        actor_id=admin_id,
        action="PHARMACY_STAFF_INVITED",
        target_type="pharmacies",
        target_id=pharmacy_id,
    )
    return admin_pharmacies()


def remove_staff(admin_id: str, staff_id: str) -> list[AdminPharmacy]:
    removed = admin_client().table("pharmacy_staff").delete().eq("id", staff_id).execute().data
    if not removed:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Staff not found")
    log_audit_event(
        actor_id=admin_id,
        action="PHARMACY_STAFF_REMOVED",
        target_type="pharmacies",
        target_id=str(removed[0]["pharmacy_id"]),
    )
    return admin_pharmacies()


@forgets_profiles
def claim(user: UserMeResponse) -> ClaimResult:
    """Links an invite for this account's email. Called after every sign in, so it is cheap."""
    unchanged = ClaimResult(role=user.role.value, linked=0)
    if not user.email or user.role not in (UserRole.PATIENT, UserRole.PHARMACY):
        return unchanged
    client = admin_client()
    invites = (
        client.table("pharmacy_staff")
        .select("id, pharmacy_id")
        .eq("email", user.email.lower())
        .eq("status", "invited")
        .execute()
        .data
    )
    if not invites:
        return unchanged

    if user.role == UserRole.PATIENT:
        if has_patient_history(client, user.id):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This Gmail already has a patient account, so it can't run a pharmacy. "
                "Ask the admin to invite another Gmail.",
            )
        client.table("profiles").update({"role": UserRole.PHARMACY.value}).eq("id", user.id).eq(
            "role", UserRole.PATIENT.value
        ).execute()
    client.table("pharmacy_staff").update(
        {"user_id": user.id, "status": "active", "joined_at": datetime.now(UTC).isoformat()}
    ).eq("id", invites[0]["id"]).execute()
    log_audit_event(
        actor_id=user.id,
        action="PHARMACY_STAFF_JOINED",
        target_type="pharmacies",
        target_id=str(invites[0]["pharmacy_id"]),
    )
    return ClaimResult(role=UserRole.PHARMACY.value, linked=1)
