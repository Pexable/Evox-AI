from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.models import Conversation, Message, User
from app.services import memory_service, quota_service
from app.services.llm.base import ChatTurn
from app.services.llm.router import LLMRouter

DEFAULT_SYSTEM_PROMPT = (
    "You are EVOX AI, a helpful, clear, and practical assistant. "
    "Answer concisely and accurately in the user's language."
)


def _get_or_create_conversation(
    db: Session,
    user_id: int,
    conversation_id: int | None,
    first_message: str,
) -> Conversation:
    if conversation_id is not None:
        stmt = select(Conversation).where(
            Conversation.id == conversation_id,
            Conversation.user_id == user_id,
        )
        conv = db.scalar(stmt)
        if not conv:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail={"code": "conversation_not_found", "message": "Conversation not found."},
            )
        return conv

    title = first_message.strip().splitlines()[0][:60] or "New Chat"
    conv = Conversation(user_id=user_id, title=title)
    db.add(conv)
    db.flush()
    return conv


def send_chat_message(
    db: Session,
    current_user: User,
    message: str,
    conversation_id: int | None,
    router: LLMRouter,
) -> dict:
    cleaned = message.strip()
    if not cleaned:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={"code": "empty_message", "message": "Message cannot be empty."},
        )

    quota_service.check_user_quota(db, current_user)

    conv = _get_or_create_conversation(
        db=db,
        user_id=current_user.id,
        conversation_id=conversation_id,
        first_message=cleaned,
    )

    history_stmt = (
        select(Message)
        .where(Message.conversation_id == conv.id)
        .order_by(Message.id.asc())
    )
    existing_messages = list(db.scalars(history_stmt).all())

    turns: list[ChatTurn] = [
        ChatTurn(role=m.role, content=m.content) for m in existing_messages
    ]
    turns.append(ChatTurn(role="user", content=cleaned))

    mem_block = memory_service.build_memory_system_block(db, user_id=current_user.id)
    effective_system = (
        f"{DEFAULT_SYSTEM_PROMPT}\n\n{mem_block}".strip()
        if mem_block
        else DEFAULT_SYSTEM_PROMPT
    )

    result = router.generate(effective_system, turns)

    user_msg = Message(conversation_id=conv.id, role="user", content=cleaned)
    assistant_msg = Message(
        conversation_id=conv.id,
        role="assistant",
        content=result.text,
    )
    db.add(user_msg)
    db.add(assistant_msg)
    db.flush()

    usage = quota_service.record_usage(
        db=db,
        user=current_user,
        tokens_used=result.total_tokens,
    )

    extracted = memory_service.extract_explicit_memory_from_message(cleaned)
    if extracted:
        category, title, content = extracted
        memory_service.create_memory(
            db=db,
            user_id=current_user.id,
            category=category,
            title=title,
            content=content,
            source="chat_learned",
            is_confirmed=True,
        )

    db.commit()
    db.refresh(conv)
    db.refresh(assistant_msg)

    return {
        "conversation_id": conv.id,
        "title": conv.title,
        "reply": {
            "id": assistant_msg.id,
            "role": assistant_msg.role,
            "content": assistant_msg.content,
            "created_at": assistant_msg.created_at,
        },
        "usage": usage,
    }
