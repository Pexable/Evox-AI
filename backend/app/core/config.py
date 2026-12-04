from pydantic_settings import BaseSettings, SettingsConfigDict
from typing import List


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    EVOX_ENV: str = "development"
    EVOX_SECRET_KEY: str = "dev-secret-key-change-in-prod"
    EVOX_DB_PATH: str = "evox.db"
    ADMIN_EMAILS: str = "owner@evox.ai"
    DEFAULT_DAILY_QUOTA: int = 200

    GEMINI_API_KEY: str = ""
    GEMINI_MODEL: str = "gemini-2.5-flash"

    ANTHROPIC_API_KEY: str = ""
    ANTHROPIC_MODEL: str = "claude-3-5-sonnet-latest"

    OPENAI_API_KEY: str = ""
    OPENAI_MODEL: str = "gpt-4o-mini"

    UNITX_MQTT_BROKER: str = "mqtt://localhost:1883"
    UNITX_TOPIC_PREFIX: str = "evox/unitx"

    @property
    def admin_email_list(self) -> List[str]:
        return [e.strip().lower() for e in self.ADMIN_EMAILS.split(",") if e.strip()]


settings = Settings()
