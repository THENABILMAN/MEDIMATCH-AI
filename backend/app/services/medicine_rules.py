"""Plain rules about medicines: tidy names, compare strengths, and how many a patient needs.

The model only copies what a prescription says. Everything decided from those words is decided
here, so it can be read, tested and corrected.
"""

import re
from dataclasses import dataclass
from difflib import SequenceMatcher
from typing import Any, Literal

# One tablet or capsule is one unit. Everything else is sold by the bottle, tube or pack
COUNTED_FORMS = {"Tablet", "Capsule", "Suppository", "Sachet"}

FORMS = [
    ("tablet", "Tablet"),
    ("caplet", "Tablet"),
    ("pill", "Tablet"),
    ("tab", "Tablet"),
    ("suppository", "Suppository"),
    ("supp", "Suppository"),
    ("paediatric drop", "Paediatric drops"),
    ("pediatric drop", "Paediatric drops"),
    ("ped. drop", "Paediatric drops"),
    ("eye/ear", "Eye and ear drops"),
    ("eye oint", "Eye ointment"),
    ("eye gel", "Eye gel"),
    ("eye drop", "Eye drops"),
    ("ophthalmic", "Eye drops"),
    ("ear drop", "Ear drops"),
    ("nasal spray", "Nasal spray"),
    ("nasal drop", "Nasal drops"),
    ("oral gel", "Oral gel"),
    ("oral paste", "Oral gel"),
    ("mouth wash", "Mouthwash"),
    ("inhaler", "Inhaler"),
    ("hfa", "Inhaler"),
    ("nebuli", "Nebuliser solution"),
    ("vaginal cream", "Vaginal cream"),
    ("insulin", "Insulin"),
    ("infusion", "IV infusion"),
    ("inj", "Injection"),
    ("vial", "Injection"),
    ("ampoul", "Injection"),
    ("pfs", "Injection"),
    ("powder for sus", "Suspension"),
    ("susp", "Suspension"),
    ("sachet", "Sachet"),
    ("saline", "Saline"),
    ("syrup", "Syrup"),
    ("syp", "Syrup"),
    ("elixir", "Syrup"),
    ("oral solution", "Syrup"),
    ("oral emulsion", "Syrup"),
    ("liquid", "Syrup"),
    ("ointment", "Ointment"),
    ("oint", "Ointment"),
    ("cream", "Cream"),
    ("lotion", "Lotion"),
    ("gel", "Gel"),
    ("solution", "Solution"),
    ("shampoo", "Shampoo"),
    ("powder", "Powder"),
    ("spray", "Spray"),
    ("patch", "Patch"),
    ("drop", "Drops"),
    ("cap", "Capsule"),
]


def tidy_form(text: str | None) -> str | None:
    """ "Tab.", "TABLET" and "Bexicap" become one name each. None when it isn't a medicine form."""
    cleaned = " ".join((text or "").lower().split())
    if cleaned == "bexic ap":
        return "Capsule"
    if cleaned == "softgels":
        return "Capsule"
    if cleaned.rstrip(".") in ("cm", "crm"):
        return "Cream"
    for start, name in FORMS:
        if start in cleaned:
            return name
    return None


def counted(form: str | None) -> bool:
    return form in COUNTED_FORMS


_AMOUNT = re.compile(r"(\d+(?:\.\d+)?)\s*(mcg|mg|ml|gm|g|iu|%)?", re.IGNORECASE)


def amounts(strength: str | None) -> list[tuple[float, str]]:
    """The numbers in a strength, in order, with grams turned into milligrams."""
    found = []
    for number, unit in _AMOUNT.findall(strength or ""):
        value, name = float(number), unit.lower()
        if name in ("g", "gm"):
            value, name = value * 1000, "mg"
        if value:
            found.append((value, name))
    return found


def same_strength(one: str | None, other: str | None) -> bool | None:
    """True or false, or None when either side doesn't give a strength."""
    left, right = amounts(one), amounts(other)
    if not left or not right:
        return None
    if len(left) != len(right):
        return False
    return all(
        a == b and (not unit_a or not unit_b or unit_a == unit_b)
        for (a, unit_a), (b, unit_b) in zip(left, right, strict=True)
    )


_SALTS = set(
    "bp usp inn ip hcl hydrochloride sodium potassium maleate besylate trihydrate dihydrate "
    "magnesium calcium fumarate tartrate sulphate sulfate".split()
)


# A shop's label rather than what is inside: a barcode, a form, or nothing but dots
_LABELS = set(
    "tab tablet cap capsule syrup syrp liquid liquigel injection suspension drop drops cream gel "
    "lotion ointment shampoo solution spray powder patch oil serum trimmer surgical food product "
    "products medicine medicated supplement inn transdermal oral".split()
)
# True of many different mixtures, so two products that share it are not the same medicine
_MIXTURE = re.compile(
    r"supp?l[ei]|herb|unani|ayur|multi|mineral|probiotic|^\W*(?:a-?z )?vitamins?\W*$|miscell"
)


def is_label(generic: str | None) -> bool:
    words = re.findall(r"[a-z]+", (generic or "").lower())
    return all(len(w) < 3 or w in _LABELS for w in words)


def generic_key(generic: str | None) -> str:
    """One spelling for a generic, so "Fexofenadine HCL" and its long form are the same.

    A name that is only a salt, such as calcium, keeps it. Empty when the name doesn't say what is
    inside, so nothing is ever offered as the same medicine because of it.
    """
    if is_label(generic) or _MIXTURE.search((generic or "").lower()):
        return ""
    parts = []
    for part in re.split(r"[+&,/]", (generic or "").lower()):
        words = re.findall(r"[a-z][a-z0-9-]*", part)
        kept = [w for w in words if w not in _SALTS] or words
        if kept:
            parts.append(" ".join(kept))
    return " + ".join(sorted(parts))


# ------------------------------------------------------------------------------
# How many to order
# ------------------------------------------------------------------------------

_BANGLA_DIGITS = str.maketrans("০১২৩৪৫৬৭৮৯", "0123456789")
_FRACTIONS = {"½": "0.5", "1/2": "0.5", "¼": "0.25", "1/4": "0.25"}
_PERIODS = [
    (r"(?:day|din|দিন)", 1),
    (r"(?:week|wk|soptaho|সপ্তাহ)", 7),
    (r"(?:month|mash|mas|মাস)", 30),
]
MAX_DAYS = 180
MAX_SUGGESTED = 200


def _plain(text: str | None) -> str:
    cleaned = (text or "").translate(_BANGLA_DIGITS).lower()
    for sign, number in _FRACTIONS.items():
        cleaned = cleaned.replace(sign, number)
    return cleaned


def doses_a_day(dose: str | None) -> float | None:
    """ "1+0+1" is two a day. Anything not written that way is left for the patient."""
    # A written zero is often read as the letter, as in 1+O+1
    text = re.sub(r"(?<![a-z0-9])o(?![a-z0-9])", "0", _plain(dose))
    match = re.search(r"\d+(?:\.\d+)?(?:\s*[+]\s*\d+(?:\.\d+)?){1,3}", text)
    if not match:
        return None
    parts = [float(p) for p in match.group().split("+")]
    # A misread digit, such as 1+7+1, must not turn into a large order
    if any(p > 3 for p in parts) or not sum(parts):
        return None
    return sum(parts)


def days_of(duration: str | None) -> int | None:
    text = _plain(duration)
    for period, length in _PERIODS:
        match = re.search(rf"(\d+)\s*{period}", text)
        if match:
            days = int(match.group(1)) * length
            return days if 0 < days <= MAX_DAYS else None
    return None


def quantity_needed(dose: str | None, duration: str | None, form: str | None) -> int | None:
    """Tablets for the whole course, one bottle or tube of anything else, or None if unclear."""
    if form and not counted(form):
        return 1
    a_day, days = doses_a_day(dose), days_of(duration)
    if a_day is None or days is None:
        return None
    needed = int(-(-a_day * days // 1))
    return needed if 1 <= needed <= MAX_SUGGESTED else None


# ------------------------------------------------------------------------------
# Matching a written name to what the pharmacy sells
# ------------------------------------------------------------------------------

Match = Literal["sure", "check", "none"]
WORTH_OFFERING = 0.6
# Misread handwriting is further off, so a strength that agrees makes up for some of it
WORTH_OFFERING_SAME_STRENGTH = 0.5
MAX_OPTIONS = 5


@dataclass
class Choice:
    match: Match
    options: list[dict[str, Any]]


def _letters(text: str | None) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).strip()


def _closeness(written: str, medicine: dict[str, Any]) -> float:
    name = SequenceMatcher(None, written, _letters(medicine["name"])).ratio()
    generic = SequenceMatcher(None, written, _letters(medicine.get("generic_name"))).ratio()
    return max(name, generic * 0.98)


def choose(
    name: str, strength: str | None, form: str | None, candidates: list[dict[str, Any]]
) -> Choice:
    """Orders the pharmacy's medicines by how well they fit one prescription line.

    "sure" needs the exact name, and a strength and form that agree. A close name is only ever
    offered for the patient to choose: lookalike names are different medicines.
    """
    written, wanted_form = _letters(name), tidy_form(form)
    if len(written) < 3:
        return Choice("none", [])

    ranked = []
    for medicine in candidates:
        close = _closeness(written, medicine)
        strength_fits = same_strength(strength, medicine.get("strength"))
        if close < (WORTH_OFFERING_SAME_STRENGTH if strength_fits else WORTH_OFFERING):
            continue
        form_fits = None if not wanted_form else medicine.get("form") == wanted_form
        ranked.append(
            (
                close
                + (0.2 if strength_fits else -0.1 if strength_fits is False else 0)
                + (0.1 if form_fits else -0.1 if form_fits is False else 0)
                + (0.02 if medicine["in_stock"] else 0),
                strength_fits,
                form_fits,
                medicine,
            )
        )
    if not ranked:
        return Choice("none", [])
    ranked.sort(key=lambda r: (-r[0], r[3]["price_bdt"]))

    _, strength_fits, form_fits, best = ranked[0]
    by_brand = _letters(best["name"]) == written
    rivals = [
        r for r in ranked[1:] if r[0] >= ranked[0][0] - 0.02 and _letters(r[3]["name"]) == written
    ]
    sure = (
        by_brand
        and strength_fits is not False
        and form_fits is not False
        # A written strength the pharmacy's list cannot confirm is for the patient to check
        and (strength_fits or not amounts(strength))
        # With no strength or form written, two packs of one brand are a question, not an answer
        and not (rivals and (strength_fits is None or form_fits is None))
    )
    return Choice("sure" if sure else "check", [r[3] for r in ranked[:MAX_OPTIONS]])
