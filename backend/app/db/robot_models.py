"""Tables for robot devices (Muku) and their pre-recorded voice packs."""
from datetime import datetime

from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.models import utcnow
from app.db.session import Base


class RobotDevice(Base):
    """One robot. The API key is never stored: only its SHA-256 hash and a short prefix."""

    __tablename__ = "robot_devices"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    name: Mapped[str] = mapped_column(String(60), unique=True, nullable=False)
    key_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    key_prefix: Mapped[str] = mapped_column(String(16), nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    # Safety brake against a robot that hears its own voice and talks to itself. 0 = no limit.
    rate_limit_per_minute: Mapped[int] = mapped_column(Integer, default=60, nullable=False)
    owner_user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    conversation_id: Mapped[int | None] = mapped_column(Integer, nullable=True)
    requests_total: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    tokens_total: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, nullable=False
    )
    last_seen_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class RobotVoicePack(Base):
    """A recorded line the robot can play by number. EVOX picks the number that fits."""

    __tablename__ = "robot_voice_packs"

    number: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    label: Mapped[str] = mapped_column(String(80), nullable=False)
    # What the recording says / when to use it. The AI reads this to choose.
    meaning: Mapped[str] = mapped_column(String(300), default="", nullable=False)
