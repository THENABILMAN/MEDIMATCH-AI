"""Every listing kind the database allows must also pass the public response schema."""

import pytest

from app.schemas.doctor import PublicDoctorRead


@pytest.mark.parametrize("source", ["registered", "directory", "partner"])
def test_public_doctor_accepts_every_listing_source(source: str) -> None:
    doctor = PublicDoctorRead(
        id="00000000-0000-0000-0000-000000000001",
        full_name="Dr. Test",
        verification_status="approved",
        listing_source=source,
    )
    assert doctor.listing_source == source
