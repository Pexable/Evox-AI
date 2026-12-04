from fastapi import APIRouter, BackgroundTasks, Depends, Response, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import Conversation, Message, User
from app.db.session import get_db
from app.schemas import ChatIn, ChatOut, ConversationOut, MessageOut
from app.services import chat_service, memory_extractor
from app.services.llm.router import LLMRouter, get_llm_router

router = APIRouter(tags=["chat"])


@router.post("/chat", response_model=ChatOut)
def chat(
    body: ChatIn,
    background: BackgroundTasks,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    llm: LLMRouter = Depends(get_llm_router),
) -> ChatOut:
    if len(body.message) > get_settings().max_message_chars:
        raise api_error(
            422,
            "message_too_long",
            f"Message is too long (max {get_settings().max_message_chars} characters).",
        )
    conv, reply, usage = chat_service.send_message(
        db, user, llm, body.message, body.conversation_id
    )
    # After the answer is sent: look for new likes/dislikes. Never delays or breaks chat.
    background.add_task(
        memory_extractor.learn_from_exchange, db.get_bind(), llm, user.id, body.message
    )
    return ChatOut(
        conversation_id=conv.id,
        title=conv.title,
        reply=MessageOut.model_validate(reply),
        usage=usage,
    )


@router.get("/conversations", response_model=list[ConversationOut])
def list_conversations(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return db.scalars(
        select(Conversation)
        .where(Conversation.user_id == user.id)
        .order_by(Conversation.updated_at.desc())
        .limit(100)
    ).all()


@router.get("/conversations/{conversation_id}/messages", response_model=list[MessageOut])
def conversation_messages(
    conversation_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)
):
    conv = chat_service.get_conversation(db, user, conversation_id)
    return db.scalars(
        select(Message).where(Message.conversation_id == conv.id).order_by(Message.id)
    ).all()


@router.delete("/conversations/{conversation_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_conversation(
    conversation_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)
):
    conv = chat_service.get_conversation(db, user, conversation_id)
    chat_service.delete_conversation(db, conv)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
