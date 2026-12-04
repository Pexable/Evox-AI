from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import Conversation, Message, User
from app.services import memory_service, quota_service
from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.router import LLMRouter

DEFAULT_SYSTEM_PROMPT = (
    "You are EVOX AI, a helpful, clear, and practical assistant. "
    "Answer concisely and accurately in the user's language."
)

# Phone actions. The app reads the tag at the end of the reply and runs it.
PHONE_TOOLS_PROMPT = (
    "You can also act on the user's phone. When the user clearly asks for one "
    "of these actions, write a short reply in the user's language and put "
    "exactly one action tag at the very end of the reply, in this format: "
    "[[action:TOOL|ARGUMENT]]. Available tools: "
    "play_song (ARGUMENT = song or video name, with the artist if known; the app finds it "
    "on YouTube and starts playing it. Use this when the user wants to hear or watch something), "
    "youtube_search (ARGUMENT = search words; only opens the YouTube search page), "
    "call_contact (ARGUMENT = the person's name as the user said it, plus the same name in the "
    "other script, separated by ' / ', for example 'Rabin / রবিন'. Give only the name itself: "
    "leave out words like ভাই, আপু, bhai, apu, sir. The app matches similar spellings in the "
    "user's contacts and asks the user to confirm before dialing. Only if a saved note "
    "says exactly what the spoken name means, use the contact name from that note; otherwise "
    "always use the name the user said), "
    "call (ARGUMENT = a phone number the user gave you; the app asks to confirm), "
    "web_search (ARGUMENT = search words), "
    "maps (ARGUMENT = place name or address), "
    "open_url (ARGUMENT = a full https link). "
    "Never invent phone numbers. Never use a tag unless the user asked for that action. "
    "For calls say you are preparing the call (the user still confirms); never say the call "
    "was already made. You cannot read the photo gallery, messages or other apps yet: if "
    "asked, say honestly that this ability is not added yet. "
    "Never mention the tag format to the user."
)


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
    reply = Message(conversation_id=conv.id, role="assistant", content=result.text)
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
