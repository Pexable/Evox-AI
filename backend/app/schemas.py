from pydantic import BaseModel, Field, field_validator
from typing import Any, Dict, List, Optional


class LoginRequest(BaseModel):
    email: str


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    email: str
    role: str
    daily_quota: int
    used_today: int


class ChatRequest(BaseModel):
    message: str = Field(..., min_length=1)
    preferred_provider: Optional[str] = None
    autonomous_mode: bool = False
    context: Dict[str, Any] = Field(default_factory=dict)


class ChatResponse(BaseModel):
    reply: str
    provider_used: str
    model_used: str
    planned_steps: List[Dict[str, Any]] = Field(default_factory=list)
    requires_confirmation: bool = False
    learned_memories: List[str] = Field(default_factory=list)
    remaining_quota: int


class TripPlanRequest(BaseModel):
    destination: str = "Cox's Bazar"
    travelers: int = 2
    days: int = 3
    budget_bdt: int = 25000
    transport_preference: str = "bus_or_train"
    seat_preference: str = "window_and_legroom"


class AdminUserUpsertRequest(BaseModel):
    email: str = Field(..., min_length=3)
    role: str = "user"
    allowed: bool = True
    suspended: bool = False
    daily_quota: int = Field(default=200, ge=0)
    reset_usage: bool = False


class AdminUserPatchRequest(BaseModel):
    role: Optional[str] = None
    allowed: Optional[bool] = None
    suspended: Optional[bool] = None
    daily_quota: Optional[int] = Field(default=None, ge=0)
    reset_usage: bool = False


class DynamicToolUpsertRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=64, pattern=r"^[a-zA-Z0-9_-]+$")
    description: str = Field(..., min_length=4)
    endpoint_url: str = Field(..., min_length=3)
    method: str = "POST"
    headers_json: Dict[str, str] = Field(default_factory=dict)
    parameters_schema: Dict[str, Any] = Field(default_factory=dict)
    required_permission: Optional[str] = None
    enabled: bool = True


class DynamicToolPatchRequest(BaseModel):
    description: Optional[str] = None
    endpoint_url: Optional[str] = None
    method: Optional[str] = None
    headers_json: Optional[Dict[str, str]] = None
    parameters_schema: Optional[Dict[str, Any]] = None
    required_permission: Optional[str] = None
    enabled: Optional[bool] = None


class ToolExecuteRequest(BaseModel):
    arguments: Dict[str, Any] = Field(default_factory=dict)


class RoboticsCommandRequest(BaseModel):
    robot_id: str = "unitx-01"
    action: str
    payload: Dict[str, Any] = Field(default_factory=dict)
    manual_override: bool = False


class RoboticsTelemetryRequest(BaseModel):
    robot_id: str = "unitx-01"
    battery_pct: float = 100.0
    imu_roll: float = 0.0
    imu_pitch: float = 0.0
    imu_yaw: float = 0.0
    obstacle_distance_cm: Optional[float] = None
    camera_active: bool = False
    health_status: str = "OK"

# ---------------------------------------------------------------------------
# Schemas for the modular SQLAlchemy/FastAPI application (v5.2+).
# The legacy request models above remain for backwards compatibility.
# ---------------------------------------------------------------------------
from datetime import datetime


class ORMModel(BaseModel):
    model_config = {"from_attributes": True}


class LoginIn(BaseModel):
    email: str = Field(..., min_length=3, max_length=255)
    password: str = Field(..., min_length=1, max_length=256)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.strip().lower()


class RegisterIn(BaseModel):
    email: str = Field(..., min_length=3, max_length=255)
    password: str = Field(..., min_length=8, max_length=256)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.strip().lower()


class RefreshIn(BaseModel):
    refresh_token: str = Field(..., min_length=20)


class UserOut(ORMModel):
    id: int
    email: str
    role: str
    status: str
    daily_request_limit: int
    daily_token_limit: int
    created_at: datetime
    last_login_at: datetime | None = None


class TokenOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


class UsageOut(BaseModel):
    requests_today: int
    tokens_today: int
    daily_request_limit: int
    daily_token_limit: int
    requests_remaining: int
    tokens_remaining: int
    unlimited: bool = False


class MeOut(BaseModel):
    user: UserOut
    usage: UsageOut


class ChangePasswordIn(BaseModel):
    current_password: str = Field(..., min_length=1, max_length=256)
    new_password: str = Field(..., min_length=8, max_length=256)


class PingOut(BaseModel):
    message: str
    usage: UsageOut


class ChatIn(BaseModel):
    message: str = Field(..., min_length=1, max_length=12000)
    conversation_id: int | None = None

    @field_validator("message")
    @classmethod
    def trim_message(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Message cannot be empty.")
        return cleaned


class MessageOut(ORMModel):
    id: int
    role: str
    content: str
    created_at: datetime


class ConversationOut(ORMModel):
    id: int
    title: str
    created_at: datetime
    updated_at: datetime


class ChatOut(BaseModel):
    conversation_id: int
    title: str
    reply: MessageOut
    usage: UsageOut


class AdminUserOut(ORMModel):
    id: int
    email: str
    role: str
    status: str
    daily_request_limit: int
    daily_token_limit: int
    created_at: datetime
    last_login_at: datetime | None = None
    requests_today: int = 0
    tokens_today: int = 0


class AdminUserUpdate(BaseModel):
    status: str | None = None
    daily_request_limit: int | None = Field(default=None, ge=0)
    daily_token_limit: int | None = Field(default=None, ge=0)


class AllowedEmailIn(BaseModel):
    email: str = Field(..., min_length=3, max_length=255)
    note: str | None = Field(default=None, max_length=255)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.strip().lower()


class AllowedEmailOut(ORMModel):
    id: int
    email: str
    note: str | None = None
    invited_by: str | None = None
    created_at: datetime


class AuditOut(ORMModel):
    id: int
    actor_email: str | None = None
    action: str
    target: str | None = None
    detail: str | None = None
    created_at: datetime


class ProviderOut(BaseModel):
    name: str
    configured: bool
    model: str | None = None


class SystemOut(BaseModel):
    app_name: str
    providers: list[ProviderOut]
