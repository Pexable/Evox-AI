"""Installed extra tools: install, upgrade, switch on/off, roll back, and run.

Think of it as an app store with one shelf. Each tool is a small JSON manifest
(app/services/tool_manifest.py). Nothing here runs code from a manifest: the server only
performs the fixed "kinds" (open_url / http / instruction), always through the safety checks.
"""
import hashlib
import json
import logging
import os
import re
from dataclasses import dataclass
from pathlib import Path

import httpx
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import api_error
from app.db.models import ToolPackage, ToolPackageVersion, User, UserTool
from app.services import audit, net_guard
from app.services.tool_manifest import (
    ManifestError,
    ToolManifest,
    parse_manifest,
    version_tuple,
)

log = logging.getLogger("evox.tools")

PACK_SUFFIX = ".evoxtool.json"
_TAG = re.compile(r"\[\[action:([a-z0-9_]+)\|([^\]]*)\]\]")
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")


# ---------------------------------------------------------------- helpers
def checksum(manifest: ToolManifest) -> str:
    canonical = json.dumps(
        manifest.model_dump(mode="json", by_alias=True), sort_keys=True, ensure_ascii=False
    )
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def load_manifest(row: ToolPackage) -> ToolManifest:
    return ToolManifest.model_validate(json.loads(row.manifest_json))


def _validated(raw: dict) -> ToolManifest:
    try:
        return parse_manifest(raw)
    except ManifestError as exc:
        raise api_error(422, "bad_manifest", "; ".join(exc.problems))


def _get(db: Session, name: str) -> ToolPackage:
    row = db.scalar(select(ToolPackage).where(ToolPackage.name == name))
    if row is None:
        raise api_error(404, "tool_not_found", "No tool with this name is installed.")
    return row


def versions_of(db: Session, name: str) -> list[str]:
    rows = db.scalars(
        select(ToolPackageVersion.version).where(ToolPackageVersion.name == name)
    ).all()
    return sorted(rows, key=version_tuple, reverse=True)


# ---------------------------------------------------------------- management
def install(
    db: Session,
    raw: dict,
    *,
    actor: str,
    source: str = "admin_app",
    enabled: bool = True,
) -> tuple[ToolPackage, str]:
    """Installs a new tool or upgrades an installed one. Returns (row, "created"|"upgraded"|"unchanged").

    Rules: a new version must be higher; the same version with different content is refused
    (bump the version number); an older version goes through `rollback` on purpose.
    """
    manifest = _validated(raw)
    new_sum = checksum(manifest)
    text = json.dumps(manifest.model_dump(mode="json", by_alias=True), ensure_ascii=False)
    existing = db.scalar(select(ToolPackage).where(ToolPackage.name == manifest.name))

    if existing is None:
        count = len(db.scalars(select(ToolPackage.id)).all())
        if count >= get_settings().tools_max_installed:
            raise api_error(409, "too_many_tools", "The tool limit is reached. Remove one first.")
        row = ToolPackage(
            name=manifest.name,
            version=manifest.version,
            title=manifest.title,
            kind=manifest.kind,
            audience=manifest.audience,
            enabled=enabled,
            manifest_json=text,
            checksum=new_sum,
            source=source,
            installed_by=actor,
        )
        db.add(row)
        outcome = "created"
    else:
        current = version_tuple(existing.version)
        incoming = version_tuple(manifest.version)
        if incoming == current:
            if existing.checksum == new_sum:
                return existing, "unchanged"
            raise api_error(
                409,
                "version_exists",
                f"Version {manifest.version} is already installed with different content. "
                "Change the version number to upgrade.",
            )
        if incoming < current:
            raise api_error(
                409,
                "version_older",
                f"Version {existing.version} is installed. To go back to an older version, "
                "use Roll back.",
            )
        existing.version = manifest.version
        existing.title = manifest.title
        existing.kind = manifest.kind
        existing.audience = manifest.audience
        existing.manifest_json = text
        existing.checksum = new_sum
        existing.source = source
        existing.installed_by = actor
        row = existing  # the on/off switch is kept as the owner left it
        outcome = "upgraded"

    if db.scalar(
        select(ToolPackageVersion.id).where(
            ToolPackageVersion.name == manifest.name,
            ToolPackageVersion.version == manifest.version,
        )
    ) is None:
        db.add(
            ToolPackageVersion(
                name=manifest.name,
                version=manifest.version,
                manifest_json=text,
                checksum=new_sum,
                installed_by=actor,
            )
        )
    audit.log_event(db, actor, f"tool.{outcome}", target=manifest.name, detail=manifest.version)
    db.commit()
    db.refresh(row)
    return row, outcome


def set_enabled(db: Session, name: str, enabled: bool, actor: str) -> ToolPackage:
    row = _get(db, name)
    row.enabled = enabled
    audit.log_event(db, actor, "tool.enable" if enabled else "tool.disable", target=name)
    db.commit()
    db.refresh(row)
    return row


def delete(db: Session, name: str, actor: str) -> None:
    row = _get(db, name)
    for old in db.scalars(select(ToolPackageVersion).where(ToolPackageVersion.name == name)):
        db.delete(old)
    db.delete(row)
    audit.log_event(db, actor, "tool.delete", target=name)
    db.commit()


def rollback(db: Session, name: str, version: str, actor: str) -> ToolPackage:
    row = _get(db, name)
    old = db.scalar(
        select(ToolPackageVersion).where(
            ToolPackageVersion.name == name, ToolPackageVersion.version == version
        )
    )
    if old is None:
        raise api_error(404, "version_not_found", "That version was never installed.")
    manifest = ToolManifest.model_validate(json.loads(old.manifest_json))
    row.version = manifest.version
    row.title = manifest.title
    row.kind = manifest.kind
    row.audience = manifest.audience
    row.manifest_json = old.manifest_json
    row.checksum = old.checksum
    row.installed_by = actor
    audit.log_event(db, actor, "tool.rollback", target=name, detail=version)
    db.commit()
    db.refresh(row)
    return row


def sync_pack_files(db: Session, directory: str | Path) -> list[str]:
    """Installs/upgrades every `*.evoxtool.json` file in the folder. Never raises.

    This is the GitHub-friendly way: upload a file to backend/tool_packs, `git pull`, restart.
    A tool the owner switched off stays off after an upgrade.
    """
    folder = Path(directory)
    report: list[str] = []
    if not folder.is_dir():
        return report
    for path in sorted(folder.glob(f"*{PACK_SUFFIX}")):
        try:
            raw = json.loads(path.read_text(encoding="utf-8"))
            _, outcome = install(db, raw, actor="pack_file", source="pack_file")
            report.append(f"{path.name}: {outcome}")
        except Exception as exc:  # a bad file must never stop the server
            db.rollback()
            detail = getattr(exc, "detail", None)
            message = detail.get("message") if isinstance(detail, dict) else str(exc)
            log.warning("Tool pack %s skipped: %s", path.name, message)
            report.append(f"{path.name}: skipped ({message})")
    return report


# ---------------------------------------------------------------- what the AI and the phone see
def visible_tools(db: Session, user: User) -> list[tuple[ToolPackage, ToolManifest]]:
    rows = db.scalars(
        select(ToolPackage).where(ToolPackage.enabled.is_(True)).order_by(ToolPackage.name)
    ).all()
    result = []
    for row in rows:
        if row.audience == "admin" and user.role != "admin":
            continue
        try:
            result.append((row, load_manifest(row)))
        except Exception:  # damaged row: skip it instead of breaking every chat
            log.warning("Tool %s has an unreadable manifest and is skipped.", row.name)
    return result


def personal_tools(db: Session, user: User) -> list[tuple[UserTool, ToolManifest]]:
    """The tools this user added for themselves (switched on). Never anyone else's."""
    rows = db.scalars(
        select(UserTool)
        .where(UserTool.user_id == user.id, UserTool.enabled.is_(True))
        .order_by(UserTool.name)
    ).all()
    result = []
    for row in rows:
        try:
            result.append((row, ToolManifest.model_validate(json.loads(row.manifest_json))))
        except Exception:
            log.warning("Personal tool %s has an unreadable manifest and is skipped.", row.name)
    return result


def _all_manifests(db: Session, user: User) -> list[tuple[ToolManifest, bool]]:
    """(manifest, is_personal). Owner-installed tools win when a name is used twice."""
    items: list[tuple[ToolManifest, bool]] = [(m, False) for _, m in visible_tools(db, user)]
    taken = {m.name for m, _ in items}
    for _, m in personal_tools(db, user):
        if m.name not in taken:
            items.append((m, True))
    return items


def build_prompt_block(db: Session, user: User) -> str:
    """Extra system-prompt text that tells the AI about the installed tools."""
    tools = [((None), m) for m, _ in _all_manifests(db, user)][: get_settings().tools_in_prompt_max]
    if not tools:
        return ""
    lines: list[str] = []
    guidance: list[str] = []
    for _, m in tools:
        if m.kind == "instruction" and m.instruction:
            guidance.append(f"- {m.title}: {m.instruction.text}")
        elif m.input is not None:
            lines.append(
                f"- {m.name} (আর্গুমেন্ট = {m.input.description}): {m.description}"
            )
    parts: list[str] = []
    if lines:
        parts.append(
            "## অতিরিক্ত টুল (মালিক বা ব্যবহারকারী যোগ করেছেন)\n"
            "প্রয়োজনে উত্তরের শেষে ঠিক একটি ট্যাগ লিখবে: [[action:টুল|আর্গুমেন্ট]]। "
            "ব্যবহারকারী চায়নি এমন কাজের ট্যাগ লিখবে না।\n" + "\n".join(lines)
        )
    if guidance:
        parts.append("## অতিরিক্ত নির্দেশনা (মালিক বা ব্যবহারকারী যোগ করেছেন)\n" + "\n".join(guidance))
    return "\n\n".join(parts)


def phone_registry(db: Session, user: User) -> list[dict]:
    """What the phone needs to run `open_url` tools. Server-side tools are not listed with details."""
    items = []
    for m, _personal in _all_manifests(db, user):
        item = {
            "name": m.name,
            "title": m.title,
            "kind": m.kind,
            "version": m.version,
            "description": m.description,
        }
        if m.kind == "open_url" and m.open_url and m.input:
            item["template"] = m.open_url.template
            item["max_length"] = m.input.max_length
        items.append(item)
    return items


# ---------------------------------------------------------------- running server-side tools
@dataclass(frozen=True)
class ToolRun:
    name: str
    ok: bool
    text: str


def get_tool_secret(name: str) -> str | None:
    """Reads a secret that lives only on the server: the environment or backend/.env."""
    value = os.environ.get(name)
    if value:
        return value
    try:
        from dotenv import dotenv_values

        return (dotenv_values(".env").get(name) or None)
    except Exception:
        return None


def _clean_arg(arg: str, limit: int) -> str:
    return _CONTROL.sub(" ", arg).strip()[:limit]


def run_http_tool(
    manifest: ToolManifest, arg: str, *, personal: bool = False, transport=None, resolver=None
) -> ToolRun:
    spec = manifest.http
    if spec is None or manifest.input is None:
        return ToolRun(manifest.name, False, "This tool is not an http tool.")
    value = _clean_arg(arg, manifest.input.max_length)
    if not value:
        return ToolRun(manifest.name, False, "No input was given to the tool.")

    if personal and (spec.secret_env or spec.method != "GET"):
        # Defence in depth: install already refuses this; a user tool never gets server secrets.
        return ToolRun(manifest.name, False, "This personal tool is not allowed to do that.")

    headers: dict[str, str] = {}
    if spec.secret_env:
        secret = get_tool_secret(spec.secret_env)
        if not secret:
            log.warning("Tool %s needs %s, but it is not set on the server.", manifest.name, spec.secret_env)
            return ToolRun(manifest.name, False, "The tool is not set up yet (a server key is missing).")
        headers[spec.secret_header] = f"{spec.secret_prefix}{secret}"

    params: dict[str, str] | None = None
    body: dict | None = None
    if spec.method == "GET":
        params = {**spec.static_query, spec.query_param: value}
    else:
        body = {**spec.static_query, spec.query_param: value}

    try:
        status, text = net_guard.fetch(
            spec.method,
            spec.url,
            params=params,
            json_body=body,
            headers=headers,
            timeout=float(spec.timeout_seconds),
            max_bytes=max(20_000, spec.max_response_chars * 4),
            allow_private=False if personal else get_settings().tools_allow_private_network,
            resolver=resolver,
            transport=transport,
        )
    except net_guard.UnsafeUrl as exc:
        return ToolRun(manifest.name, False, f"The address was blocked: {exc}")
    except httpx.TimeoutException:
        return ToolRun(manifest.name, False, "The service took too long to answer.")
    except httpx.HTTPError as exc:
        log.warning("Tool %s failed: %s", manifest.name, type(exc).__name__)
        return ToolRun(manifest.name, False, "The service could not be reached.")

    if not 200 <= status < 300:
        return ToolRun(manifest.name, False, f"The service answered with an error (HTTP {status}).")
    try:
        text = json.dumps(json.loads(text), ensure_ascii=False, separators=(",", ":"))
    except ValueError:
        text = " ".join(text.split())
    if len(text) > spec.max_response_chars:
        text = text[: spec.max_response_chars] + " …(cut)"
    return ToolRun(manifest.name, True, text)


def find_server_call_ex(
    db: Session, user: User, reply_text: str
) -> tuple[ToolManifest, str, bool] | None:
    """Like `find_server_call` but also says if the tool is the user's own (personal)."""
    wanted = {m.name: (m, p) for m, p in _all_manifests(db, user) if m.kind == "http"}
    for match in _TAG.finditer(reply_text):
        hit = wanted.get(match.group(1))
        if hit is not None:
            return hit[0], match.group(2).strip(), hit[1]
    return None


def find_server_call(db: Session, user: User, reply_text: str) -> tuple[ToolManifest, str] | None:
    """The first tag in the AI reply that names an installed server-side (http) tool."""
    hit = find_server_call_ex(db, user, reply_text)
    return (hit[0], hit[1]) if hit else None


def strip_server_tags(db: Session, user: User, text: str) -> str:
    """Removes tags of server-side tools (they were already handled by the server)."""
    names = {m.name for m, _ in _all_manifests(db, user) if m.kind == "http"}
    return _TAG.sub(lambda m: "" if m.group(1) in names else m.group(0), text).strip()


# ---------------------------------------------------------------- personal tools (any user)
def _check_personal(manifest: ToolManifest, db: Session) -> None:
    """Extra rules for tools that normal users add. The owner's tools are trusted more."""
    if manifest.kind == "http" and manifest.http is not None:
        if manifest.http.secret_env:
            raise api_error(
                422, "personal_secret", "Personal tools cannot use server keys (secret_env)."
            )
        if manifest.http.method != "GET":
            raise api_error(422, "personal_get_only", "Personal http tools may only use GET.")
        try:
            net_guard.check_url(manifest.http.url)
        except net_guard.UnsafeUrl as exc:
            raise api_error(422, "unsafe_url", f"This address is not allowed: {exc}")
    if db.scalar(select(ToolPackage.id).where(ToolPackage.name == manifest.name)) is not None:
        raise api_error(
            409, "name_taken", "The owner already has a tool with this name. Choose another name."
        )


def personal_install(db: Session, user: User, raw: dict, *, enabled: bool = True) -> tuple[UserTool, str]:
    """Adds or replaces one of the user's own tools. Returns (row, "created"|"replaced"|"unchanged")."""
    limit = get_settings().tools_per_user_max
    if limit <= 0:
        raise api_error(403, "personal_tools_off", "Personal tools are switched off on this server.")
    manifest = _validated(raw)
    _check_personal(manifest, db)
    text = json.dumps(manifest.model_dump(mode="json", by_alias=True), ensure_ascii=False)
    new_sum = checksum(manifest)
    row = db.scalar(
        select(UserTool).where(UserTool.user_id == user.id, UserTool.name == manifest.name)
    )
    if row is None:
        count = len(db.scalars(select(UserTool.id).where(UserTool.user_id == user.id)).all())
        if count >= limit:
            raise api_error(409, "too_many_tools", f"You can add up to {limit} tools. Remove one first.")
        row = UserTool(
            user_id=user.id,
            name=manifest.name,
            version=manifest.version,
            title=manifest.title,
            kind=manifest.kind,
            enabled=enabled,
            manifest_json=text,
            checksum=new_sum,
        )
        db.add(row)
        outcome = "created"
    elif row.checksum == new_sum:
        return row, "unchanged"
    else:
        row.version = manifest.version
        row.title = manifest.title
        row.kind = manifest.kind
        row.manifest_json = text
        row.checksum = new_sum
        outcome = "replaced"
    audit.log_event(db, user.email, f"mytool.{outcome}", target=manifest.name, detail=manifest.version)
    db.commit()
    db.refresh(row)
    return row, outcome


def _personal_get(db: Session, user: User, name: str) -> UserTool:
    row = db.scalar(select(UserTool).where(UserTool.user_id == user.id, UserTool.name == name))
    if row is None:
        raise api_error(404, "tool_not_found", "You have no tool with this name.")
    return row


def personal_list(db: Session, user: User) -> list[UserTool]:
    return list(
        db.scalars(select(UserTool).where(UserTool.user_id == user.id).order_by(UserTool.name))
    )


def personal_set_enabled(db: Session, user: User, name: str, enabled: bool) -> UserTool:
    row = _personal_get(db, user, name)
    row.enabled = enabled
    audit.log_event(db, user.email, "mytool.enable" if enabled else "mytool.disable", target=name)
    db.commit()
    db.refresh(row)
    return row


def personal_delete(db: Session, user: User, name: str) -> None:
    row = _personal_get(db, user, name)
    db.delete(row)
    audit.log_event(db, user.email, "mytool.delete", target=name)
    db.commit()
