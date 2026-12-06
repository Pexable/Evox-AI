"""👍/👎 on EVOX answers. A 👎 with a correction becomes a saved "lesson" the user can see,
edit and delete in the Memory page. Nothing is learned in secret."""
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import api_error
from app.db.models import Conversation, Message, MessageFeedback, User
from app.services import audit, memory_service

LESSON_CATEGORY = "lesson"


def _assistant_message(db: Session, user: User, message_id: int) -> Message:
    msg = db.scalar(
        select(Message)
        .join(Conversation, Conversation.id == Message.conversation_id)
        .where(Message.id == message_id, Conversation.user_id == user.id)
    )
    if msg is None:
        raise api_error(404, "message_not_found", "No such message.")
    if msg.role != "assistant":
        raise api_error(422, "not_an_answer", "Only EVOX's answers can be rated.")
    return msg


def _question_before(db: Session, msg: Message) -> str:
    asked = db.scalar(
        select(Message)
        .where(
            Message.conversation_id == msg.conversation_id,
            Message.id < msg.id,
            Message.role == "user",
        )
        .order_by(Message.id.desc())
        .limit(1)
    )
    return (asked.content if asked else "").strip()


def _why_not_saved(db: Session, user_id: int, text: str) -> str:
    if not memory_service.is_learning_enabled(db, user_id):
        return "learning_off"
    if memory_service.looks_sensitive(text):
        return "sensitive"
    if memory_service.is_full(db, user_id):
        return "memory_full"
    return "duplicate"


def record(
    db: Session, user: User, message_id: int, rating: int, correction: str | None
) -> dict:
    """Saves the rating. Returns {rating, lesson_saved, lesson_id, reason}."""
    msg = _assistant_message(db, user, message_id)
    correction = (correction or "").strip() or None

    row = db.scalar(
        select(MessageFeedback).where(
            MessageFeedback.user_id == user.id, MessageFeedback.message_id == msg.id
        )
    )
    if row is None:
        row = MessageFeedback(user_id=user.id, message_id=msg.id, rating=rating)
        db.add(row)
    row.rating = rating
    row.correction = correction if rating < 0 else None

    lesson_id: int | None = None
    reason: str | None = None
    if rating < 0 and correction:
        question = _question_before(db, msg)
        content = (
            f"যখন ব্যবহারকারী জিজ্ঞেস করে «{question[:150]}» (বা এর কাছাকাছি কিছু), তখন: {correction}"
            if question
            else f"ব্যবহারকারীর সংশোধন: {correction}"
        )
        title = f"শেখানো: {(question or correction)[:60]}"
        existing = (
            memory_service.get_memory_for_user(db, user.id, row.memory_id) if row.memory_id else None
        )
        if existing is not None:
            memory_service.update_memory(db, existing, title=title, content=content)
            lesson_id = existing.id
        else:
            saved = memory_service.save_learned(
                db,
                user.id,
                category=LESSON_CATEGORY,
                title=title,
                content=content,
                source="feedback",
                is_confirmed=True,  # the user wrote the correction themselves
            )
            if saved is not None:
                lesson_id = saved.id
                row.memory_id = saved.id
            else:
                reason = _why_not_saved(db, user.id, content)
    audit.log_event(db, user.email, "feedback.up" if rating > 0 else "feedback.down", target=str(msg.id))
    db.commit()
    return {
        "rating": rating,
        "lesson_saved": lesson_id is not None,
        "lesson_id": lesson_id,
        "reason": reason,
    }


def ratings_for_conversation(db: Session, user: User, conversation_id: int) -> dict[int, int]:
    """{message_id: rating} for the messages of one of the user's own chats."""
    conv = db.scalar(
        select(Conversation).where(Conversation.id == conversation_id, Conversation.user_id == user.id)
    )
    if conv is None:
        raise api_error(404, "conversation_not_found", "No such conversation.")
    rows = db.execute(
        select(MessageFeedback.message_id, MessageFeedback.rating)
        .join(Message, Message.id == MessageFeedback.message_id)
        .where(MessageFeedback.user_id == user.id, Message.conversation_id == conv.id)
    ).all()
    return {mid: rating for mid, rating in rows}
