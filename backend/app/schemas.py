from datetime import datetime
from typing import Annotated, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, EmailStr, Field, StringConstraints

Email = Annotated[EmailStr, AfterValidator(lambda v: v.strip().lower())]
Password = Annotated[str, Field(min_length=8, max_length=128)]


class RegisterIn(BaseModel):
    email: Email
    password: Password


class LoginIn(BaseModel):
    email: Email
    password: str = Field(min_length=1, max_length=128)


class RefreshIn(BaseModel):
    refresh_token: str = Field(min_length=10, max_length=512)


class ChangePasswordIn(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: Password


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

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
    # True for the owner/admin: limits are not enforced, usage is only counted.
    unlimited: bool = False


class MeOut(BaseModel):
    user: UserOut
    usage: UsageOut


class PingOut(BaseModel):
    message: str
    usage: UsageOut


# ---- admin ----
class AllowedEmailIn(BaseModel):
    email: Email
    note: str | None = Field(default=None, max_length=255)


class AllowedEmailOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str
    note: str | None
    invited_by: str
    created_at: datetime


class AdminUserOut(UserOut):
    requests_today: int = 0
    tokens_today: int = 0


class AdminUserUpdate(BaseModel):
    status: Literal["active", "suspended"] | None = None
    daily_request_limit: int | None = Field(default=None, ge=0, le=10_000_000)
    daily_token_limit: int | None = Field(default=None, ge=0, le=1_000_000_000)


class AuditOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    actor_email: str
    action: str
    target: str | None
    detail: str | None
    created_at: datetime


# ---- chat ----
ChatText = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=20000)]


class ChatIn(BaseModel):
    message: ChatText
    conversation_id: int | None = None


class MessageOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    role: str
    content: str
    created_at: datetime


class ConversationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    title: str
    updated_at: datetime


class ChatOut(BaseModel):
    conversation_id: int
    title: str
    reply: MessageOut
    usage: UsageOut


# ---- admin: system info ----
class ProviderOut(BaseModel):
    name: str
    configured: bool
    model: str | None = None


class SystemOut(BaseModel):
    app_name: str
    providers: list[ProviderOut]
