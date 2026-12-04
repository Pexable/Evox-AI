"""Small helpers the phone app calls while carrying out an AI action."""
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services import quota_service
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
