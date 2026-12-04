"""Central application settings for the EVOX API.

Environment variables are read once per process. Tests can clear the cached
instance with ``get_settings.cache_clear()`` when they need isolated settings.
"""
from functools import lru_cache
from typing import List

from pydantic import Field, computed_field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
        populate_by_name=True,
    )

    # Auth / security (aliases preserve the documented .env variable names).
    admin_email: str = Field("owner@evox.ai", validation_alias="ADMIN_EMAIL")
    admin_password: str = Field("change-this-owner-password", validation_alias="ADMIN_PASSWORD")
    jwt_secret: str = Field("dev-secret-key-change-in-production", validation_alias="JWT_SECRET")
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = Field(30, validation_alias="ACCESS_TOKEN_MINUTES")
    refresh_token_days: int = Field(30, validation_alias="REFRESH_TOKEN_DAYS")
    login_max_attempts: int = Field(5, validation_alias="LOGIN_MAX_ATTEMPTS")
    login_window_seconds: int = Field(300, validation_alias="LOGIN_WINDOW_SECONDS")

    # Database / quotas.
    database_url: str = Field("sqlite:///./evox.db", validation_alias="DATABASE_URL")
    auto_create_tables: bool = Field(True, validation_alias="AUTO_CREATE_TABLES")
    default_daily_request_limit: int = Field(200, validation_alias="DEFAULT_DAILY_REQUEST_LIMIT")
    default_daily_token_limit: int = Field(100_000, validation_alias="DEFAULT_DAILY_TOKEN_LIMIT")

    # Runtime limits and optional integrations.
    app_name: str = "EVOX AI"
    chat_history_messages: int = Field(20, validation_alias="CHAT_HISTORY_MESSAGES")
    max_message_chars: int = Field(4_000, validation_alias="MAX_MESSAGE_CHARS")
    voice_max_bytes: int = Field(3_000_000, validation_alias="VOICE_MAX_BYTES")
    memory_max_items: int = Field(100, validation_alias="MEMORY_MAX_ITEMS")
    memory_max_pending: int = Field(20, validation_alias="MEMORY_MAX_PENDING")
    llm_timeout_seconds: int = Field(45, validation_alias="LLM_TIMEOUT_SECONDS")
    voice_model: str = Field("gemini-2.5-flash", validation_alias="VOICE_MODEL")
    gemini_api_key: str = Field("", validation_alias="GEMINI_API_KEY")
    gemini_model: str = Field("gemini-2.5-flash", validation_alias="GEMINI_MODEL")
    claude_api_key: str = Field("", validation_alias="ANTHROPIC_API_KEY")
    claude_model: str = Field("claude-3-5-sonnet-latest", validation_alias="ANTHROPIC_MODEL")
    openai_api_key: str = Field("", validation_alias="OPENAI_API_KEY")
    openai_model: str = Field("gpt-4o-mini", validation_alias="OPENAI_MODEL")
    memory_ai_extraction: bool = Field(False, validation_alias="MEMORY_AI_EXTRACTION")
    youtube_api_key: str = Field("", validation_alias="YOUTUBE_API_KEY")

    # Backward-compatible settings used by the earlier v5 SQLite implementation.
    EVOX_ENV: str = Field("development", validation_alias="EVOX_ENV")
    EVOX_SECRET_KEY: str = Field("dev-secret-key-change-in-prod", validation_alias="EVOX_SECRET_KEY")
    EVOX_DB_PATH: str = Field("evox.db", validation_alias="EVOX_DB_PATH")
    ADMIN_EMAILS: str = Field("owner@evox.ai", validation_alias="ADMIN_EMAILS")
    DEFAULT_DAILY_QUOTA: int = Field(200, validation_alias="DEFAULT_DAILY_QUOTA")
    GEMINI_API_KEY: str = Field("", validation_alias="GEMINI_API_KEY")
    GEMINI_MODEL: str = Field("gemini-2.5-flash", validation_alias="GEMINI_MODEL")
    ANTHROPIC_API_KEY: str = Field("", validation_alias="ANTHROPIC_API_KEY")
    ANTHROPIC_MODEL: str = Field("claude-3-5-sonnet-latest", validation_alias="ANTHROPIC_MODEL")
    OPENAI_API_KEY: str = Field("", validation_alias="OPENAI_API_KEY")
    OPENAI_MODEL: str = Field("gpt-4o-mini", validation_alias="OPENAI_MODEL")
    UNITX_MQTT_BROKER: str = Field("mqtt://localhost:1883", validation_alias="UNITX_MQTT_BROKER")
    UNITX_TOPIC_PREFIX: str = Field("evox/unitx", validation_alias="UNITX_TOPIC_PREFIX")

    @property
    def admin_email_list(self) -> List[str]:
        emails = [self.admin_email, *self.ADMIN_EMAILS.split(",")]
        return list(dict.fromkeys(e.strip().lower() for e in emails if e.strip()))


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
