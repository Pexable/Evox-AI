"""Application settings, loaded from environment variables / .env file."""
from functools import lru_cache

from pydantic import AliasChoices, EmailStr, Field, field_validator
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

    # AI brains. Keys live ONLY on the server (.env). Leave empty to disable a brain.
    gemini_api_key: str = ""
    gemini_model: str = "gemini-3.5-flash-lite"
    # Optional extra brains. Take current model ids from each vendor's documentation.
    claude_api_key: str = Field(default="", validation_alias=AliasChoices("CLAUDE_API_KEY", "ANTHROPIC_API_KEY"))
    claude_model: str = Field(default="claude-haiku-5-5", validation_alias=AliasChoices("CLAUDE_MODEL", "ANTHROPIC_MODEL"))
    openai_api_key: str = ""
    openai_model: str = "gpt-4o-mini"
    llm_timeout_seconds: int = Field(default=60, ge=5)
    chat_history_messages: int = Field(default=20, ge=1, le=100)
    max_message_chars: int = Field(default=4000, ge=1)

    # YouTube Data API v3 key: lets "play this song" pick the exact video. Optional.
    youtube_api_key: str = ""

    # Voice (speech to text through the AI brain). Empty model = use the chat model.
    voice_model: str = ""
    voice_max_bytes: int = Field(default=3_000_000, ge=10_000)

    # Memory engine
    memory_ai_extraction: bool = True  # one extra small AI call to find likes/dislikes
    memory_max_items: int = Field(default=200, ge=1)
    memory_max_pending: int = Field(default=50, ge=1)

    # Extra tools (plugins). See docs/PLUGINS.md.
    tools_packs_dir: str = "tool_packs"  # *.evoxtool.json files here are installed at startup
    tools_max_installed: int = Field(default=50, ge=1)
    tools_in_prompt_max: int = Field(default=15, ge=1)
    tools_per_user_max: int = Field(default=10, ge=0)  # personal tools each user may add (0 = off)
    # False = server-side tools may only call PUBLIC https addresses. Turn on only for your own
    # robot/devices on a trusted home network (UNIT-X).
    tools_allow_private_network: bool = False

    # Robot (Muku) brain. The robot is not limited by the owner's daily chat quota; this is only
    # the number of earlier messages kept as context for each robot.
    robot_history_messages: int = Field(default=8, ge=1, le=50)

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
