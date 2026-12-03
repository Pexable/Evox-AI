from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import require_admin
from app.core.config import get_settings
from app.core.errors import api_error
from app.core.timeutil import utc_today
from app.db.models import AllowedEmail, AuditLog, UsageDaily, User
from app.db.session import get_db
from app.schemas import (
    AdminUserOut,
    AdminUserUpdate,
    AllowedEmailIn,
    AllowedEmailOut,
    AuditOut,
    ProviderOut,
    SystemOut,
)
from app.services import audit, auth_service, quota_service
from app.services.llm.router import LLMRouter, get_llm_router

router = APIRouter(prefix="/admin", tags=["admin"])


# ---------- invitation list ----------
@router.get("/allowed-emails", response_model=list[AllowedEmailOut])
def list_allowed(admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    return db.scalars(select(AllowedEmail).order_by(AllowedEmail.id)).all()


@router.post("/allowed-emails", response_model=AllowedEmailOut, status_code=status.HTTP_201_CREATED)
def add_allowed(
    body: AllowedEmailIn, admin: User = Depends(require_admin), db: Session = Depends(get_db)
):
    if db.scalar(select(AllowedEmail).where(AllowedEmail.email == body.email)):
        raise api_error(409, "already_invited", "This email is already on the invitation list.")
    row = AllowedEmail(email=body.email, note=body.note, invited_by=admin.email)
    db.add(row)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise api_error(409, "already_invited", "This email is already on the invitation list.")
    audit.log_event(db, admin.email, "allowlist.add", target=body.email)
    db.commit()
    return row


@router.delete("/allowed-emails/{email}", status_code=status.HTTP_204_NO_CONTENT)
def remove_allowed(email: str, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    """Removes the invitation. If the person already has an account it is suspended."""
    email = email.strip().lower()
    if email == get_settings().admin_email:
        raise api_error(400, "cannot_remove_admin", "The owner email cannot be removed.")
    row = db.scalar(select(AllowedEmail).where(AllowedEmail.email == email))
    if row is None:
        raise api_error(404, "not_found", "This email is not on the invitation list.")
    db.delete(row)
    user = db.scalar(select(User).where(User.email == email))
    if user is not None:
        user.status = "suspended"
        auth_service.revoke_all_tokens(db, user.id)
    audit.log_event(db, admin.email, "allowlist.remove", target=email)
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------- users ----------
@router.get("/users", response_model=list[AdminUserOut])
def list_users(admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    usage = {
        u.user_id: u
        for u in db.scalars(select(UsageDaily).where(UsageDaily.day == utc_today())).all()
    }
    out: list[AdminUserOut] = []
    for user in db.scalars(select(User).order_by(User.id)).all():
        item = AdminUserOut.model_validate(user)
        row = usage.get(user.id)
        if row:
            item.requests_today = row.requests
            item.tokens_today = row.tokens
        out.append(item)
    return out


def _get_target(db: Session, user_id: int) -> User:
    user = db.get(User, user_id)
    if user is None:
        raise api_error(404, "not_found", "User not found.")
    return user


@router.patch("/users/{user_id}", response_model=AdminUserOut)
def update_user(
    user_id: int,
    body: AdminUserUpdate,
    admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    changes = body.model_dump(exclude_unset=True, exclude_none=True)
    if not changes:
        raise api_error(400, "nothing_to_update", "Send at least one field to change.")
    user = _get_target(db, user_id)
    if user.role == "admin" and changes.get("status") == "suspended":
        raise api_error(400, "cannot_suspend_admin", "The owner account cannot be suspended.")
    if user.role == "admin" and (
        "daily_request_limit" in changes or "daily_token_limit" in changes
    ):
        raise api_error(400, "admin_no_limits", "The owner account has no limits.")
    for field, value in changes.items():
        setattr(user, field, value)
    if changes.get("status") == "suspended":
        auth_service.revoke_all_tokens(db, user.id)
    audit.log_event(db, admin.email, "user.update", target=user.email, detail=str(changes))
    db.commit()
    item = AdminUserOut.model_validate(user)
    usage = quota_service.usage_for(db, user)
    item.requests_today, item.tokens_today = usage.requests_today, usage.tokens_today
    return item


@router.post("/users/{user_id}/reset-usage", status_code=status.HTTP_204_NO_CONTENT)
def reset_usage(user_id: int, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    user = _get_target(db, user_id)
    quota_service.reset_today(db, user.id)
    audit.log_event(db, admin.email, "user.reset_usage", target=user.email)
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------- audit ----------
@router.get("/audit", response_model=list[AuditOut])
def list_audit(
    limit: int = Query(default=100, ge=1, le=500),
    admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    return db.scalars(select(AuditLog).order_by(AuditLog.id.desc()).limit(limit)).all()


# ---------- system ----------
@router.get("/system", response_model=SystemOut)
def system_info(admin: User = Depends(require_admin), llm: LLMRouter = Depends(get_llm_router)):
    """Which AI brains are registered and whether each has an API key on the server."""
    return SystemOut(
        app_name=get_settings().app_name,
        providers=[ProviderOut(**p) for p in llm.describe()],
    )
