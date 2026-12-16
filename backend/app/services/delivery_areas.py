"""Where a pharmacy delivers: Bangladesh's divisions and districts, and the areas of Dhaka.

The apps fetch this list, so the choices on screen and the ones accepted here are always the same.
"""

from functools import lru_cache
from pathlib import Path

from pydantic import TypeAdapter

from app.schemas.pharmacy import DeliveryRegion

AREAS_FILE = Path(__file__).resolve().parents[1] / "data" / "delivery_areas.json"


@lru_cache(maxsize=1)
def regions() -> list[DeliveryRegion]:
    return TypeAdapter(list[DeliveryRegion]).validate_json(AREAS_FILE.read_bytes())


def is_place(region: str, district: str) -> bool:
    return any(r.name == region and any(d.name == district for d in r.districts) for r in regions())
