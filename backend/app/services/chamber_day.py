"""Where a chamber day stands: the doctor's status, the call order and everyone's estimated turn.

A turn is worked out on each read, not stored, so a delay, a break or a change of order shows at
once for every patient. Serial numbers never change; only the order they are called in does.
"""

from dataclasses import dataclass, field
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from app.core.parallel import together

DHAKA = ZoneInfo("Asia/Dhaka")
WAITING = ("pending_payment", "booked")
STATUSES = ("not_started", "in_chamber", "on_break", "away", "done")


def dhaka_today() -> date:
    return datetime.now(DHAKA).date()


def weekday_of(day: date) -> int:
    """0 is Sunday and 6 is Saturday, as Postgres and JavaScript count them."""
    return (day.weekday() + 1) % 7


def parse_time(value: Any) -> time:
    return value if isinstance(value, time) else time.fromisoformat(str(value))


def parse_moment(value: Any) -> datetime | None:
    if value is None or isinstance(value, datetime):
        return value
    return datetime.fromisoformat(str(value).replace("Z", "+00:00"))


@dataclass
class DayState:
    status: str = "not_started"
    back_at: datetime | None = None
    delay_minutes: int = 0
    note: str | None = None
    minutes_per_patient: int = 10
    session_start: datetime | None = None
    now_serving: int | None = None
    # Appointment id to estimated turn, for serials still waiting
    turns: dict[str, datetime] = field(default_factory=dict)
    # Appointment id to how many are ahead in the call order
    ahead: dict[str, int] = field(default_factory=dict)


def _ordered(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return sorted(
        rows,
        key=lambda r: (r.get("queue_position") or r.get("serial_no") or 0, r.get("serial_no") or 0),
    )


def work_out_day(
    rows: list[dict[str, Any]],
    state_row: dict[str, Any] | None,
    minutes: int,
    session_start: datetime | None,
    day: date,
    now: datetime | None = None,
) -> DayState:
    """Turns for a doctor's day from every appointment on it, in call order."""
    now = now or datetime.now(UTC)
    state = DayState(minutes_per_patient=minutes, session_start=session_start)
    if state_row:
        state.status = state_row.get("status") or "not_started"
        state.back_at = parse_moment(state_row.get("back_at"))
        state.delay_minutes = int(state_row.get("delay_minutes") or 0)
        state.note = state_row.get("note")

    waiting = [r for r in _ordered(rows) if r.get("status") in WAITING]
    if session_start is None:
        return state

    base = session_start + timedelta(minutes=state.delay_minutes)
    if day == dhaka_today() and now > base:
        # Once the day is under way the next patient is seen from now, not from the opening
        base = now
    if state.status in ("on_break", "away") and state.back_at and state.back_at > base:
        base = state.back_at

    for index, row in enumerate(waiting):
        state.turns[str(row["id"])] = base + timedelta(minutes=index * minutes)
        state.ahead[str(row["id"])] = index

    opened = now >= session_start + timedelta(minutes=state.delay_minutes)
    if day == dhaka_today() and opened and state.status != "done":
        confirmed = [r for r in waiting if r.get("status") == "booked"]
        if confirmed:
            state.now_serving = confirmed[0].get("serial_no")
    return state


def day_states(client: Any, keys: set[tuple[str, str]]) -> dict[tuple[str, str], DayState]:
    """Works out each (doctor id, Dhaka date) day asked for, from today on, in a few queries."""
    today = dhaka_today().isoformat()
    keys = {(doctor, day) for doctor, day in keys if day and day >= today}
    if not keys:
        return {}
    doctors = sorted({doctor for doctor, _ in keys})
    days = sorted({day for _, day in keys})

    appointments, day_rows, plans = together(
        lambda: (
            client.table("appointments")
            .select("id, doctor_id, visit_date, serial_no, queue_position, status, session_start")
            .in_("doctor_id", doctors)
            .in_("visit_date", days)
            .execute()
            .data
            or []
        ),
        lambda: (
            client.table("chamber_days")
            .select("doctor_id, day, status, back_at, delay_minutes, note")
            .in_("doctor_id", doctors)
            .in_("day", days)
            .execute()
            .data
            or []
        ),
        lambda: (
            client.table("chamber_schedules")
            .select("doctor_id, weekday, start_time, minutes_per_patient")
            .in_("doctor_id", doctors)
            .execute()
            .data
            or []
        ),
    )
    rows: dict[tuple[str, str], list[dict[str, Any]]] = {}
    for row in appointments:
        rows.setdefault((str(row["doctor_id"]), row["visit_date"]), []).append(row)
    states = {(str(r["doctor_id"]), r["day"]): r for r in day_rows}
    schedules = {(str(r["doctor_id"]), r["weekday"]): r for r in plans}

    found: dict[tuple[str, str], DayState] = {}
    for key in keys:
        doctor, day_text = key
        day = date.fromisoformat(day_text)
        schedule = schedules.get((doctor, weekday_of(day)))
        day_rows = rows.get(key, [])
        # A day's opening is on its appointments; a plan changed since does not move it
        opening = next(
            (parse_moment(r["session_start"]) for r in day_rows if r.get("session_start")), None
        )
        if opening is None and schedule:
            opening = datetime.combine(day, parse_time(schedule["start_time"]), tzinfo=DHAKA)
        minutes = int(schedule["minutes_per_patient"]) if schedule else 10
        found[key] = work_out_day(day_rows, states.get(key), minutes, opening, day)
    return found
