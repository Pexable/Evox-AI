"""One chat turn: quota check -> ask the AI -> save both messages -> record real usage."""
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.core.timeutil import utcnow
from app.db.models import Conversation, Message, User
from app.schemas import UsageOut
from app.services import quota_service
from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.router import LLMRouter

SYSTEM_PROMPT = (
    "You are EVOX AI (Evolving Virtual Intelligence), a helpful personal assistant inside a "
    "mobile app. Reply in the same language the user writes in (Bengali or English). "
    "Be clear, practical and concise. In this version you can only chat: you cannot book "
    "tickets, make payments, control the phone or any robot. Never claim that you did an "
    "action you cannot do. If you are not sure about something, say so."
)


def get_conversation(db: Session, user: User, conversation_id: int) -> Conversation:
    conv = db.get(Conversation, conversation_id)
    if conv is None or conv.user_id != user.id:
        raise api_error(404, "not_found", "Conversation not found.")
    return conv


def send_message(
    db: Session,
    user: User,
    router: LLMRouter,
    text: str,
    conversation_id: int | None,
) -> tuple[Conversation, Message, UsageOut]:
    settings = get_settings()
    quota_service.check(db, user)

    conv = get_conversation(db, user, conversation_id) if conversation_id is not None else None

    history: list[Message] = []
    if conv is not None:
        rows = db.scalars(
            select(Message)
            .where(Message.conversation_id == conv.id)
            .order_by(Message.id.desc())
            .limit(settings.chat_history_messages)
        ).all()
        history = list(reversed(rows))

    turns = [ChatTurn(m.role, m.content) for m in history] + [ChatTurn("user", text)]
    try:
        result = router.generate(SYSTEM_PROMPT, turns)
    except LLMError as exc:
        # Nothing is saved and no usage is charged when the AI fails.
        raise api_error(exc.status_code, exc.code, exc.message)

    if conv is None:
        title = " ".join(text.split())[:60] or "New chat"
        conv = Conversation(user_id=user.id, title=title)
        db.add(conv)
        db.flush()

    db.add(
        Message(
            conversation_id=conv.id,
            role="user",
            content=text,
            tokens=result.prompt_tokens,
        )
    )
    reply = Message(
        conversation_id=conv.id,
        role="assistant",
        content=result.text,
        tokens=result.completion_tokens,
        provider=result.provider,
    )
    db.add(reply)
    conv.updated_at = utcnow()
    db.flush()

    usage = quota_service.record(db, user, requests=1, tokens=result.total_tokens)
    db.refresh(reply)
    return conv, reply, usage


def delete_conversation(db: Session, conv: Conversation) -> None:
    db.execute(delete(Message).where(Message.conversation_id == conv.id))
    db.delete(conv)
    db.commit()
