"""Small helpers the phone app calls while carrying out an AI action."""
from typing import Literal

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services import chat_service, contact_tool, quota_service, tool_registry
from app.services.youtube_service import YouTubeClient, get_youtube

router = APIRouter(prefix="/tools", tags=["tools"])


class YouTubeSearchIn(BaseModel):
    query: str = Field(min_length=1, max_length=200)


class YouTubeSearchOut(BaseModel):
    video_id: str
    title: str
    channel: str


@router.post("/youtube-search", response_model=YouTubeSearchOut)
def youtube_search(
    body: YouTubeSearchIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    youtube: YouTubeClient = Depends(get_youtube),
) -> YouTubeSearchOut:
    quota_service.check(db, user)
    video = youtube.first_video(body.query.strip())
    # Only a successful search counts as one request.
    quota_service.record(db, user, requests=1, tokens=0)
    return YouTubeSearchOut(video_id=video.video_id, title=video.title, channel=video.channel)


class ContactResultIn(BaseModel):
    """What the phone found in its own contacts. Only names, never phone numbers."""

    conversation_id: int | None = None
    query: str = Field(default="", max_length=200)
    names: list[str] = Field(default_factory=list, max_length=10)
    status: Literal[
        "found_one", "found_multiple", "not_found", "permission_denied", "error"
    ] = "not_found"
    by_number: bool = False


@router.post("/contact-result")
def contact_result(
    body: ContactResultIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict:
    """Turns a contact search result into a structured answer and saves the truth in the chat.

    No AI call and no quota: nothing here can claim a call that did not happen.
    """
    response = contact_tool.build_tool_response(
        query=body.query.split("/")[0].split("|")[0].split(",")[0],
        names=body.names,
        status=body.status,
        by_number=body.by_number,
    )
    if body.conversation_id is not None:
        chat_service.record_contact_result(db, user, body.conversation_id, response)
    return response


@router.get("/registry")
def tool_registry_for_phone(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict:
    """The extra tools the owner switched on (what this user may use). No secrets inside."""
    return {"tools": tool_registry.phone_registry(db, user)}
