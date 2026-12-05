"""Owner-only management of extra tools (plugins). Every route checks the admin role."""
from datetime import datetime

from fastapi import APIRouter, Depends, Response, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import require_admin
from app.core.errors import api_error
from app.db.models import ToolPackage, User
from app.db.session import get_db
from app.services import tool_registry
from app.services.tool_manifest import ManifestError, parse_manifest

router = APIRouter(prefix="/admin/tools", tags=["admin-tools"])


class ManifestIn(BaseModel):
    manifest: dict
    enabled: bool = True


class ToolPatch(BaseModel):
    enabled: bool


class RollbackIn(BaseModel):
    version: str = Field(min_length=5, max_length=20)


class ToolOut(BaseModel):
    name: str
    title: str
    version: str
    kind: str
    audience: str
    enabled: bool
    description: str
    source: str
    versions: list[str]
    updated_at: datetime


class InstallOut(BaseModel):
    outcome: str  # created | upgraded | unchanged
    tool: ToolOut


class ValidateOut(BaseModel):
    ok: bool = True
    name: str
    version: str
    kind: str
    title: str


def _out(db: Session, row: ToolPackage) -> ToolOut:
    manifest = tool_registry.load_manifest(row)
    return ToolOut(
        name=row.name,
        title=row.title,
        version=row.version,
        kind=row.kind,
        audience=row.audience,
        enabled=row.enabled,
        description=manifest.description,
        source=row.source,
        versions=tool_registry.versions_of(db, row.name),
        updated_at=row.updated_at,
    )


@router.get("", response_model=list[ToolOut])
def list_tools(admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    rows = db.scalars(select(ToolPackage).order_by(ToolPackage.name)).all()
    return [_out(db, r) for r in rows]


@router.post("/validate", response_model=ValidateOut)
def validate(body: ManifestIn, admin: User = Depends(require_admin)):
    """Checks a manifest without installing it."""
    try:
        m = parse_manifest(body.manifest)
    except ManifestError as exc:
        raise api_error(422, "bad_manifest", "; ".join(exc.problems))
    return ValidateOut(name=m.name, version=m.version, kind=m.kind, title=m.title)


@router.post("", response_model=InstallOut, status_code=status.HTTP_201_CREATED)
def install(
    body: ManifestIn,
    response: Response,
    admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    row, outcome = tool_registry.install(
        db, body.manifest, actor=admin.email, source="admin_app", enabled=body.enabled
    )
    if outcome == "unchanged":
        response.status_code = status.HTTP_200_OK
    return InstallOut(outcome=outcome, tool=_out(db, row))


@router.patch("/{name}", response_model=ToolOut)
def switch(
    name: str,
    body: ToolPatch,
    admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    return _out(db, tool_registry.set_enabled(db, name, body.enabled, admin.email))


@router.post("/{name}/rollback", response_model=ToolOut)
def rollback(
    name: str,
    body: RollbackIn,
    admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    return _out(db, tool_registry.rollback(db, name, body.version, admin.email))


@router.delete("/{name}", status_code=status.HTTP_204_NO_CONTENT)
def remove(name: str, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    tool_registry.delete(db, name, admin.email)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
