"""The plain rules that turn a copied prescription line into a product and a quantity."""

import io
import sys
from pathlib import Path

import pytest
from fastapi import HTTPException
from PIL import Image

from app.ai import prescription
from app.ai.llm import LLMClient, set_llm_client
from app.ai.prescription import PrescriptionLine, PrescriptionReading
from app.schemas.pharmacy import OrderRefund, bd_phone
from app.services.medicine_rules import (
    choose,
    days_of,
    doses_a_day,
    generic_key,
    quantity_needed,
    same_strength,
    tidy_form,
    written_form,
)
from app.services.prescription_service import enlarge, record_line, tidy_photo

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from import_pharmacy import to_medicine  # noqa: E402


def medicine(name, strength="20 mg", form="Capsule", generic="Omeprazole", price=6.0, stock=True):
    return {
        "id": f"{name}-{strength}-{form}",
        "name": name,
        "generic_name": generic,
        "strength": strength,
        "form": form,
        "price_bdt": price,
        "in_stock": stock,
    }


@pytest.mark.parametrize(
    ("dose", "duration", "form", "expected"),
    [
        ("1+0+1", "14 days", "Capsule", 28),
        ("1 + 1 + 1", "5 days after meal", "Tablet", 15),
        ("0+0+1", "1 month", "Tablet", 30),
        ("½+0+½", "10 days", "Tablet", 10),
        ("1+0+0", "2 weeks", "Tablet", 14),
        ("১+০+১", "৭ দিন", "Tablet", 14),
        # The reader often takes a written zero for the letter
        ("1+O+1", "14 days", "Capsule", 28),
        # A bottle or a tube covers the course, whatever the dose says
        ("2 tsf 3 times", "7 days", "Syrup", 1),
        # Anything unclear is left for the patient
        ("1+0+1", "", "Tablet", None),
        ("when needed", "5 days", "Tablet", None),
        ("", "5 days", "Tablet", None),
        # Misread digits never become a large order
        ("1+7+1", "5 days", "Tablet", None),
        ("1+0+1", "900 days", "Tablet", None),
        ("0+0+0", "5 days", "Tablet", None),
    ],
)
def test_quantity_for_the_course(dose, duration, form, expected):
    assert quantity_needed(dose, duration, form) == expected


def test_doses_and_days_on_their_own():
    assert doses_a_day("1+1+1+1") == 4
    assert days_of("for 3 months") == 90
    assert days_of("continue") is None


@pytest.mark.parametrize(
    ("one", "other", "expected"),
    [
        ("500mg", "500 MG", True),
        ("500", "500 mg", True),
        ("1 gm", "1000 mg", True),
        ("0.50 mg", "0.5mg", True),
        ("20mg", "40 mg", False),
        ("5 mg", "5 ml", False),
        ("2+125 mg", "2 mg", False),
        ("", "20 mg", None),
    ],
)
def test_strengths(one, other, expected):
    assert same_strength(one, other) is expected


def test_forms_have_one_name():
    assert [tidy_form(f) for f in ("Tab.", "TABLET", "Caplet")] == ["Tablet"] * 3
    assert [tidy_form(f) for f in ("Cap", "BEXICAP", "Softgels")] == ["Capsule"] * 3
    assert tidy_form("Syp.") == "Syrup"
    assert tidy_form("Cm.") == "Cream"
    assert tidy_form("Eye Drop") == "Eye drops"
    assert tidy_form("") is None


def test_generics_ignore_the_salt():
    assert generic_key("FEXOFENADINE HCL") == generic_key("Fexofenadine hydrochloride")
    assert generic_key("Paracetamol BP") == "paracetamol"
    assert generic_key("Tramadol + Paracetamol") == generic_key("PARACETAMOL+TRAMADOL")
    assert generic_key("Calcium") == "calcium"
    assert generic_key("Paracetamol") != generic_key("Paracetamol + caffeine")


def test_an_exact_brand_strength_and_form_is_sure():
    found = choose(
        "Seclo", "20mg", "Cap", [medicine("Seclo", "40 mg"), medicine("Seclo"), medicine("Seclor")]
    )
    assert found.match == "sure"
    assert found.options[0]["strength"] == "20 mg"


def test_a_lookalike_name_is_never_chosen_for_the_patient():
    assert choose("Seca", "20mg", "Cap", [medicine("Seclo")]).match == "check"
    assert choose("Losec", "20mg", "Cap", [medicine("Losectil")]).match == "check"


def test_misread_handwriting_is_offered_when_the_strength_agrees():
    artica = [medicine("Artica", "25 mg", "Tablet", "Hydroxyzine")]
    found = choose("Arhiz", "25", "Tab", artica)
    assert (found.match, found.options) == ("check", artica)
    assert choose("Arhiz", "10", "Tab", artica).options == []


def paracetamol(name, price, **changes):
    return medicine(name, "500 mg", "Tablet", "PARACETAMOL BP", price) | changes


def test_a_misread_form_is_understood():
    assert [written_form(f) for f in ("Jab", "Caf.", "Syp")] == ["Tablet", "Capsule", "Syrup"]
    # One letter from both a tablet and a capsule
    assert [written_form(f) for f in ("Tap", "R:", "", "Inj")] == [None, None, None, "Injection"]


@pytest.mark.parametrize("form", ["Tab", "Jab", ""])
def test_the_cheapest_brand_of_a_written_generic_is_recommended(form):
    shop = [
        medicine("Napa", "500 mg", "Suppository", "Paracetamol", 0.5),
        paracetamol("Ace", 1.5),
        paracetamol("Cheap", 1.0, in_stock=False),
        paracetamol("Fast", 1.2, strength="500"),
        paracetamol("Mixed", 1.1, generic_name="Paracetamol + Caffeine"),
        paracetamol("Weak", 0.9, strength="250 mg"),
    ]
    found = choose("Paracetamol", "500 mg", form, shop, "1+1+1")
    # Recommended, but still the patient's choice
    assert (found.match, found.suggestion) == ("check", "same")
    assert found.options[0]["name"] == "Fast"


def test_one_clearly_closest_name_is_pointed_out():
    cosec = [medicine("Cosec"), medicine("Cosec", "40 mg"), medicine("Cortan", form="Tablet")]
    found = choose("Cotec", "20", "R:", cosec)
    assert (found.match, found.suggestion, found.options[0]) == ("check", "closest", cosec[0])


def test_the_written_brand_beats_other_names_and_packs():
    extra = medicine("Napa Extra", None, "Tablet", "Paracetamol + Caffeine")
    found = choose("Napa Extra", "500mg", "Tab", [medicine("Napexa", "500 mg", "Tablet"), extra])
    assert (found.suggestion, found.options[0]) == ("closest", extra)
    zimax = [medicine("Zimax", "500 mg", f, "Azithromycin") for f in ("IV infusion", "Tablet")]
    found = choose("Zimax", "500mg", "Cap", zimax)
    assert (found.suggestion, found.options[0]) == ("closest", zimax[1])


@pytest.mark.parametrize(
    ("name", "strength", "shop"),
    [
        # Two different medicines, equally close
        ("Losec", "20", [medicine("Losic"), medicine("Losac", generic="Losartan")]),
        # Too far off to point at
        ("Ithfin", "100", [medicine("Zolfin", "100 mg", generic="Sertraline")]),
        # The right name in the wrong strength, or a strength nobody wrote
        ("Seclo", "20mg", [medicine("Seclo", "40 mg")]),
        ("Seclo", "", [medicine("Seclo"), medicine("Seclo", "40 mg")]),
        ("Cosex", "20mg", [medicine("Cosec", stock=False)]),
    ],
)
def test_nothing_is_recommended_when_it_would_be_a_guess(name, strength, shop):
    found = choose(name, strength, "Cap", shop)
    assert found.options
    assert found.suggestion is None


def test_a_tube_size_is_not_a_strength():
    tube = medicine("Clotrim", "10 gm", "Cream", "Clotrimazole")
    found = choose("Clotrimazole", "1%", "Cream", [tube])
    assert (found.match, found.suggestion) == ("check", "closest")


def test_the_wrong_strength_or_form_is_only_offered():
    assert choose("Seclo", "20mg", "Cap", [medicine("Seclo", "40 mg")]).match == "check"
    assert choose("Seclo", "20mg", "Tab", [medicine("Seclo")]).match == "check"


def test_a_written_strength_must_be_confirmed_by_the_list():
    extra = {"name": "Napa Extra", "strength": None, "form": "Tablet", "price_bdt": 2.5}
    extra |= {"generic_name": "Paracetamol", "in_stock": True}
    assert choose("Napa Extra", "500mg", "Tab", [extra]).match == "check"
    assert choose("Napa Extra", None, "Tab", [extra]).match == "sure"


def test_a_generic_name_is_offered_not_chosen():
    found = choose("Omeprazole", "20mg", "Cap", [medicine("Seclo"), medicine("Losectil", price=5)])
    assert found.match == "check"
    assert len(found.options) == 2


def test_a_brand_sold_in_two_strengths_with_none_written_is_a_question():
    packs = [medicine("Seclo", "20 mg"), medicine("Seclo", "40 mg")]
    assert choose("Seclo", "", "Cap", packs).match == "check"
    assert choose("Seclo", "", "Cap", packs[:1]).match == "sure"


def test_nothing_close_offers_nothing():
    assert choose("Warfarin", "5mg", "Tab", [medicine("Seclo")]).options == []
    assert choose("x", "", "", [medicine("Seclo")]).match == "none"


# ------------------------------------------------------------------------------
# The shop's list
# ------------------------------------------------------------------------------


def shop_row(**changes):
    return {
        "source_id": "1",
        "name": "NAPA EXTRA",
        "generic_name": "PARACETAMOL + CAFFEINE",
        "strength": "500 MG",
        "form": "Tab",
        "manufacturer": "BEXIMCO PHARMACEUTICALS LTD",
        "price_bdt": 2.5,
        "in_stock": True,
    } | changes


def test_shop_rows_are_tidied():
    row = to_medicine(shop_row())
    assert (row["name"], row["form"], row["strength"]) == ("Napa Extra", "Tablet", "500 mg")
    moved = to_medicine(shop_row(name="SECLO 40MG", strength=None, form="Injection IV"))
    assert (moved["name"], moved["strength"]) == ("Seclo", "40 mg")
    assert to_medicine(shop_row(strength="0MG"))["strength"] is None


@pytest.mark.parametrize(
    "changes",
    [{"form": "Toiletries"}, {"form": "FOOD"}, {"form": "SOAP"}, {"price_bdt": 0}, {"name": ""}],
)
def test_only_priced_medicines_are_kept(changes):
    assert to_medicine(shop_row(**changes)) is None


@pytest.mark.parametrize(
    "form, generic, kept",
    [
        ("Cream", "BEAUTY CREAM", False),
        ("Cream", "CREAM.", False),
        ("ICE-CREAM", "FOOD", False),
        ("Lotion", "", False),
        ("CREAM (TOILETIES)", "SKIN CARE", False),
        ("Cream", "CLOTRIMAZOLE", True),
        ("SHAMPOO", "KETOCONAZOLE 2% SHAMPOO", True),
        ("SHAMPOO", "ANTI DANDRUFF SHAMPOO", False),
    ],
)
def test_cosmetics_are_left_out(form, generic, kept):
    assert (to_medicine(shop_row(form=form, generic_name=generic)) is not None) is kept


@pytest.mark.parametrize(
    "label", ["120910083601001", "CAPSULE", ".", "FOOD SUPPLEMET", "HERBAL", "MULTIVITAMIN", None]
)
def test_a_shop_label_never_makes_two_medicines_the_same(label):
    assert generic_key(label) == ""


# ------------------------------------------------------------------------------
# Photos, records and the reader
# ------------------------------------------------------------------------------


def photo(size=(3000, 2000), kind="JPEG", **options) -> bytes:
    out = io.BytesIO()
    Image.new("RGB", size, "white").save(out, kind, **options)
    return out.getvalue()


def test_photos_are_turned_upright_shrunk_and_stripped():
    exif = Image.Exif()
    exif[0x0112] = 6  # Taken with the phone on its side
    exif[0x010F] = "Phone maker"
    with Image.open(io.BytesIO(tidy_photo(photo(exif=exif)))) as tidy:
        assert tidy.size == (1067, 1600)
        assert not dict(tidy.getexif())


def test_only_small_photos_are_enlarged_for_the_reader():
    with Image.open(io.BytesIO(enlarge(photo((507, 657))))) as larger:
        assert larger.size == (1235, 1600)
    large = photo((1200, 1600))
    assert enlarge(large) is large


def test_the_prompt_has_no_timing_the_model_could_copy():
    assert not any(doses_a_day(line) for line in prescription.PROMPT.splitlines())
    assert days_of(prescription.PROMPT) is None


@pytest.mark.parametrize("content", [b"", b"%PDF-1.4 text", b"\xff\xd8\xff broken"])
def test_files_that_are_not_photos_are_refused(content):
    with pytest.raises(HTTPException) as refused:
        tidy_photo(content)
    assert refused.value.status_code == 415


@pytest.mark.parametrize(
    ("typed", "form", "name", "strength"),
    [
        ("Tab. Napa 500 mg", "Tab", "Napa", "500 mg"),
        ("Napa Extend 665 mg", "", "Napa Extend", "665 mg"),
        ("Syrup Ambrox", "Syrup", "Ambrox", ""),
        ("Tabex", "", "Tabex", ""),
    ],
)
def test_a_doctors_typed_medicine_is_split(typed, form, name, strength):
    line = record_line({"name": typed, "frequency": "1+0+1", "duration": "7 days"})
    assert (line.form, line.name, line.strength) == (form, name, strength)
    assert (line.written, line.dose, line.duration) == (typed, "1+0+1", "7 days")


class ScriptedReader(LLMClient):
    def __init__(self, reading: PrescriptionReading):
        super().__init__()
        self.reading = reading

    def read_image(self, image, prompt, response_model):
        return self.reading


def test_repeated_and_empty_lines_are_dropped():
    line = PrescriptionLine(
        written="Tab  Napa", name=" Napa ", strength="", form="Tab", dose="", duration=""
    )
    blank = line.model_copy(update={"name": "  "})
    set_llm_client(
        ScriptedReader(PrescriptionReading(is_prescription=False, medicines=[line, line, blank]))
    )
    try:
        reading = prescription.read_prescription(b"photo")
    finally:
        set_llm_client(None)
    assert [m.name for m in reading.medicines] == ["Napa"]
    assert reading.is_prescription


def test_phone_numbers_and_refunds():
    assert bd_phone("+880 1712-345678") == "01712345678"
    with pytest.raises(ValueError):
        bd_phone("12345")
    assert OrderRefund(transaction_id="8n7a6d5ekl").transaction_id == "8N7A6D5EKL"
    with pytest.raises(ValueError):
        OrderRefund()
    with pytest.raises(ValueError):
        OrderRefund(transaction_id="8N7A6D5EKL", never_received=True)
