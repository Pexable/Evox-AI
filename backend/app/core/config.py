"""Application settings, loaded from environment variables / .env file."""
from functools import lru_cache

from pydantic import EmailStr, Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_name: str = "EVOX AI"

    # Owner account. It is created automatically at startup and is the ONLY admin.
    admin_email: EmailStr
    admin_password: str = Field(min_length=10)

    # Secret used to sign JWT access tokens. Keep it only on the server.
    jwt_secret: str = Field(min_length=32)
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = Field(default=30, ge=1)
    refresh_token_days: int = Field(default=30, ge=1)

    database_url: str = "sqlite:///./evox.db"
    auto_create_tables: bool = True

    default_daily_request_limit: int = Field(default=100, ge=0)
    default_daily_token_limit: int = Field(default=100_000, ge=0)

    login_max_attempts: int = Field(default=5, ge=1)
    login_window_seconds: int = Field(default=300, ge=1)

    # Comma separated list of allowed browser origins (only needed for a web admin page).
    cors_origins: str = ""

    @field_validator("admin_email")
    @classmethod
    def _lower_email(cls, v: str) -> str:
        return str(v).strip().lower()


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]
