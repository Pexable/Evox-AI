from datetime import datetime
from typing import Literal
from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, get_db
from app.db.models import User
from app.services import memory_service

router = APIRouter(prefix="/memories", tags=["memories"])

MemoryCategory = Literal["preference", "dislike", "project", "note"]


class MemoryCreateRequest(BaseModel):
    category: MemoryCategory = "preference"
    title: str = Field(..., min_length=1, max_length=120)
    content: str = Field(..., min_length=1, max_length=2000)
    is_confirmed: bool = True


class MemoryUpdateRequest(BaseModel):
    category: MemoryCategory | None = None
    title: str | None = Field(default=None, min_length=1, max_length=120)
    content: str | None = Field(default=None, min_length=1, max_length=2000)
    is_confirmed: bool | None = None


class MemoryResponse(BaseModel):
    id: int
    category: str
    title: str
    content: str
    source: str
    is_confirmed: bool
    created_at: datetime
    updated_at: datetime

    model_config = {"from_attributes": True}


@router.get("", response_model=list[MemoryResponse])
def get_my_memories(
    category: str | None = Query(default=None),
    confirmed_only: bool = Query(default=False),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return memory_service.list_memories(
        db,
        user_id=current_user.id,
        category=category,
        confirmed_only=confirmed_only,
    )


@router.post("", response_model=MemoryResponse, status_code=status.HTTP_201_CREATED)
def add_my_memory(
    payload: MemoryCreateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return memory_service.create_memory(
        db,
        user_id=current_user.id,
        category=payload.category,
        title=payload.title,
        content=payload.content,
        source="manual",
        is_confirmed=payload.is_confirmed,
    )


@router.patch("/{memory_id}", response_model=MemoryResponse)
def edit_my_memory(
    memory_id: int,
    payload: MemoryUpdateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    mem = memory_service.get_memory_for_user(db, user_id=current_user.id, memory_id=memory_id)
    if not mem:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Memory not found")
    return memory_service.update_memory(
        db,
        mem,
        category=payload.category,
        title=payload.title,
        content=payload.content,
        is_confirmed=payload.is_confirmed,
    )


@router.delete("/{memory_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_my_memory(
    memory_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    mem = memory_service.get_memory_for_user(db, user_id=current_user.id, memory_id=memory_id)
    if not mem:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Memory not found")
    memory_service.delete_memory(db, mem)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
def clear_my_memories(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    memory_service.clear_all_memories(db, user_id=current_user.id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
