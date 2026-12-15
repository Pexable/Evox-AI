"""Robot (Muku) brain: device keys, voice packs, and one "hear -> answer" step."""
from __future__ import annotations

import hashlib
import secrets
import threading
import time
from collections import defaultdict, deque
from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import Conversation, Message, User
from app.db.robot_models import RobotDevice, RobotVoicePack
from app.services import audit, memory_service
from app.services import robot_reply as rr
from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.router import LLMRouter

KEY_PREFIX = "evx_dev_"


# ------------------------------------------------------------------ keys
def new_key() -> str:
    return KEY_PREFIX + secrets.token_urlsafe(32)


def hash_key(key: str) -> str:
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


# ------------------------------------------------------------------ per-device rate limit
class _MinuteLimiter:
    def __init__(self) -> None:
        self._hits: dict[str, deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def allow(self, key: str, limit: int) -> bool:
        if limit <= 0:
            return True
        now = time.monotonic()
        with self._lock:
            q = self._hits[key]
            while q and now - q[0] > 60:
                q.popleft()
            if len(q) >= limit:
                return False
            q.append(now)
            return True


rate_limiter = _MinuteLimiter()


# ------------------------------------------------------------------ devices (owner)
def create_device(db: Session, admin: User, name: str, rate_limit: int) -> tuple[RobotDevice, str]:
    name = name.strip()
    if db.scalar(select(RobotDevice).where(RobotDevice.name == name)):
        raise api_error(409, "robot_exists", "A robot with this name already exists.")
    key = new_key()
    device = RobotDevice(
        name=name,
        key_hash=hash_key(key),
        key_prefix=key[:12],
        rate_limit_per_minute=rate_limit,
        owner_user_id=admin.id,
    )
    db.add(device)
    audit.log_event(db, admin.email, "robot.create", target=name)
    db.commit()
    db.refresh(device)
    return device, key


def get_device(db: Session, device_id: int) -> RobotDevice:
    device = db.get(RobotDevice, device_id)
    if device is None:
        raise api_error(404, "robot_not_found", "Robot not found.")
    return device


def rotate_key(db: Session, admin: User, device: RobotDevice) -> str:
    key = new_key()
    device.key_hash, device.key_prefix = hash_key(key), key[:12]
    audit.log_event(db, admin.email, "robot.rotate_key", target=device.name)
    db.commit()
    return key


def delete_device(db: Session, admin: User, device: RobotDevice) -> None:
    audit.log_event(db, admin.email, "robot.delete", target=device.name)
    db.delete(device)
    db.commit()


def authenticate(db: Session, key: str) -> tuple[RobotDevice, User]:
    """The robot's key -> device and owner. Raises 401/403 with clear messages."""
    if not key.startswith(KEY_PREFIX):
        raise api_error(401, "invalid_robot_key", "This is not a robot key.")
    device = db.scalar(select(RobotDevice).where(RobotDevice.key_hash == hash_key(key)))
    if device is None:
        raise api_error(401, "invalid_robot_key", "The robot key is wrong or was replaced.")
    if not device.enabled:
        raise api_error(403, "robot_disabled", "This robot is switched off by the owner.")
    owner = db.get(User, device.owner_user_id)
    if owner is None or owner.status != "active":
        raise api_error(403, "robot_disabled", "The owner account is not active.")
    return device, owner


# ------------------------------------------------------------------ voice packs
def list_packs(db: Session) -> list[RobotVoicePack]:
    return list(db.scalars(select(RobotVoicePack).order_by(RobotVoicePack.number)).all())


def replace_packs(db: Session, admin: User, items: list[dict]) -> list[RobotVoicePack]:
    for row in list_packs(db):
        db.delete(row)
    db.flush()
    for item in items:
        db.add(RobotVoicePack(number=item["number"], label=item["label"], meaning=item["meaning"]))
    audit.log_event(db, admin.email, "robot.voice_packs", detail=f"{len(items)} packs")
    db.commit()
    return list_packs(db)


def delete_pack(db: Session, admin: User, number: int) -> None:
    row = db.get(RobotVoicePack, number)
    if row is None:
        raise api_error(404, "voice_pack_not_found", "That voice pack number is not in the list.")
    db.delete(row)
    audit.log_event(db, admin.email, "robot.voice_pack_delete", target=str(number))
    db.commit()


# ------------------------------------------------------------------ hear -> answer
def _conversation(db: Session, device: RobotDevice, owner: User) -> Conversation:
    conv = db.get(Conversation, device.conversation_id) if device.conversation_id else None
    if conv is None or conv.user_id != owner.id:
        conv = Conversation(user_id=owner.id, title=f"🤖 {device.name}"[:120])
        db.add(conv)
        db.flush()
        device.conversation_id = conv.id
    return conv


def _history(db: Session, conv: Conversation, limit: int) -> list[ChatTurn]:
    rows = db.scalars(
        select(Message).where(Message.conversation_id == conv.id).order_by(Message.id.desc()).limit(limit)
    ).all()
    turns = [ChatTurn(role=m.role, content=m.content) for m in reversed(rows)]
    while turns and turns[0].role != "user":
        turns.pop(0)
    return turns


def hear(
    db: Session, device: RobotDevice, owner: User, llm: LLMRouter, text: str, lang: str | None
) -> dict:
    """The robot heard `text`. Returns what it should do: play a voice pack number or speak text.

    Robot traffic is not counted against the owner's daily chat limit (the robot is "unlimited").
    The per-minute safety brake on the device still applies."""
    spoken = " ".join(text.split())
    if not spoken:
        raise api_error(422, "empty_text", "Nothing was heard.")
    if not rate_limiter.allow(f"{device.id}:{device.key_hash}", device.rate_limit_per_minute):
        raise api_error(
            429,
            "robot_rate_limited",
            "The robot is sending too fast. Wait a moment (check that it is not hearing its own voice).",
        )

    s = get_settings()
    conv = _conversation(db, device, owner)
    turns = _history(db, conv, s.robot_history_messages) + [ChatTurn(role="user", content=spoken)]
    packs = list_packs(db)
    catalog = {p.number: rr.Pack(p.number, p.label, p.meaning) for p in packs}
    memory = memory_service.build_memory_system_block(db, user_id=owner.id, query=spoken)
    system = rr.build_system_prompt(device.name, list(catalog.values()), memory, lang)

    try:
        result = llm.generate(system, turns)
    except LLMError as exc:
        raise api_error(exc.status_code, exc.code, exc.message)

    reply, number = rr.parse_robot_reply(result.text, catalog)
    if not reply and number is None:
        reply = "দুঃখিত, আমি বুঝতে পারিনি। আবার বলবেন?"

    db.add(Message(conversation_id=conv.id, role="user", content=spoken))
    shown = reply + (f" [ভয়েস প্যাক {number}]" if number is not None else "")
    db.add(Message(conversation_id=conv.id, role="assistant", content=shown))
    conv.updated_at = datetime.now(timezone.utc)
    device.requests_total += 1
    device.tokens_total += result.total_tokens
    device.last_seen_at = datetime.now(timezone.utc)
    db.commit()

    play = "voice_pack" if number is not None else ("text" if reply else "none")
    return {"play": play, "voice_pack": number, "reply": reply, "provider": result.provider}


def touch(db: Session, device: RobotDevice) -> None:
    device.last_seen_at = datetime.now(timezone.utc)
    db.commit()


def device_view(device: RobotDevice) -> dict:
    return {
        "id": device.id, "name": device.name, "key_prefix": device.key_prefix + "…",
        "enabled": device.enabled, "rate_limit_per_minute": device.rate_limit_per_minute,
        "requests_total": device.requests_total, "tokens_total": device.tokens_total,
        "last_seen_at": device.last_seen_at, "created_at": device.created_at,
    }
