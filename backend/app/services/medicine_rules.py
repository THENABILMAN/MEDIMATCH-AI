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


# Forms doctors write in front of a name, close enough to be misread as each other's neighbours
_SHORT_FORMS = {"tab": "Tablet", "cap": "Capsule", "syp": "Syrup"}


def written_form(text: str | None) -> str | None:
    """The form on a prescription, allowing one misread letter, such as "Jab" for "Tab"."""
    known = tidy_form(text)
    if known:
        return known
    read = (text or "").lower().strip(" .")
    near = [
        name
        for short, name in _SHORT_FORMS.items()
        if len(read) == 3 and sum(a != b for a, b in zip(read, short, strict=True)) == 1
    ]
    return near[0] if len(near) == 1 else None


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
# A name this close, with nothing else nearly as close, is worth pointing at
CLOSE_ENOUGH = 0.75
CLEAR_LEAD = 0.05

# Why the first option is recommended. "exact" is the written product, "same" is the written
# medicine under its cheapest brand, "closest" is the nearest name and needs checking
Suggestion = Literal["exact", "same", "closest"]


@dataclass
class Choice:
    match: Match
    options: list[dict[str, Any]]
    # About options[0]. None when no option is clearly better than the rest
    suggestion: Suggestion | None = None


@dataclass
class _Ranked:
    score: float
    close: float
    strength_fits: bool | None
    form_fits: bool | None
    medicine: dict[str, Any]


def _letters(text: str | None) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).strip()


def _closeness(written: str, key: str, medicine: dict[str, Any]) -> float:
    """How alike the names are. Labels such as "BP" don't make the same medicine look further off."""
    name = SequenceMatcher(None, written, _letters(medicine["name"])).ratio()
    generic = SequenceMatcher(None, written, _letters(medicine.get("generic_name"))).ratio()
    if key and generic_key(medicine.get("generic_name")) == key:
        generic = 1.0
    return max(name, generic * 0.98)


_PACK_SIZE = re.compile(r"\s*[\d.]+\s*(?:ml|gm|g)\s*", re.IGNORECASE)


def _is_pack_size(medicine: dict[str, Any]) -> bool:
    """The list gives a tube or bottle its size, such as 10 gm, where the strength would go."""
    size = _PACK_SIZE.fullmatch(medicine.get("strength") or "")
    return bool(size) and not counted(medicine.get("form"))


def _identity(medicine: dict[str, Any]) -> tuple[str, str, str]:
    """What a medicine is, whatever its brand. The size of a bottle or tube is not part of it."""
    strength = "" if _is_pack_size(medicine) else medicine.get("strength")
    inside = generic_key(medicine.get("generic_name")) or str(medicine["id"])
    # The list often leaves the unit out, so "500" and "500 mg" are the same
    return inside, str([number for number, _ in amounts(strength)]), medicine.get("form") or ""


def _agrees(wanted_form: str | None, r: _Ranked) -> bool:
    """Nothing written rules it out. Tablets and capsules are often written for each other."""
    return r.strength_fits is not False and (
        r.form_fits is not False or {wanted_form, r.medicine.get("form")} == {"Tablet", "Capsule"}
    )


def _suggest(
    name: str, wanted_form: str | None, taken_by_count: bool, ranked: list[_Ranked]
) -> tuple[Suggestion, _Ranked] | None:
    """The one option to point the patient at, or None when pointing would be a guess."""
    key = generic_key(name)
    same = [
        r
        for r in ranked
        if key
        and generic_key(r.medicine.get("generic_name")) == key
        and r.strength_fits
        and (
            r.form_fits
            or (wanted_form is None and taken_by_count)
            and r.medicine.get("form") in ("Tablet", "Capsule")
        )
        and r.medicine["in_stock"]
    ]
    if same:
        return "same", min(same, key=lambda r: (r.medicine["price_bdt"], r.medicine["name"]))

    near_top = (r for r in ranked if r.score >= ranked[0].score - CLEAR_LEAD)
    best = next((r for r in near_top if _agrees(wanted_form, r)), None)
    if best is None or best.close < CLOSE_ENOUGH or not best.medicine["in_stock"]:
        return None
    rivals = [r for r in ranked if r.score >= best.score - CLEAR_LEAD and _agrees(wanted_form, r)]
    if _letters(best.medicine["name"]) == _letters(name):
        # The written brand itself. Only its own other packs can make it unclear
        rivals = [r for r in rivals if _letters(r.medicine["name"]) == _letters(name)]
    if any(_identity(r.medicine) != _identity(best.medicine) for r in rivals):
        return None
    return "closest", best


def choose(
    name: str,
    strength: str | None,
    form: str | None,
    candidates: list[dict[str, Any]],
    dose: str | None = None,
) -> Choice:
    """Orders the pharmacy's medicines by how well they fit one prescription line.

    "sure" needs the exact name, and a strength and form that agree. A close name is only ever
    offered for the patient to choose: lookalike names are different medicines.
    """
    written, wanted_form = _letters(name), written_form(form)
    if len(written) < 3:
        return Choice("none", [])
    # With no form to go by, 1+0+1 still says it is taken by the tablet or capsule
    taken_by_count = wanted_form is None and doses_a_day(dose) is not None

    key, pack_written = generic_key(name), bool(_PACK_SIZE.fullmatch(strength or ""))
    ranked = []
    for medicine in candidates:
        close = _closeness(written, key, medicine)
        strength_fits = same_strength(strength, medicine.get("strength"))
        if close >= CLOSE_ENOUGH and not pack_written and _is_pack_size(medicine):
            # A written 1% says nothing about a 10 gm tube
            strength_fits = None
        if close < (WORTH_OFFERING_SAME_STRENGTH if strength_fits else WORTH_OFFERING):
            continue
        form_fits = None if not wanted_form else medicine.get("form") == wanted_form
        likely_form = taken_by_count and medicine.get("form") in ("Tablet", "Capsule")
        score = (
            close
            + (0.2 if strength_fits else -0.1 if strength_fits is False else 0)
            + (0.1 if form_fits or likely_form else -0.1 if form_fits is False else 0)
            + (0.02 if medicine["in_stock"] else 0)
        )
        ranked.append(_Ranked(score, close, strength_fits, form_fits, medicine))
    if not ranked:
        return Choice("none", [])
    ranked.sort(key=lambda r: (-r.score, r.medicine["price_bdt"]))

    best = ranked[0]
    by_brand = _letters(best.medicine["name"]) == written
    rivals = [
        r
        for r in ranked[1:]
        if r.score >= best.score - 0.02 and _letters(r.medicine["name"]) == written
    ]
    sure = (
        by_brand
        and best.strength_fits is not False
        and best.form_fits is not False
        # A written strength the pharmacy's list cannot confirm is for the patient to check
        and (best.strength_fits or not amounts(strength))
        # With no strength or form written, two packs of one brand are a question, not an answer
        and not (rivals and (best.strength_fits is None or best.form_fits is None))
    )
    if sure:
        options = [r.medicine for r in ranked[:MAX_OPTIONS]]
        return Choice("sure", options, "exact" if best.medicine["in_stock"] else None)

    found = _suggest(name, wanted_form, taken_by_count, ranked)
    if found:
        ranked.remove(found[1])
        ranked.insert(0, found[1])
    options = [r.medicine for r in ranked[:MAX_OPTIONS]]
    return Choice("check", options, found[0] if found else None)
