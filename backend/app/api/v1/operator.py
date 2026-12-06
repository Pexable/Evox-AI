"""EVOX Operator endpoint: next screen action for a goal. See services/operator_service.py."""
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services import audit, operator_service
from app.services.llm.router import LLMRouter, get_llm_router

router = APIRouter(prefix="/operator", tags=["operator"])


class ScreenNode(BaseModel):
    id: int
    text: str | None = Field(default=None, max_length=500)
    desc: str | None = Field(default=None, max_length=500)
    kind: str | None = Field(default=None, max_length=30)
    click: bool = False
    edit: bool = False
    scroll: bool = False
    password: bool = False


class StepIn(BaseModel):
    goal: str = Field(min_length=1, max_length=500)
    step: int = Field(ge=0, le=100)
    package: str = Field(default="", max_length=120)
    nodes: list[ScreenNode] = Field(default_factory=list, max_length=400)
    history: list[str] = Field(default_factory=list, max_length=40)


class StepOut(BaseModel):
    say: str
    action: dict
    needs_confirm: bool


@router.post("/step", response_model=StepOut)
def step(
    body: StepIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    llm: LLMRouter = Depends(get_llm_router),
):
    result = operator_service.plan_step(
        db,
        user,
        llm,
        goal=body.goal,
        step=body.step,
        package=body.package,
        nodes=[n.model_dump() for n in body.nodes],
        history=body.history,
    )
    if result.action.get("type") in ("done", "fail") or body.step == 0:
        audit.log_event(db, user.email, "operator.step", target=result.action.get("type", ""), detail=body.goal[:80])
    return StepOut(say=result.say, action=result.action, needs_confirm=result.needs_confirm)
