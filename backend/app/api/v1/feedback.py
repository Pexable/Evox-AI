"""Teaching EVOX: rate an answer (👍/👎) and say what the right answer would have been."""
from typing import Literal

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services import feedback_service

router = APIRouter(prefix="/feedback", tags=["feedback"])


class FeedbackIn(BaseModel):
    rating: Literal[1, -1]
    correction: str | None = Field(default=None, max_length=500)


class FeedbackOut(BaseModel):
    rating: int
    lesson_saved: bool
    lesson_id: int | None = None
    reason: str | None = None  # learning_off | sensitive | memory_full | duplicate


@router.post("/messages/{message_id}", response_model=FeedbackOut)
def rate(
    message_id: int,
    body: FeedbackIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return feedback_service.record(db, user, message_id, body.rating, body.correction)


@router.get("/conversations/{conversation_id}")
def ratings(
    conversation_id: int,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict:
    """{"ratings": {"<message id>": 1 or -1}} so the app can show earlier 👍/👎 again."""
    found = feedback_service.ratings_for_conversation(db, user, conversation_id)
    return {"ratings": {str(k): v for k, v in found.items()}}
