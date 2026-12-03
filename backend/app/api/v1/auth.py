from fastapi import APIRouter, Depends, Request, Response, status
from sqlalchemy.orm import Session

from app.core.errors import api_error
from app.core.ratelimit import login_limiter, register_limiter
from app.db.session import get_db
from app.schemas import LoginIn, RefreshIn, RegisterIn, TokenOut
from app.services import auth_service

router = APIRouter(prefix="/auth", tags=["auth"])


def _ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


@router.post("/register", response_model=TokenOut, status_code=status.HTTP_201_CREATED)
def register(body: RegisterIn, request: Request, db: Session = Depends(get_db)) -> TokenOut:
    key = _ip(request)
    if register_limiter.is_blocked(key):
        raise api_error(429, "too_many_attempts", "Too many attempts. Try again later.")
    register_limiter.hit(key)
    return auth_service.register_user(db, body.email, body.password)


@router.post("/login", response_model=TokenOut)
def login(body: LoginIn, request: Request, db: Session = Depends(get_db)) -> TokenOut:
    key = f"{_ip(request)}|{body.email}"
    if login_limiter.is_blocked(key):
        raise api_error(
            429, "too_many_attempts", "Too many failed attempts. Wait a few minutes and try again."
        )
    try:
        tokens = auth_service.login_user(db, body.email, body.password)
    except Exception as exc:
        if getattr(exc, "status_code", None) == 401:
            login_limiter.hit(key)
        raise
    login_limiter.reset(key)
    return tokens


@router.post("/refresh", response_model=TokenOut)
def refresh(body: RefreshIn, db: Session = Depends(get_db)) -> TokenOut:
    return auth_service.refresh_tokens(db, body.refresh_token)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(body: RefreshIn, db: Session = Depends(get_db)) -> Response:
    auth_service.logout(db, body.refresh_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
