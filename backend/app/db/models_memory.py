from datetime import datetime, timezone
from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class UserMemory(Base):
    __tablename__ = "user_memories"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    # category: "preference" (পছন্দ), "dislike" (অপছন্দ), "project" (প্রজেক্ট/কাজ), "note" (সাধারণ নোট)
    category: Mapped[str] = mapped_column(String(32), default="preference", nullable=False)
    title: Mapped[str] = mapped_column(String(120), nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    # source: "manual" (ইউজার নিজে যোগ করেছে), "chat_learned" (চ্যাট থেকে শিখেছে)
    source: Mapped[str] = mapped_column(String(32), default="manual", nullable=False)
    # ইউজার কনফার্ম করলে বা নিজে লিখলে True; AI অনুমান করে সেভ করলে False রেখে রিভিউ নেওয়া যায়
    is_confirmed: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )
