"""An unexpected error is logged with where it happened, and never with what was sent."""

from app.main import where_it_failed


def fail_inside(secret: str) -> None:
    raise KeyError(secret)


def test_the_log_names_the_place_in_our_code_but_no_values():
    try:
        fail_inside("my chest hurts")
    except KeyError as exc:
        place = where_it_failed(exc)
    assert "tests/test_error_log.py" in place
    assert "in fail_inside" in place
    assert "chest" not in place
