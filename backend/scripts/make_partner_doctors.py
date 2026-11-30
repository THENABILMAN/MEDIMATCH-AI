"""Turns directory doctors into bookable partner doctors, with fees and chamber times.

On the owner's instruction, for the university project: the chosen doctors show as verified and
can be booked. Their fee and any missing experience are made up from their job title, because the
directory does not list them. Times follow a weekly chamber pattern, the same every week for each
doctor.

Usage:
    python backend/scripts/make_partner_doctors.py --dry-run     # show what would change
    python backend/scripts/make_partner_doctors.py               # choose 1,000 doctors
    python backend/scripts/make_partner_doctors.py --top-up      # add times for the next 14 days
    python backend/scripts/make_partner_doctors.py --undo        # put them back as they were

The first run saves what it changes to backups/partner_doctors.csv, which --undo reads.
"""

import argparse
import csv
import hashlib
import random
import sys
from collections import defaultdict
from datetime import date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

backend_dir = Path(__file__).resolve().parent.parent
if str(backend_dir) not in sys.path:
    sys.path.insert(0, str(backend_dir))

import psycopg2
from psycopg2.extras import execute_values

from app.core.config import settings

DHAKA = ZoneInfo("Asia/Dhaka")
BACKUP = backend_dir.parent / "backups" / "partner_doctors.csv"
DAYS_AHEAD = 14
SLOT_MINUTES = 30
# Saturday to Thursday. Friday is the weekend
WORKING_DAYS = [5, 6, 0, 1, 2, 3]
# Chamber hours: evenings are most common in Bangladesh
CHAMBERS = [(17, 20), (18, 21), (16, 19), (19, 22), (10, 13), (15, 18)]

# Fees in taka, from the job title. Lower for dental and talking therapies
FEES = {
    "professor": [1500, 1500, 1800, 2000, 2000, 2500],
    "associate": [1200, 1200, 1500, 1500, 1800],
    "assistant": [1000, 1000, 1200, 1200, 1500],
    "consultant": [700, 800, 800, 1000, 1000, 1200],
    "other": [500, 600, 700, 700, 800, 1000],
}
LOWER_FEE_SPECIALTIES = {"Dentistry", "Nutrition", "Counselling", "Clinical Psychology"}
EXPERIENCE = {
    "professor": (20, 35),
    "associate": (14, 24),
    "assistant": (9, 16),
    "consultant": (6, 15),
    "other": (3, 10),
}


def rank(designation: str | None) -> str:
    text = (designation or "").lower()
    if "associate professor" in text:
        return "associate"
    if "assistant professor" in text:
        return "assistant"
    if "professor" in text:
        return "professor"
    if "consultant" in text or "specialist" in text:
        return "consultant"
    return "other"


def seed_for(doctor_id: str) -> int:
    """The same doctor always gets the same chamber pattern, so top-ups match earlier weeks."""
    return int(hashlib.sha256(str(doctor_id).encode()).hexdigest()[:8], 16)


def chamber(doctor_id: str) -> tuple[list[int], tuple[int, int]]:
    rng = random.Random(seed_for(doctor_id))
    return sorted(rng.sample(WORKING_DAYS, 3)), rng.choice(CHAMBERS)


def connect():
    return psycopg2.connect(settings.DATABASE_URL)


def choose(cur, count: int, rng: random.Random) -> list[tuple]:
    """Directory doctors with a known city, spread across specialties in proportion."""
    cur.execute(
        """
        SELECT DISTINCT ON (d.id) d.id, d.designation, d.consultation_fee, d.years_experience, s.name
        FROM public.doctor_profiles d
        JOIN public.doctor_specialties ds ON ds.doctor_id = d.id
        JOIN public.specialties s ON s.id = ds.specialty_id
        WHERE d.listing_source = 'directory' AND d.verification_status = 'approved'
          AND d.city IS NOT NULL
        ORDER BY d.id, s.name
        """
    )
    by_specialty: dict[str, list[tuple]] = defaultdict(list)
    for row in cur.fetchall():
        by_specialty[row[4]].append(row)
    total = sum(len(rows) for rows in by_specialty.values())

    chosen: list[tuple] = []
    for _name, rows in sorted(by_specialty.items()):
        rng.shuffle(rows)
        # Doctors with a job title first, since they look most complete
        rows.sort(key=lambda row: row[1] is None)
        share = max(3, round(count * len(rows) / total))
        chosen += rows[:share]
    rng.shuffle(chosen)
    return chosen[:count]


def convert(count: int, dry_run: bool) -> None:
    rng = random.Random(20261130)
    with connect() as conn, conn.cursor() as cur:
        doctors = choose(cur, count, rng)
        updates = []
        for doctor_id, designation, fee, years, specialty in doctors:
            level = rank(designation)
            fees = FEES["other"] if specialty in LOWER_FEE_SPECIALTIES else FEES[level]
            # Zero is how an unset value was stored before 00015, so it counts as unknown too
            new_fee = fee if fee else rng.choice(fees)
            low, high = EXPERIENCE[level]
            new_years = years if years else rng.randint(low, high)
            updates.append((str(doctor_id), new_fee, new_years, fee, years))

        if not updates:
            sys.exit("[ERROR] No directory doctors with a city were found.")
        spread: dict[str, int] = defaultdict(int)
        for row in doctors:
            spread[row[4]] += 1
        print(f"[INFO] {len(updates)} doctors chosen across {len(spread)} specialties")
        for name, n in sorted(spread.items(), key=lambda item: -item[1])[:8]:
            print(f"  • {name}: {n}")
        fees_set = [u[1] for u in updates]
        print(
            f"[INFO] Fees from ৳{min(fees_set)} to ৳{max(fees_set)}, average ৳{sum(fees_set) // len(fees_set)}"
        )
        if dry_run:
            print("[DRY RUN] Nothing was changed.")
            return

        BACKUP.parent.mkdir(exist_ok=True)
        if BACKUP.exists():
            sys.exit(
                f"[ERROR] {BACKUP} exists, so doctors were already converted. Run --undo first."
            )
        with open(BACKUP, "w", newline="", encoding="utf-8") as f:
            writer = csv.writer(f)
            writer.writerow(["id", "consultation_fee", "years_experience"])
            for doctor_id, _fee, _years, old_fee, old_years in updates:
                writer.writerow(
                    [
                        doctor_id,
                        "" if old_fee is None else old_fee,
                        "" if old_years is None else old_years,
                    ]
                )

        execute_values(
            cur,
            """
            UPDATE public.doctor_profiles d
            SET listing_source = 'partner', consultation_fee = v.fee, years_experience = v.years
            FROM (VALUES %s) AS v(id, fee, years)
            WHERE d.id = v.id::uuid
            """,
            [(u[0], u[1], u[2]) for u in updates],
        )
        # rowcount would only count execute_values' last page of 100
        print(f"[SUCCESS] {len(updates)} doctors are now bookable partners. Backup: {BACKUP}")
    top_up()
    update_search_index([u[0] for u in updates], "partner")


def top_up() -> None:
    """Adds each partner's chamber times for the next two weeks. Existing times are left alone."""
    today = datetime.now(DHAKA).date()
    now = datetime.now(DHAKA)
    with connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT id FROM public.doctor_profiles WHERE listing_source = 'partner'")
        rows = []
        for (doctor_id,) in cur.fetchall():
            days, (start_hour, end_hour) = chamber(str(doctor_id))
            for offset in range(DAYS_AHEAD + 1):
                day: date = today + timedelta(days=offset)
                if day.weekday() not in days:
                    continue
                start = datetime(day.year, day.month, day.day, start_hour, tzinfo=DHAKA)
                while start.hour < end_hour:
                    end = start + timedelta(minutes=SLOT_MINUTES)
                    if start > now:
                        rows.append((str(doctor_id), start, end))
                    start = end
        cur.execute(
            "CREATE TEMP TABLE new_slots (doctor_id uuid, start_time timestamptz, end_time timestamptz) ON COMMIT DROP"
        )
        execute_values(cur, "INSERT INTO new_slots VALUES %s", rows, page_size=5000)
        cur.execute(
            """
            INSERT INTO public.availability_slots (doctor_id, start_time, end_time)
            SELECT n.doctor_id, n.start_time, n.end_time FROM new_slots n
            WHERE NOT EXISTS (
                SELECT 1 FROM public.availability_slots s
                WHERE s.doctor_id = n.doctor_id
                  AND tstzrange(s.start_time, s.end_time) && tstzrange(n.start_time, n.end_time)
            )
            """
        )
        print(f"[SUCCESS] Added {cur.rowcount} open times for the next {DAYS_AHEAD} days")


def undo() -> None:
    if not BACKUP.exists():
        sys.exit(f"[ERROR] No backup at {BACKUP}, so there is nothing to undo.")
    with open(BACKUP, encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    ids = [row["id"] for row in rows]
    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            "SELECT count(*) FROM public.appointments WHERE doctor_id = ANY(%s::uuid[])", (ids,)
        )
        if cur.fetchone()[0]:
            sys.exit(
                "[ERROR] These doctors have appointments, which must be kept. Nothing was changed."
            )
        cur.execute(
            "DELETE FROM public.availability_slots WHERE doctor_id = ANY(%s::uuid[])", (ids,)
        )
        removed = cur.rowcount
        execute_values(
            cur,
            """
            UPDATE public.doctor_profiles d
            SET listing_source = 'directory', consultation_fee = v.fee::numeric, years_experience = v.years::int
            FROM (VALUES %s) AS v(id, fee, years)
            WHERE d.id = v.id::uuid
            """,
            [(r["id"], r["consultation_fee"] or None, r["years_experience"] or None) for r in rows],
        )
        print(f"[SUCCESS] {cur.rowcount} doctors restored and {removed} times removed")
    BACKUP.rename(BACKUP.with_suffix(".undone.csv"))
    update_search_index(ids, "directory")


def update_search_index(ids: list[str], source: str) -> None:
    """Keeps the label in MongoDB in step. Search re-reads Supabase, so this is only tidiness."""
    try:
        from app.search.vector_store import get_database

        get_database()[settings.MONGODB_DOCTORS].update_many(
            {"_id": {"$in": ids}}, {"$set": {"listing_source": source}}
        )
    except Exception as e:
        print(f"[WARNING] MongoDB was not updated ({type(e).__name__}). Search still works.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--top-up", action="store_true", help="Only add the next 14 days of times")
    action.add_argument("--undo", action="store_true", help="Put the doctors back as they were")
    parser.add_argument("--count", type=int, default=1000)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.top_up:
        top_up()
    elif args.undo:
        undo()
    else:
        convert(args.count, args.dry_run)
