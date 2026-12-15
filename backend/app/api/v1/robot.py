"""Robot API. The robot sends what it heard; EVOX answers with a voice pack number or text.

Robot side:   Authorization: Bearer evx_dev_...   (a device key, NOT a user login)
Owner side:   normal owner login (admin routes)
"""
from datetime import datetime

from fastapi import APIRouter, Depends, Response, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import require_admin
from app.core.errors import api_error
from app.db.models import User
from app.db.robot_models import RobotDevice
from app.db.session import get_db
from app.services import robot_service
from app.services.llm.router import LLMRouter, get_llm_router

router = APIRouter(prefix="/robot", tags=["robot"])
admin_router = APIRouter(prefix="/admin", tags=["admin"])
_bearer = HTTPBearer(auto_error=False)


def get_robot(
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer), db: Session = Depends(get_db)
) -> tuple[RobotDevice, User]:
    if creds is None:
        raise api_error(401, "robot_key_missing", "Send the robot key as: Authorization: Bearer evx_dev_...")
    return robot_service.authenticate(db, creds.credentials.strip())


# ---------------------------------------------------------------- schemas
class HearIn(BaseModel):
    text: str = Field(max_length=500)
    lang: str | None = Field(default=None, max_length=8)


class HearOut(BaseModel):
    play: str  # "voice_pack" | "text" | "none"
    voice_pack: int | None
    reply: str
    provider: str | None = None


class PackOut(BaseModel):
    number: int
    label: str
    meaning: str

    model_config = {"from_attributes": True}


class PackIn(BaseModel):
    number: int = Field(ge=1, le=9999)
    label: str = Field(min_length=1, max_length=80)
    meaning: str = Field(default="", max_length=300)

    @field_validator("label", "meaning")
    @classmethod
    def _trim(cls, v: str) -> str:
        return v.strip()


class PacksIn(BaseModel):
    packs: list[PackIn] = Field(max_length=500)

    @field_validator("packs")
    @classmethod
    def _unique(cls, v: list[PackIn]) -> list[PackIn]:
        numbers = [p.number for p in v]
        if len(numbers) != len(set(numbers)):
            raise ValueError("Each voice pack number may appear only once.")
        return v


class RobotCreateIn(BaseModel):
    name: str = Field(min_length=2, max_length=60)
    rate_limit_per_minute: int = Field(default=60, ge=0, le=100000)


class RobotUpdateIn(BaseModel):
    enabled: bool | None = None
    rate_limit_per_minute: int | None = Field(default=None, ge=0, le=100000)


class RobotOut(BaseModel):
    id: int
    name: str
    key_prefix: str
    enabled: bool
    rate_limit_per_minute: int
    requests_total: int
    tokens_total: int
    last_seen_at: datetime | None = None
    created_at: datetime


class RobotCreatedOut(RobotOut):
    api_key: str  # shown ONLY here, once


# ---------------------------------------------------------------- robot side
@router.get("/ping")
def ping(auth: tuple[RobotDevice, User] = Depends(get_robot), db: Session = Depends(get_db)) -> dict:
    device, _ = auth
    robot_service.touch(db, device)
    return {"ok": True, "robot": device.name}


@router.get("/voice-packs", response_model=list[PackOut])
def robot_voice_packs(auth: tuple[RobotDevice, User] = Depends(get_robot), db: Session = Depends(get_db)):
    return robot_service.list_packs(db)


@router.post("/hear", response_model=HearOut)
def hear(
    body: HearIn,
    auth: tuple[RobotDevice, User] = Depends(get_robot),
    db: Session = Depends(get_db),
    llm: LLMRouter = Depends(get_llm_router),
) -> dict:
    device, owner = auth
    return robot_service.hear(db, device, owner, llm, body.text, body.lang)


# ---------------------------------------------------------------- owner side
@admin_router.get("/robots", response_model=list[RobotOut])
def list_robots(admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    rows = db.scalars(select(RobotDevice).order_by(RobotDevice.id)).all()
    return [robot_service.device_view(r) for r in rows]


@admin_router.post("/robots", response_model=RobotCreatedOut, status_code=status.HTTP_201_CREATED)
def create_robot(body: RobotCreateIn, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    device, key = robot_service.create_device(db, admin, body.name, body.rate_limit_per_minute)
    return {**robot_service.device_view(device), "api_key": key}


@admin_router.patch("/robots/{robot_id}", response_model=RobotOut)
def update_robot(
    robot_id: int, body: RobotUpdateIn, admin: User = Depends(require_admin), db: Session = Depends(get_db)
):
    device = robot_service.get_device(db, robot_id)
    if body.enabled is not None:
        device.enabled = body.enabled
    if body.rate_limit_per_minute is not None:
        device.rate_limit_per_minute = body.rate_limit_per_minute
    db.commit()
    return robot_service.device_view(device)


@admin_router.post("/robots/{robot_id}/rotate-key", response_model=RobotCreatedOut)
def rotate_robot_key(robot_id: int, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    device = robot_service.get_device(db, robot_id)
    key = robot_service.rotate_key(db, admin, device)
    return {**robot_service.device_view(device), "api_key": key}


@admin_router.delete("/robots/{robot_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_robot(robot_id: int, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    robot_service.delete_device(db, admin, robot_service.get_device(db, robot_id))
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@admin_router.get("/voice-packs", response_model=list[PackOut])
def admin_voice_packs(admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    return robot_service.list_packs(db)


@admin_router.put("/voice-packs", response_model=list[PackOut])
def replace_voice_packs(body: PacksIn, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    return robot_service.replace_packs(db, admin, [p.model_dump() for p in body.packs])


@admin_router.delete("/voice-packs/{number}", status_code=status.HTTP_204_NO_CONTENT)
def delete_voice_pack(number: int, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    robot_service.delete_pack(db, admin, number)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
