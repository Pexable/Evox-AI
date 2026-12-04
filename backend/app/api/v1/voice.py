"""Speech to text. The app records a short WAV and sends it here as base64 JSON."""
import base64
import binascii

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import User
from app.db.session import get_db
from app.schemas import UsageOut
from app.services import quota_service
from app.services.llm.base import LLMError
from app.services.llm.router import LLMRouter, get_llm_router

router = APIRouter(prefix="/voice", tags=["voice"])

# What the AI accepts -> the name we send to it.
_MIME = {
    "audio/wav": "audio/wav",
    "audio/x-wav": "audio/wav",
    "audio/wave": "audio/wav",
    "audio/mpeg": "audio/mpeg",
    "audio/mp3": "audio/mpeg",
    "audio/aac": "audio/aac",
    "audio/ogg": "audio/ogg",
    "audio/flac": "audio/flac",
}
MIN_AUDIO_BYTES = 2000  # about 0.06 s of 16 kHz audio: anything shorter is a mis-tap


class TranscribeIn(BaseModel):
    audio_base64: str = Field(min_length=16)
    mime_type: str = "audio/wav"


class TranscribeOut(BaseModel):
    text: str
    usage: UsageOut


@router.post("/transcribe", response_model=TranscribeOut)
def transcribe(
    body: TranscribeIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    llm: LLMRouter = Depends(get_llm_router),
) -> TranscribeOut:
    mime = _MIME.get(body.mime_type.strip().lower())
    if mime is None:
        raise api_error(415, "unsupported_audio", "This audio format is not supported.")

    limit = get_settings().voice_max_bytes
    if len(body.audio_base64) > limit * 4 // 3 + 16:
        raise api_error(413, "audio_too_large", "The recording is too long. Keep it under a minute.")
    try:
        audio = base64.b64decode(body.audio_base64, validate=True)
    except (binascii.Error, ValueError):
        raise api_error(422, "bad_audio", "The recording could not be read.")
    if len(audio) < MIN_AUDIO_BYTES:
        raise api_error(422, "audio_too_short", "The recording was too short. Hold on a bit longer.")

    quota_service.check(db, user)
    try:
        result = llm.transcribe(audio, mime)
    except LLMError as exc:
        raise api_error(exc.status_code, exc.code, exc.message)

    # Counted as tokens only: the chat message that follows is the "request".
    usage = quota_service.record(db, user, requests=0, tokens=result.total_tokens)
    text = result.text.strip()
    if not text:
        raise api_error(422, "no_speech", "I could not hear any speech. Please try again.")
    return TranscribeOut(text=text, usage=usage)
