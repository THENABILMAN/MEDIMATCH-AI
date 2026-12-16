"""Copies the medicines from a prescription photo. It never suggests, corrects or adds one.

The photo stays on this machine: the model runs locally. What the copy means, such as which product
it is and how many are needed, is decided by the plain rules in medicine_rules.
"""

import logging

from pydantic import BaseModel, Field

from app.ai.llm import get_llm_client

logger = logging.getLogger(__name__)

MAX_LINES = 20

# No example timings here: with hard handwriting the model copies an example as if it were written
PROMPT = """Copy the medicines on this prescription exactly as written, one entry per medicine, \
from top to bottom.
Doctors in Bangladesh write each one as a form, a brand name and a strength, with the timing under \
it and the number of days after an arrow. Timing and days are often in Bangla.
written: the whole medicine line.
name: the brand or generic name only.
strength: the number after the name, with its unit if there is one.
form: the short form before the name.
dose: the timing written for this medicine, with its plus signs.
duration: how long, as written.
Handwriting is hard to read: give the closest letters you can see for a name, and never leave a \
name empty.
Use an empty string for a dose or duration you cannot read. Never guess, correct or add a medicine.
Leave out tests, advice, and the names of people, hospitals and places.
If this is not a prescription, set is_prescription to false and return no medicines."""


class PrescriptionLine(BaseModel):
    """One medicine as the prescription words it."""

    written: str
    name: str
    strength: str
    form: str
    dose: str
    duration: str


class PrescriptionReading(BaseModel):
    is_prescription: bool
    medicines: list[PrescriptionLine] = Field(default_factory=list)


def _tidy(text: str, limit: int) -> str:
    return " ".join(text.split())[:limit]


def read_prescription(image: bytes) -> PrescriptionReading:
    """Raises LLMUnavailableError when the model cannot answer."""
    reading = get_llm_client().read_image(image, PROMPT, PrescriptionReading)
    lines: list[PrescriptionLine] = []
    for line in reading.medicines:
        tidy = PrescriptionLine(
            written=_tidy(line.written, 200),
            name=_tidy(line.name, 100),
            strength=_tidy(line.strength, 50),
            form=_tidy(line.form, 50),
            dose=_tidy(line.dose, 100),
            duration=_tidy(line.duration, 100),
        )
        # A model that loses its place repeats the same line
        if tidy.name and tidy not in lines:
            lines.append(tidy)
    if reading.is_prescription and not lines:
        logger.warning(f"No medicine name was read: {len(reading.medicines)} blank lines")
    return PrescriptionReading(
        is_prescription=reading.is_prescription or bool(lines), medicines=lines[:MAX_LINES]
    )
