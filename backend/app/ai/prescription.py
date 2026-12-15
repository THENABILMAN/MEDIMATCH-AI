"""Copies the medicines from a prescription photo. It never suggests, corrects or adds one.

The photo stays on this machine: the model runs locally. What the copy means, such as which product
it is and how many are needed, is decided by the plain rules in medicine_rules.
"""

from pydantic import BaseModel, Field

from app.ai.llm import get_llm_client

MAX_LINES = 20

PROMPT = """Copy the medicines on this prescription exactly as written, one entry per medicine, in order.
written: the whole medicine line.
name: the brand or generic name only.
strength: such as 500mg.
form: such as Tab, Cap, Syp.
dose: the timing written for it, such as 1+0+1 or 2 tsf 3 times.
duration: how long, as written, such as 5 days or 1 month.
Use an empty string for anything not written. Never guess, correct or add a medicine.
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
    return PrescriptionReading(
        is_prescription=reading.is_prescription or bool(lines), medicines=lines[:MAX_LINES]
    )
