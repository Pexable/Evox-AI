"""Registration, login, refresh-token rotation, password change."""
from datetime import timedelta

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.core.security import (
    burn_password_check,
    create_access_token,
    hash_password,
    hash_token,
    new_refresh_token,
    verify_password,
)
from app.core.timeutil import utcnow
from app.db.models import AllowedEmail, RefreshToken, User
from app.schemas import TokenOut, UserOut
from app.services import audit


def seed_admin(db: Session) -> None:
    """Creates the owner account from ADMIN_EMAIL / ADMIN_PASSWORD if it does not exist.

    Registration with the admin email is blocked, so nobody can claim it first.
    An existing admin password is never overwritten.
    """
    s = get_settings()
    user = db.scalar(select(User).where(User.email == s.admin_email))
    if user is None:
        db.add(
            User(
                email=s.admin_email,
                password_hash=hash_password(s.admin_password),
                role="admin",
                status="active",
                daily_request_limit=s.default_daily_request_limit,
                daily_token_limit=s.default_daily_token_limit,
            )
        )
    else:
        user.role = "admin"
        user.status = "active"
    db.commit()


def issue_tokens(db: Session, user: User) -> TokenOut:
    s = get_settings()
    access, expires_in = create_access_token(user.id)
    refresh = new_refresh_token()
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_token(refresh),
            expires_at=utcnow() + timedelta(days=s.refresh_token_days),
        )
    )
    db.commit()
    return TokenOut(
        access_token=access,
        refresh_token=refresh,
        expires_in=expires_in,
        user=UserOut.model_validate(user),
    )


def revoke_all_tokens(db: Session, user_id: int) -> None:
    """Marks every refresh token of the user as revoked. The caller commits."""
    db.execute(
        update(RefreshToken)
        .where(RefreshToken.user_id == user_id, RefreshToken.revoked.is_(False))
        .values(revoked=True)
    )


def register_user(db: Session, email: str, password: str) -> TokenOut:
    s = get_settings()
    if email == s.admin_email:
        raise api_error(409, "email_taken", "This email is already registered. Please sign in.")
    if db.scalar(select(User).where(User.email == email)):
        raise api_error(409, "email_taken", "This email is already registered. Please sign in.")
    if not db.scalar(select(AllowedEmail).where(AllowedEmail.email == email)):
        raise api_error(
            403,
            "not_invited",
            "This email has not been approved yet. Ask the owner to invite your email.",
        )
    user = User(
        email=email,
        password_hash=hash_password(password),
        role="user",
        status="active",
        daily_request_limit=s.default_daily_request_limit,
        daily_token_limit=s.default_daily_token_limit,
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise api_error(409, "email_taken", "This email is already registered. Please sign in.")
    audit.log_event(db, email, "user.register", target=email)
    user.last_login_at = utcnow()
    db.commit()
    return issue_tokens(db, user)


def login_user(db: Session, email: str, password: str) -> TokenOut:
    user = db.scalar(select(User).where(User.email == email))
    if user is None:
        burn_password_check(password)
        raise api_error(401, "invalid_credentials", "Wrong email or password.")
    if not verify_password(password, user.password_hash):
        raise api_error(401, "invalid_credentials", "Wrong email or password.")
    if user.status != "active":
        raise api_error(
            403, "account_suspended", "Your account is suspended. Contact the owner."
        )
    user.last_login_at = utcnow()
    db.commit()
    return issue_tokens(db, user)


def refresh_tokens(db: Session, refresh_token: str) -> TokenOut:
    rt = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(refresh_token)))
    if rt is None:
        raise api_error(401, "invalid_refresh", "Session expired. Please sign in again.")
    if rt.revoked:
        # A used token came back: it may be stolen. Kill every session of this user.
        revoke_all_tokens(db, rt.user_id)
        db.commit()
        raise api_error(401, "invalid_refresh", "Session expired. Please sign in again.")
    if rt.expires_at < utcnow():
        raise api_error(401, "invalid_refresh", "Session expired. Please sign in again.")
    user = db.get(User, rt.user_id)
    if user is None or user.status != "active":
        raise api_error(403, "account_suspended", "Your account is suspended. Contact the owner.")
    rt.revoked = True
    db.commit()
    return issue_tokens(db, user)


def logout(db: Session, refresh_token: str) -> None:
    rt = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(refresh_token)))
    if rt is not None and not rt.revoked:
        rt.revoked = True
        db.commit()


def change_password(db: Session, user: User, current: str, new: str) -> None:
    if not verify_password(current, user.password_hash):
        raise api_error(400, "wrong_password", "Current password is incorrect.")
    user.password_hash = hash_password(new)
    revoke_all_tokens(db, user.id)
    audit.log_event(db, user.email, "user.change_password", target=user.email)
    db.commit()
