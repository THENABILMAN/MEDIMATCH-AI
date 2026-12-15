"""Puts a pharmacy's medicines into the database named by DATABASE_URL.

Reads the list saved by fetch_pharmacy_catalog.py, keeps only medicines, and gives every form and
name one spelling. Running it again updates each medicine in place, matched by the shop's own id,
and medicines no longer in the list are marked out of stock rather than removed.

The source file is private and kept out of git. Never commit it.

Usage:
    python backend/scripts/import_pharmacy.py --dry-run
    python backend/scripts/import_pharmacy.py
    python backend/scripts/import_pharmacy.py --staff someone@gmail.com
    python backend/scripts/import_pharmacy.py --file products.csv
"""

import argparse
import collections
import csv
import json
import re
import sys
from pathlib import Path
from typing import Any

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

backend_dir = Path(__file__).resolve().parent.parent
if str(backend_dir) not in sys.path:
    sys.path.insert(0, str(backend_dir))

import psycopg2  # noqa: E402
from psycopg2.extras import execute_values  # noqa: E402

from app.core.config import settings  # noqa: E402
from app.services.medicine_rules import amounts, is_label, tidy_form  # noqa: E402

DEFAULT_FILE = backend_dir.parent / "pharmacy db" / "lazz_catalog.jsonl"
PHARMACY = "Lazz Pharma"
NOT_MEDICINE = re.compile(
    r"toilet|food|surgical|soap|\bbar\b|balm|condom|wash|skin|sunblock|hand rub|hair|serum|\boil\b"
    r"|respirator|\bpot\b|cozy|\bice|body|face|shower|scrub|nail|eye cream",
    re.IGNORECASE,
)
# The shop files cosmetics under cream, gel and lotion, so for these the generic has to name a drug
SKIN_FORMS = {"Cream", "Gel", "Lotion", "Shampoo", "Spray", "Powder", "Solution"}
ONLY_A_SHOP_SHELF = {"FOOD", "FOOD.", "FOOD PRODUCTS", "SURGICAL", "TRIMMER"}
COSMETIC = re.compile(
    r"beaut|skin|toilet|hair|sun ?(?:bl|sc|pr)|sunsc|white|lighten|bright|moist|cleans|limpiad|purif"
    r"|ag(?:e)?ing|lovely|body|face|eye cream|\bice\b|food|mosquito|cosmetic|cotton|mask|baby|dandru"
    r"|refresh|bath|hyg|acne treat|emollient|layer|protection",
    re.IGNORECASE,
)
STRENGTH_IN_NAME = re.compile(r"[\s-]+(\d[\d.,/+\s]*(?:mg|mcg|ml|gm|g|iu|%).*)$", re.IGNORECASE)
KEEP_CAPITALS = {"MUPS", "OFT", "ODT", "FC", "IV", "IM", "LTD", "ACI", "ACME", "BP", "HCL", "USP"}


def _clean(value: Any) -> str | None:
    text = " ".join(str(value).split()) if value is not None else ""
    return text or None


def _title(text: str) -> str:
    """NAPA EXTRA to Napa Extra, leaving XR, SR and other short marks in capitals."""
    return re.sub(
        r"[A-Za-z]+",
        lambda w: (
            w.group().upper()
            if w.group().upper() in KEEP_CAPITALS or len(w.group()) < 3
            else w.group().capitalize()
        ),
        text,
    )


def to_medicine(row: dict[str, Any]) -> dict[str, Any] | None:
    """One medicine as the app stores it, or None for soap, food and anything unpriced."""
    raw_form, name = _clean(row.get("form")) or "", _clean(row.get("name"))
    if not name or not row.get("price_bdt") or row["price_bdt"] <= 0:
        return None
    form = (
        None
        if NOT_MEDICINE.search(raw_form) and "mouth" not in raw_form.lower()
        else tidy_form(raw_form)
    )
    if not form:
        return None
    generic = _clean(row.get("generic_name"))
    if is_label(generic):
        # Vitamins and tablets keep their place without a generic. A nameless cream could be anything
        if form in SKIN_FORMS or generic in ONLY_A_SHOP_SHELF:
            return None
        generic = None
    elif form in SKIN_FORMS | {"Syrup", "Drops"} and COSMETIC.search(generic or ""):
        return None

    strength = _clean(row.get("strength"))
    if not amounts(strength):
        strength = None
    in_name = STRENGTH_IN_NAME.search(name)
    if in_name:
        strength = strength or in_name.group(1).strip()
        name = name[: in_name.start()].strip() or name
    maker = _clean(row.get("manufacturer"))
    return {
        "source_id": str(row["source_id"]),
        "name": _title(name)[:200],
        "generic_name": generic.capitalize() if generic else None,
        "strength": re.sub(
            r"(\d)\s*(mg|mcg|ml|gm|iu)\b",
            lambda m: f"{m[1]} {m[2].lower()}",
            strength,
            flags=re.IGNORECASE,
        )
        if strength
        else None,
        "form": form,
        "manufacturer": _title(maker) if maker else None,
        "price_bdt": round(row["price_bdt"], 2),
        "in_stock": bool(row.get("in_stock")),
    }


def read_rows(path: Path) -> list[dict[str, Any]]:
    """The list from fetch_pharmacy_catalog.py, or a spreadsheet of the shop saved as CSV."""
    if path.suffix != ".csv":
        lines = path.read_text(encoding="utf-8").splitlines()
        return [json.loads(line) for line in lines if line.strip()]
    with path.open(encoding="utf-8-sig", newline="") as file:
        return [
            {
                "source_id": row["id"],
                "name": row["name"],
                "generic_name": row["generic_name"],
                "strength": row["strength"],
                "form": row["form"],
                "manufacturer": row["supplier"],
                "price_bdt": float(row["price_bdt"] or 0),
                "in_stock": float(row["stock"] or 0) > 0,
            }
            for row in csv.DictReader(file)
        ]


COLUMNS = [
    "source_id",
    "name",
    "generic_name",
    "strength",
    "form",
    "manufacturer",
    "price_bdt",
    "in_stock",
]


def main() -> None:
    parser = argparse.ArgumentParser(description="Import a pharmacy's medicines")
    parser.add_argument("--file", type=Path, default=DEFAULT_FILE)
    parser.add_argument("--dry-run", action="store_true", help="Report only, write nothing")
    parser.add_argument(
        "--staff", help="A Gmail that becomes the pharmacy's account at next sign in"
    )
    args = parser.parse_args()

    rows = read_rows(args.file)
    medicines = {m["source_id"]: m for m in map(to_medicine, rows) if m}
    forms = collections.Counter(m["form"] for m in medicines.values())
    print(f"{len(rows)} products read, {len(medicines)} medicines kept")
    print(f"In stock: {sum(m['in_stock'] for m in medicines.values())}")
    print("Forms: " + ", ".join(f"{name} {count}" for name, count in forms.most_common()))
    if args.dry_run:
        for medicine in list(medicines.values())[::200]:
            print("  ", medicine)
        return

    conn = psycopg2.connect(settings.DATABASE_URL)
    try:
        with conn, conn.cursor() as cur:
            cur.execute(
                "INSERT INTO public.pharmacies (name) VALUES (%s) "
                "ON CONFLICT (name) DO UPDATE SET name = EXCLUDED.name RETURNING id",
                (PHARMACY,),
            )
            found = cur.fetchone()
            assert found
            pharmacy_id = found[0]
            execute_values(
                cur,
                f"INSERT INTO public.pharmacy_medicines (pharmacy_id, {', '.join(COLUMNS)}) VALUES %s "
                "ON CONFLICT (pharmacy_id, source_id) DO UPDATE SET "
                + ", ".join(f"{c} = EXCLUDED.{c}" for c in COLUMNS[1:]),
                [(pharmacy_id, *(m[c] for c in COLUMNS)) for m in medicines.values()],
                page_size=500,
            )
            cur.execute(
                "UPDATE public.pharmacy_medicines SET in_stock = false "
                "WHERE pharmacy_id = %s AND in_stock AND source_id <> ALL(%s)",
                (pharmacy_id, list(medicines)),
            )
            if args.staff:
                cur.execute(
                    "INSERT INTO public.pharmacy_staff (pharmacy_id, email) VALUES (%s, %s) "
                    "ON CONFLICT (email) DO NOTHING",
                    (pharmacy_id, args.staff.strip().lower()),
                )
        print(f"[DONE] {PHARMACY} has {len(medicines)} medicines")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
