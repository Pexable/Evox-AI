from fastapi import APIRouter, Depends, Response, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.schemas import ChangePasswordIn, MeOut, PingOut, UserOut
from app.services import auth_service, quota_service

router = APIRouter(tags=["me"])


@router.get("/me", response_model=MeOut)
def me(user: User = Depends(get_current_user), db: Session = Depends(get_db)) -> MeOut:
    return MeOut(user=UserOut.model_validate(user), usage=quota_service.usage_for(db, user))


@router.post("/me/password", status_code=status.HTTP_204_NO_CONTENT)
def change_password(
    body: ChangePasswordIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> Response:
    auth_service.change_password(db, user, body.current_password, body.new_password)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/agent/ping", response_model=PingOut)
def agent_ping(user: User = Depends(get_current_user), db: Session = Depends(get_db)) -> PingOut:
    """Quota-gated connectivity check. It costs 1 request and proves auth + quota work.

    Phase 2 adds the real agent chat endpoint behind the same quota guard.
    """
    usage = quota_service.consume(db, user, requests=1, tokens=0)
    return PingOut(message="pong", usage=usage)
