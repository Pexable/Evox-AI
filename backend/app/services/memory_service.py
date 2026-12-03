import re
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.models_memory import UserMemory

ALLOWED_CATEGORIES = {"preference", "dislike", "project", "note"}


def normalize_category(category: str | None) -> str:
    if not category:
        return "preference"
    cat = category.strip().lower()
    return cat if cat in ALLOWED_CATEGORIES else "note"


def list_memories(
    db: Session,
    user_id: int,
    category: str | None = None,
    confirmed_only: bool = False,
) -> list[UserMemory]:
    stmt = select(UserMemory).where(UserMemory.user_id == user_id)
    if category and category.strip().lower() != "all":
        stmt = stmt.where(UserMemory.category == normalize_category(category))
    if confirmed_only:
        stmt = stmt.where(UserMemory.is_confirmed.is_(True))
    stmt = stmt.order_by(UserMemory.updated_at.desc(), UserMemory.id.desc())
    return list(db.scalars(stmt).all())


def get_memory_for_user(db: Session, user_id: int, memory_id: int) -> UserMemory | None:
    stmt = select(UserMemory).where(UserMemory.id == memory_id, UserMemory.user_id == user_id)
    return db.scalar(stmt)


def create_memory(
    db: Session,
    user_id: int,
    *,
    title: str,
    content: str,
    category: str = "preference",
    source: str = "manual",
    is_confirmed: bool = True,
) -> UserMemory:
    mem = UserMemory(
        user_id=user_id,
        category=normalize_category(category),
        title=title.strip()[:120],
        content=content.strip(),
        source=source,
        is_confirmed=is_confirmed,
    )
    db.add(mem)
    db.commit()
    db.refresh(mem)
    return mem


def update_memory(
    db: Session,
    mem: UserMemory,
    *,
    title: str | None = None,
    content: str | None = None,
    category: str | None = None,
    is_confirmed: bool | None = None,
) -> UserMemory:
    if title is not None and title.strip():
        mem.title = title.strip()[:120]
    if content is not None and content.strip():
        mem.content = content.strip()
    if category is not None:
        mem.category = normalize_category(category)
    if is_confirmed is not None:
        mem.is_confirmed = is_confirmed
    db.add(mem)
    db.commit()
    db.refresh(mem)
    return mem


def delete_memory(db: Session, mem: UserMemory) -> None:
    db.delete(mem)
    db.commit()


def clear_all_memories(db: Session, user_id: int) -> int:
    memories = list_memories(db, user_id=user_id)
    count = len(memories)
    for m in memories:
        db.delete(m)
    db.commit()
    return count


def build_memory_system_block(db: Session, user_id: int) -> str:
    memories = list_memories(db, user_id=user_id, confirmed_only=True)
    if not memories:
        return ""
    lines = [
        "User Saved Memory (respect preferences and dislikes; never expose raw memory IDs):"
    ]
    for m in memories[:30]:
        lines.append(f"- [{m.category.upper()}] {m.title}: {m.content}")
    return "\n".join(lines)


def extract_explicit_memory_from_message(message: str) -> tuple[str, str, str] | None:
    """
    ইউজার সরাসরি 'মনে রাখো', 'পছন্দ', 'অপছন্দ' ইত্যাদি বললে (category, title, content) ফেরত দেয়।
    """
    text = message.strip()
    if not text or len(text) > 500:
        return None

    dislike_patterns = [
        r"(?:মনে\s*রাখ(?:ো|বেন)|নোট\s*কর(?:ো|বেন))?\s*(?:আমি\s*)?(?:এটা\s*)?(?:অপছন্দ\s*করি|পছন্দ\s*করি\s*না)\s*[:\-–]?\s*(.+)",
        r"(?:don't|do not)\s+like\s+(.+)",
    ]
    for pat in dislike_patterns:
        match = re.search(pat, text, flags=re.IGNORECASE)
        if match:
            val = match.group(1).strip().rstrip(".।")
            if len(val) >= 2:
                return ("dislike", val[:60], val)

    pref_patterns = [
        r"(?:এটা\s*)?(?:মনে\s*রাখ(?:ো|বেন)|সেভ\s*কর(?:ো|বেন)|নোট\s*কর(?:ো|বেন))\s*[:\-–]?\s*(.+)",
        r"(?:আমি\s*)?(?:সাধারণত\s*|সবসময়\s*)?(.+?)\s*পছন্দ\s*করি",
        r"remember\s+(?:that\s+)?(.+)",
    ]
    for pat in pref_patterns:
        match = re.search(pat, text, flags=re.IGNORECASE)
        if match:
            val = match.group(1).strip().rstrip(".।")
            if len(val) >= 2:
                return ("preference", val[:60], val)

    return None
