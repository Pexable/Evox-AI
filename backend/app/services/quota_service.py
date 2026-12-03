"""Per-user daily usage tracking and enforcement (UTC day)."""
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import api_error
from app.core.timeutil import utc_today
from app.db.models import UsageDaily, User
from app.schemas import UsageOut


def get_usage_row(db: Session, user_id: int) -> UsageDaily | None:
    return db.scalar(
        select(UsageDaily).where(UsageDaily.user_id == user_id, UsageDaily.day == utc_today())
    )


def usage_for(db: Session, user: User) -> UsageOut:
    row = get_usage_row(db, user.id)
    requests = row.requests if row else 0
    tokens = row.tokens if row else 0
    return UsageOut(
        requests_today=requests,
        tokens_today=tokens,
        daily_request_limit=user.daily_request_limit,
        daily_token_limit=user.daily_token_limit,
        requests_remaining=max(0, user.daily_request_limit - requests),
        tokens_remaining=max(0, user.daily_token_limit - tokens),
        unlimited=user.role == "admin",
    )


def consume(db: Session, user: User, requests: int = 1, tokens: int = 0) -> UsageOut:
    """Checks the limits and records usage. Raises HTTP 429 when a limit would be exceeded.

    The admin is never blocked but usage is still recorded.
    """
    row = get_usage_row(db, user.id)
    if row is None:
        row = UsageDaily(user_id=user.id, day=utc_today(), requests=0, tokens=0)
        db.add(row)

    if user.role != "admin":
        if row.requests + requests > user.daily_request_limit:
            raise api_error(
                429, "quota_exceeded", "Your daily request limit is reached. Try again tomorrow."
            )
        if row.tokens + tokens > user.daily_token_limit:
            raise api_error(
                429, "token_quota_exceeded", "Your daily token limit is reached. Try again tomorrow."
            )

    row.requests += requests
    row.tokens += tokens
    db.commit()
    return usage_for(db, user)


def reset_today(db: Session, user_id: int) -> None:
    row = get_usage_row(db, user_id)
    if row:
        row.requests = 0
        row.tokens = 0


def check(db: Session, user: User) -> None:
    """Raises HTTP 429 if the user has no requests/tokens left today. Does not change anything."""
    if user.role == "admin":
        return
    usage = usage_for(db, user)
    if usage.requests_remaining <= 0:
        raise api_error(
            429, "quota_exceeded", "Your daily request limit is reached. Try again tomorrow."
        )
    if usage.tokens_remaining <= 0:
        raise api_error(
            429, "token_quota_exceeded", "Your daily token limit is reached. Try again tomorrow."
        )


def record(db: Session, user: User, requests: int = 1, tokens: int = 0) -> UsageOut:
    """Adds real usage after the work is done. Never blocks (the work already happened)."""
    row = get_usage_row(db, user.id)
    if row is None:
        row = UsageDaily(user_id=user.id, day=utc_today(), requests=0, tokens=0)
        db.add(row)
    row.requests += requests
    row.tokens += tokens
    db.commit()
    return usage_for(db, user)
