from pydantic import BaseModel, Field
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
