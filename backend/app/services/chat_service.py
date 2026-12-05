from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import Conversation, Message, User
from app.services import contact_tool, memory_service, prompts, quota_service, reply_cleanup
from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.router import LLMRouter

DEFAULT_SYSTEM_PROMPT = prompts.ROLE_PROMPT
PHONE_TOOLS_PROMPT = prompts.PHONE_TOOLS_PROMPT


def get_conversation(db: Session, user: User, conversation_id: int) -> Conversation:
    conv = db.scalar(
        select(Conversation).where(
            Conversation.id == conversation_id,
            Conversation.user_id == user.id,
        )
    )
    if conv is None:
        raise api_error(404, "conversation_not_found", "Conversation not found.")
    return conv


def delete_conversation(db: Session, conv: Conversation) -> None:
    db.delete(conv)
    db.commit()


def _load_turns(db: Session, conv: Conversation) -> list[ChatTurn]:
    limit = get_settings().chat_history_messages
    rows = db.scalars(
        select(Message)
        .where(Message.conversation_id == conv.id)
        .order_by(Message.id.desc())
        .limit(limit)
    ).all()
    turns = [ChatTurn(role=m.role, content=m.content) for m in reversed(rows)]
    while turns and turns[0].role != "user":
        turns.pop(0)
    return turns


def send_message(
    db: Session,
    user: User,
    llm: LLMRouter,
    message: str,
    conversation_id: int | None,
):
    cleaned = message.strip()
    if not cleaned:
        raise api_error(422, "empty_message", "Message cannot be empty.")

    quota_service.check(db, user)

    conv = None
    turns: list[ChatTurn] = []
    if conversation_id is not None:
        conv = get_conversation(db, user, conversation_id)
        turns = _load_turns(db, conv)
    turns.append(ChatTurn(role="user", content=cleaned))

    base_prompt = f"{DEFAULT_SYSTEM_PROMPT}\n\n{PHONE_TOOLS_PROMPT}"
    mem_block = memory_service.build_memory_system_block(db, user_id=user.id)
    system = f"{base_prompt}\n\n{mem_block}".strip() if mem_block else base_prompt

    try:
        result = llm.generate(system, turns)
    except LLMError as exc:
        raise api_error(exc.status_code, exc.code, exc.message)

    if conv is None:
        lines = cleaned.splitlines()
        title = (lines[0][:60] if lines else "") or "New Chat"
        conv = Conversation(user_id=user.id, title=title)
        db.add(conv)
        db.flush()

    db.add(Message(conversation_id=conv.id, role="user", content=cleaned))
    # Never let the AI claim a call it cannot make (see contact_tool.sanitize_reply).
    clean_text = reply_cleanup.strip_leaked_labels(result.text)
    reply_text = contact_tool.sanitize_reply(clean_text) or clean_text
    reply = Message(conversation_id=conv.id, role="assistant", content=reply_text)
    db.add(reply)
    conv.updated_at = datetime.now(timezone.utc)
    db.flush()

    usage = quota_service.record(db, user, requests=1, tokens=result.total_tokens)

    extracted = memory_service.extract_explicit_memory_from_message(cleaned)
    if extracted:
        category, mem_title, content = extracted
        # The user said "remember ..." themselves, so it is saved as confirmed.
        # save_learned skips it when learning is off, it looks secret, or it is a duplicate.
        memory_service.save_learned(
            db,
            user.id,
            category=category,
            title=mem_title,
            content=content,
            source="chat_learned",
            is_confirmed=True,
        )

    db.refresh(conv)
    db.refresh(reply)
    return conv, reply, usage


def record_contact_result(db: Session, user: User, conversation_id: int, response: dict) -> None:
    """Saves the real result of a contact search in the chat history.

    The next AI turn then sees the truth ("not found, no call started") instead of its own
    earlier words, so it cannot keep pretending.
    """
    conv = get_conversation(db, user, conversation_id)
    db.add(
        Message(conversation_id=conv.id, role="assistant", content=str(response["user_message_bn"]))
    )
    conv.updated_at = datetime.now(timezone.utc)
    db.commit()
