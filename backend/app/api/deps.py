from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.core.security import decode_access_token
from app.db.models import User
from app.db.session import get_db

_bearer = HTTPBearer(auto_error=False)


def get_current_user(
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer),
    db: Session = Depends(get_db),
) -> User:
    """Loads the user from the DB on every request, so suspension takes effect immediately."""
    if creds is None:
        raise api_error(401, "not_authenticated", "Please sign in.")
    user_id = decode_access_token(creds.credentials)
    if user_id is None:
        raise api_error(401, "invalid_token", "Session expired. Please sign in again.")
    user = db.get(User, user_id)
    if user is None:
        raise api_error(401, "invalid_token", "Session expired. Please sign in again.")
    if user.status != "active":
        raise api_error(403, "account_suspended", "Your account is suspended. Contact the owner.")
    return user


def require_admin(user: User = Depends(get_current_user)) -> User:
    """Server-side admin check: DB role AND the configured owner email."""
    if user.role != "admin" or user.email != get_settings().admin_email:
        raise api_error(403, "admin_only", "Administrator access required.")
    return user
