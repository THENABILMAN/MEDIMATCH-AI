"""Prescription photos: store one, copy its medicines, and find what the pharmacy sells.

The copy is saved as written. The matching runs again each time a prescription is opened, so prices
and stock are always current.
"""

import io
import logging
import re
import uuid
from functools import partial
from typing import Any

from fastapi import HTTPException, status
from PIL import Image, ImageOps
from postgrest import SyncPostgrestClient

from app.ai.llm import LLMUnavailableError
from app.ai.prescription import PrescriptionLine, PrescriptionReading, read_prescription
from app.core.parallel import together
from app.models.enums import UserRole
from app.schemas.pharmacy import PharmacyMedicine, PrescriptionRead, ReadLine
from app.schemas.profile import UserMeResponse
from app.services.audit_service import log_audit_event
from app.services.medicine_rules import choose, quantity_needed, tidy_form, written_form
from app.services.pharmacy_service import admin_client, first_pharmacy_id, pharmacy_id_of

logger = logging.getLogger(__name__)

BUCKET = "prescriptions"
URL_SECONDS = 300
# Enough to read handwriting. A phone photo is several times larger and reads no better
LONGEST_SIDE = 1600
MAX_PIXELS = 60_000_000
# Enough for every product of a common medicine: the pharmacy sells 200 with paracetamol in them
CANDIDATES = 300
# The database returns at most 1,000 rows a call
NAMES_A_CALL = 3

FORM_FIRST = re.compile(
    r"(tab(?:let)?|cap(?:sule)?|syp|syrup|inj(?:ection)?|susp(?:ension)?|supp(?:ository)?|drops?"
    r"|cream|oint(?:ment)?|gel)\b\.?\s*",
    re.IGNORECASE,
)
STRENGTH_LAST = re.compile(r"\s(\d[\d.,/+\s]*(?:mg|mcg|ml|gm|g|iu|%)?\S*)$", re.IGNORECASE)


def _not_found() -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Prescription not found")


def tidy_photo(content: bytes) -> bytes:
    """Turns a photo upright and makes it smaller. The copy has no location or camera details."""
    bad = HTTPException(
        status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
        detail="Please upload a photo as a JPEG, PNG or WebP file.",
    )
    try:
        with Image.open(io.BytesIO(content), formats=("JPEG", "PNG", "WEBP")) as opened:
            if opened.width * opened.height > MAX_PIXELS:
                raise bad
            photo = ImageOps.exif_transpose(opened).convert("RGB")
            photo.thumbnail((LONGEST_SIDE, LONGEST_SIDE))
            out = io.BytesIO()
            photo.save(out, "JPEG", quality=88)
            return out.getvalue()
    except (OSError, ValueError, SyntaxError, Image.DecompressionBombError) as e:
        raise bad from e


def enlarge(photo: bytes) -> bytes:
    """A small photo made as large as a phone's, for the reader only.

    Handwriting in a small photo is too few pixels for the model, which then returns blank names.
    """
    with Image.open(io.BytesIO(photo)) as small:
        scale = LONGEST_SIDE / max(small.size)
        if scale <= 1:
            return photo
        size = (max(1, round(small.width * scale)), max(1, round(small.height * scale)))
        out = io.BytesIO()
        small.resize(size, Image.Resampling.LANCZOS).save(out, "JPEG", quality=90)
        return out.getvalue()


def match_lines(pharmacy_id: str, lines: list[PrescriptionLine]) -> list[ReadLine]:
    """Finds the pharmacy's products for each line, and which one to recommend."""
    names = list(dict.fromkeys(line.name for line in lines))
    found: dict[str, list[dict[str, Any]]] = {name: [] for name in names}
    client = admin_client()

    def look_up(some: list[str]) -> Any:
        wanted = {"p_pharmacy_id": pharmacy_id, "p_names": some, "p_limit": CANDIDATES}
        return client.rpc("find_medicines", wanted).execute().data or []

    groups = [names[i : i + NAMES_A_CALL] for i in range(0, len(names), NAMES_A_CALL)]
    for rows in together(*(partial(look_up, group) for group in groups)):
        for row in rows:
            found[row["query"]].append(row)

    result = []
    for line in lines:
        choice = choose(line.name, line.strength, line.form, found[line.name], line.dose)
        # With nothing to recommend, the first option's form says nothing about what was written
        best_form = choice.options[0]["form"] if choice.suggestion else written_form(line.form)
        # "Jab" is shown as the tablet it was understood to be
        form = line.form if tidy_form(line.form) else written_form(line.form) or line.form
        result.append(
            ReadLine(
                **{**line.model_dump(), "form": form},
                match=choice.match,
                suggestion=choice.suggestion,
                options=[PharmacyMedicine.model_validate(o) for o in choice.options],
                quantity=quantity_needed(line.dose, line.duration, best_form),
            )
        )
    return result


def _response(row: dict[str, Any], pharmacy_id: str) -> PrescriptionRead:
    lines = [PrescriptionLine.model_validate(line) for line in row["lines"]]
    return PrescriptionRead(
        id=str(row["id"]),
        created_at=row["created_at"],
        was_read=row["was_read"],
        lines=match_lines(pharmacy_id, lines),
    )


def _read(photo: bytes) -> PrescriptionReading | None:
    try:
        return read_prescription(enlarge(photo))
    except LLMUnavailableError as e:
        logger.warning(f"Prescription not read: {e}")
        return None


def upload(patient_id: str, content: bytes, db: SyncPostgrestClient) -> PrescriptionRead:
    """Saves the photo and reads it.

    If the model is down the photo is kept, and the patient searches for the medicines instead.
    The pharmacy checks the photo either way.
    """
    pharmacy_id = first_pharmacy_id(db)
    photo = tidy_photo(content)
    reading = _read(photo)
    if reading and not reading.is_prescription:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="This doesn't look like a prescription. Take a clear photo of the whole page.",
        )

    client = admin_client()
    path = f"{patient_id}/{uuid.uuid4()}.jpg"
    try:
        client.storage.from_(BUCKET).upload(
            path=path, file=photo, file_options={"content-type": "image/jpeg"}
        )
    except Exception as e:
        logger.error(f"Prescription upload failed: {type(e).__name__}")
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Your photo could not be saved. Please try again.",
        ) from e
    try:
        row = (
            client.table("prescriptions")
            .insert(
                {
                    "patient_id": patient_id,
                    "file_path": path,
                    "was_read": bool(reading and reading.medicines),
                    "lines": [m.model_dump() for m in reading.medicines] if reading else [],
                }
            )
            .execute()
            .data[0]
        )
    except Exception:
        # A file nobody can find is removed rather than left behind
        client.storage.from_(BUCKET).remove([path])
        raise
    log_audit_event(
        actor_id=patient_id,
        action="PRESCRIPTION_UPLOADED",
        target_type="prescriptions",
        target_id=str(row["id"]),
        metadata={"lines_read": len(row["lines"])},
    )
    return _response(row, pharmacy_id)


def get(patient_id: str, prescription_id: str, db: SyncPostgrestClient) -> PrescriptionRead:
    rows, pharmacy_id = together(
        lambda: db.table("prescriptions").select("*").eq("id", prescription_id).execute().data,
        lambda: first_pharmacy_id(db),
    )
    if not rows or str(rows[0]["patient_id"]) != patient_id:
        raise _not_found()
    return _response(rows[0], pharmacy_id)


def record_line(medicine: dict[str, Any]) -> PrescriptionLine:
    """Doctors type "Tab. Napa 500 mg" in one box, so the form and strength are split off here."""
    text = " ".join(str(medicine.get("name") or "").split())
    form = FORM_FIRST.match(text)
    name = text[form.end() :] if form else text
    strength = STRENGTH_LAST.search(name)
    return PrescriptionLine(
        written=text,
        name=(name[: strength.start()] if strength else name).strip() or text,
        strength=strength.group(1).strip() if strength else "",
        form=form.group(1) if form else "",
        dose=str(medicine.get("frequency") or medicine.get("dose") or ""),
        duration=str(medicine.get("duration") or ""),
    )


def from_record(patient_id: str, record_id: str, db: SyncPostgrestClient) -> list[ReadLine]:
    """The medicines a MediMatch doctor sent this patient. These were typed, so nothing is read."""
    rows: Any = (
        db.table("medical_records")
        .select("patient_id, status, medicines")
        .eq("id", record_id)
        .execute()
        .data
    )
    if not rows or str(rows[0]["patient_id"]) != patient_id or rows[0]["status"] != "sent":
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Record not found")
    lines = [record_line(m) for m in rows[0]["medicines"] or []]
    return match_lines(first_pharmacy_id(db), lines)


def photo_link(user: UserMeResponse, prescription_id: str, db: SyncPostgrestClient) -> str:
    """A five minute link for the patient, or for a pharmacy with an order that includes it."""
    rows: Any = db.table("prescriptions").select("*").eq("id", prescription_id).execute().data
    if not rows:
        raise _not_found()
    client = admin_client()
    if user.role == UserRole.PHARMACY:
        ordered = (
            client.table("medicine_order_items")
            .select("id, medicine_orders!inner(pharmacy_id)")
            .eq("prescription_id", prescription_id)
            .eq("medicine_orders.pharmacy_id", pharmacy_id_of(user.id))
            .limit(1)
            .execute()
            .data
        )
        if not ordered:
            raise _not_found()
    elif str(rows[0]["patient_id"]) != user.id:
        raise _not_found()
    try:
        signed = client.storage.from_(BUCKET).create_signed_url(rows[0]["file_path"], URL_SECONDS)
        url = signed.get("signedURL") or signed.get("signedUrl")
    except Exception as e:
        logger.error(f"Could not sign prescription {prescription_id}: {type(e).__name__}")
        url = None
    if not url:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="The photo could not be opened. Please try again.",
        )
    return str(url)
