"""Finds new likes / dislikes in a chat message and saves them as SUGGESTIONS.

Safety rules (the user stays in control):
- Only the user's own words are sent to the AI (never the AI's reply).
- Everything found this way is saved as "to review" (is_confirmed = False).
  It is NOT used in chats until the user approves it in the Memory screen.
- Secrets (passwords, keys, card numbers) are never saved.
- If anything goes wrong, it is ignored: chat must never break because of this.
"""
import json
import logging

from fastapi import HTTPException
from sqlalchemy.orm import sessionmaker

from app.core.config import get_settings
from app.db.models import User
from app.services import memory_service, quota_service
from app.services.llm.base import ChatTurn, LLMError
from app.services.llm.router import LLMRouter

log = logging.getLogger("evox.memory")

MIN_CHARS = 20
MAX_ITEMS = 3

EXTRACTION_SYSTEM = (
    "You do memory extraction for a personal assistant. Read ONLY the user's message "
    "and find durable facts the user clearly states about themselves: things they like "
    "(category preference), dislike (dislike), long-running work (project) or other useful "
    "notes (note). Ignore questions, one-time requests and small talk. Never include "
    "passwords, PINs, OTPs, API keys, card or account numbers. "
    "Answer with ONLY a JSON array of at most 3 items, each "
    '{"category": "preference|dislike|project|note", "title": "short title", '
    '"content": "one clear sentence in the user\'s language"}. '
    "If there is nothing worth saving, answer []."
)


def parse_candidates(text: str) -> list[dict]:
    """Pulls the JSON array out of the AI answer (it may add code fences or words)."""
    start, end = text.find("["), text.rfind("]")
    if start == -1 or end <= start:
        return []
    try:
        data = json.loads(text[start : end + 1])
    except ValueError:
        return []
    if not isinstance(data, list):
        return []
    out: list[dict] = []
    for item in data:
        if not isinstance(item, dict):
            continue
        content = item.get("content")
        if not isinstance(content, str) or not 4 <= len(content.strip()) <= 300:
            continue
        title = item.get("title")
        out.append(
            {
                "category": str(item.get("category") or "note"),
                "title": title.strip() if isinstance(title, str) else "",
                "content": content.strip(),
            }
        )
    return out[:MAX_ITEMS]


def learn_from_exchange(bind, llm: LLMRouter, user_id: int, user_text: str) -> None:
    """Runs as a background task after the chat answer was already returned."""
    try:
        if not get_settings().memory_ai_extraction:
            return
        text = user_text.strip()
        if len(text) < MIN_CHARS:
            return
        # "remember ..." sentences are already handled (and confirmed) by the chat itself.
        if memory_service.extract_explicit_memory_from_message(text) is not None:
            return

        factory = sessionmaker(bind=bind, autoflush=False, expire_on_commit=False)
        with factory() as db:
            user = db.get(User, user_id)
            if user is None or user.status != "active":
                return
            if not memory_service.is_learning_enabled(db, user_id):
                return
            try:
                quota_service.check(db, user)
            except HTTPException:
                return  # no quota left: skip silently

            try:
                result = llm.generate(EXTRACTION_SYSTEM, [ChatTurn(role="user", content=text)])
            except LLMError:
                return
            # The extra call is counted as tokens only, not as one more request.
            quota_service.record(db, user, requests=0, tokens=result.total_tokens)

            for cand in parse_candidates(result.text):
                memory_service.save_learned(
                    db,
                    user_id,
                    category=cand["category"],
                    title=cand["title"],
                    content=cand["content"],
                    source="ai_suggested",
                    is_confirmed=False,
                )
    except Exception:  # noqa: BLE001 - background work must never raise
        log.exception("memory learning failed")
