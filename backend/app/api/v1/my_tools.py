"""Personal tools: any signed-in user may add tools for THEIR OWN account.

Safer than the owner's tools: no server keys, GET only, public internet only, a small limit per
user, and nobody else ever sees them.
"""
from datetime import datetime

from fastapi import APIRouter, Depends, Response, status
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.errors import api_error
from app.db.models import User, UserTool
from app.db.session import get_db
from app.services import tool_registry
from app.services.tool_manifest import ManifestError, parse_manifest

router = APIRouter(prefix="/my-tools", tags=["my-tools"])


class ManifestIn(BaseModel):
    manifest: dict


class ToolPatch(BaseModel):
    enabled: bool


class MyToolOut(BaseModel):
    name: str
    title: str
    version: str
    kind: str
    audience: str = "all"
    enabled: bool
    description: str
    source: str = "personal"
    versions: list[str] = []
    updated_at: datetime


class InstallOut(BaseModel):
    outcome: str  # created | replaced | unchanged
    tool: MyToolOut


def _out(row: UserTool) -> MyToolOut:
    manifest = tool_registry.ToolManifest.model_validate_json(row.manifest_json)
    return MyToolOut(
        name=row.name,
        title=row.title,
        version=row.version,
        kind=row.kind,
        enabled=row.enabled,
        description=manifest.description,
        versions=[row.version],
        updated_at=row.updated_at,
    )


@router.get("", response_model=list[MyToolOut])
def list_mine(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return [_out(r) for r in tool_registry.personal_list(db, user)]


@router.post("/validate")
def validate(body: ManifestIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Checks a manifest (with the personal-tool rules) without saving it."""
    try:
        m = parse_manifest(body.manifest)
    except ManifestError as exc:
        raise api_error(422, "bad_manifest", "; ".join(exc.problems))
    tool_registry._check_personal(m, db)
    return {"ok": True, "name": m.name, "version": m.version, "kind": m.kind, "title": m.title}


@router.post("", response_model=InstallOut, status_code=status.HTTP_201_CREATED)
def install(
    body: ManifestIn,
    response: Response,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    row, outcome = tool_registry.personal_install(db, user, body.manifest)
    if outcome == "unchanged":
        response.status_code = status.HTTP_200_OK
    return InstallOut(outcome=outcome, tool=_out(row))


@router.patch("/{name}", response_model=MyToolOut)
def switch(
    name: str,
    body: ToolPatch,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return _out(tool_registry.personal_set_enabled(db, user, name, body.enabled))


@router.delete("/{name}", status_code=status.HTTP_204_NO_CONTENT)
def remove(name: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    tool_registry.personal_delete(db, user, name)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
