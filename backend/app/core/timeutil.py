from datetime import date, datetime, timezone


def utcnow() -> datetime:
    """Naive UTC datetime (SQLite stores naive datetimes)."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


def utc_today() -> date:
    return datetime.now(timezone.utc).date()
