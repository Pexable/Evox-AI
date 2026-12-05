"""The tool manifest: a small JSON file that describes ONE extra tool (format `evox-tool/1`).

A manifest is only data. It never contains code, and the server never runs anything from it
except through the fixed "kinds" below:

- `open_url`    the phone opens an https link built from a template (e.g. a search page)
- `http`        the SERVER calls one fixed https address and gives the answer to the AI
- `instruction` extra written guidance for the AI (no action at all)

Everything is checked here before it is saved, so a bad file is refused with a clear message.
"""
import re
from typing import Literal
from urllib.parse import urlparse

from pydantic import BaseModel, ConfigDict, Field, ValidationError, field_validator, model_validator

SCHEMA_ID = "evox-tool/1"
SECRET_PREFIX = "EVOX_TOOL_SECRET_"

# Names the app already uses itself. A manifest cannot take them over.
RESERVED_NAMES = frozenset(
    {
        "play_song",
        "youtube_search",
        "call_contact",
        "call",
        "web_search",
        "maps",
        "open_url",
        "contact_result",
        "photo_search",
        "find_photos",
        "action",
    }
)

_NAME = re.compile(r"^[a-z][a-z0-9_]{2,39}$")
_VERSION = re.compile(r"^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$")
_HEADER = re.compile(r"^[A-Za-z][A-Za-z0-9-]{0,39}$")
_PARAM = re.compile(r"^[A-Za-z_][A-Za-z0-9_]{0,39}$")
_SECRET_ENV = re.compile(rf"^{SECRET_PREFIX}[A-Z0-9_]{{1,40}}$")
_FORBIDDEN_HEADERS = {"host", "content-length", "connection", "transfer-encoding", "cookie"}
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class ToolInput(_Strict):
    """The one text value the AI passes to the tool."""

    name: str = Field(default="input", pattern=r"^[A-Za-z_][A-Za-z0-9_]{0,39}$")
    description: str = Field(min_length=3, max_length=200)
    max_length: int = Field(default=200, ge=1, le=1000)


class OpenUrlSpec(_Strict):
    template: str = Field(min_length=10, max_length=500)

    @field_validator("template")
    @classmethod
    def _check(cls, v: str) -> str:
        if v.count("{input}") != 1:
            raise ValueError("template must contain {input} exactly once")
        if _CONTROL.search(v) or " " in v:
            raise ValueError("template must not contain spaces or control characters")
        probe = urlparse(v.replace("{input}", "x"))
        if probe.scheme != "https" or not probe.hostname:
            raise ValueError("template must be a full https link")
        if probe.username or probe.password:
            raise ValueError("template must not contain a user name or password")
        host_part = v.split("://", 1)[1].split("/", 1)[0].split("?", 1)[0].split("#", 1)[0]
        if "{input}" in host_part:
            raise ValueError("{input} cannot be part of the host name")
        return v


class HttpSpec(_Strict):
    method: Literal["GET", "POST"] = "GET"
    url: str = Field(min_length=10, max_length=500)
    query_param: str = Field(default="q")
    static_query: dict[str, str] = Field(default_factory=dict)
    # The key lives only on the server (.env). The manifest names it, never holds it.
    secret_env: str | None = None
    secret_header: str = "Authorization"
    secret_prefix: str = ""
    read_only: bool = False
    timeout_seconds: int = Field(default=10, ge=1, le=20)
    max_response_chars: int = Field(default=2000, ge=100, le=6000)

    @field_validator("url")
    @classmethod
    def _check_url(cls, v: str) -> str:
        if _CONTROL.search(v) or " " in v:
            raise ValueError("url must not contain spaces or control characters")
        parsed = urlparse(v)
        if parsed.scheme not in ("https", "http") or not parsed.hostname:
            raise ValueError("url must be a full http(s) address")
        if parsed.username or parsed.password:
            raise ValueError("url must not contain a user name or password")
        if parsed.fragment:
            raise ValueError("url must not contain a #fragment")
        return v

    @field_validator("query_param")
    @classmethod
    def _check_param(cls, v: str) -> str:
        if not _PARAM.match(v):
            raise ValueError("query_param has invalid characters")
        return v

    @field_validator("static_query")
    @classmethod
    def _check_static(cls, v: dict[str, str]) -> dict[str, str]:
        if len(v) > 10:
            raise ValueError("static_query can hold at most 10 values")
        for key, value in v.items():
            if not _PARAM.match(key) or len(value) > 200 or _CONTROL.search(value):
                raise ValueError("static_query has an invalid key or value")
        return v

    @field_validator("secret_env")
    @classmethod
    def _check_secret(cls, v: str | None) -> str | None:
        if v is not None and not _SECRET_ENV.match(v):
            raise ValueError(f"secret_env must look like {SECRET_PREFIX}NAME")
        return v

    @field_validator("secret_header")
    @classmethod
    def _check_header(cls, v: str) -> str:
        if not _HEADER.match(v) or v.lower() in _FORBIDDEN_HEADERS:
            raise ValueError("secret_header is not allowed")
        return v

    @field_validator("secret_prefix")
    @classmethod
    def _check_prefix(cls, v: str) -> str:
        if len(v) > 20 or _CONTROL.search(v):
            raise ValueError("secret_prefix is invalid")
        return v

    @model_validator(mode="after")
    def _needs_read_only(self) -> "HttpSpec":
        if not self.read_only:
            raise ValueError(
                "read_only must be true: tools that change something outside need the "
                "confirmation step, which is not available yet"
            )
        if self.query_param in self.static_query:
            raise ValueError("query_param is also listed in static_query")
        return self


class InstructionSpec(_Strict):
    text: str = Field(min_length=10, max_length=1500)


class ToolManifest(_Strict):
    schema_id: str = Field(alias="schema")
    name: str
    version: str
    title: str = Field(min_length=2, max_length=60)
    description: str = Field(min_length=10, max_length=300)
    audience: Literal["all", "admin"] = "all"
    kind: Literal["open_url", "http", "instruction"]
    input: ToolInput | None = None
    open_url: OpenUrlSpec | None = None
    http: HttpSpec | None = None
    instruction: InstructionSpec | None = None

    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True, populate_by_name=True)

    @field_validator("schema_id")
    @classmethod
    def _check_schema(cls, v: str) -> str:
        if v != SCHEMA_ID:
            raise ValueError(f'schema must be "{SCHEMA_ID}"')
        return v

    @field_validator("name")
    @classmethod
    def _check_name(cls, v: str) -> str:
        if not _NAME.match(v):
            raise ValueError("name must be 3-40 characters: a-z, 0-9, _ and start with a letter")
        if v in RESERVED_NAMES:
            raise ValueError(f'"{v}" is a built-in tool name')
        return v

    @field_validator("version")
    @classmethod
    def _check_version(cls, v: str) -> str:
        if not _VERSION.match(v):
            raise ValueError("version must look like 1.0.0")
        return v

    @field_validator("title", "description")
    @classmethod
    def _no_control(cls, v: str) -> str:
        if _CONTROL.search(v):
            raise ValueError("control characters are not allowed")
        return v

    @model_validator(mode="after")
    def _kind_matches(self) -> "ToolManifest":
        specs = {"open_url": self.open_url, "http": self.http, "instruction": self.instruction}
        for kind, spec in specs.items():
            if kind == self.kind and spec is None:
                raise ValueError(f'kind "{kind}" needs a "{kind}" section')
            if kind != self.kind and spec is not None:
                raise ValueError(f'section "{kind}" does not belong to kind "{self.kind}"')
        if self.kind in ("open_url", "http") and self.input is None:
            raise ValueError('this kind needs an "input" section')
        if self.kind == "instruction" and self.input is not None:
            raise ValueError('an instruction tool takes no "input"')
        return self


def version_tuple(version: str) -> tuple[int, int, int]:
    a, b, c = version.split(".")
    return int(a), int(b), int(c)


def parse_manifest(raw: dict) -> ToolManifest:
    """Validates a manifest. Raises ManifestError with every problem in plain words."""
    if not isinstance(raw, dict):
        raise ManifestError(["The manifest must be a JSON object."])
    try:
        return ToolManifest.model_validate(raw)
    except ValidationError as exc:
        problems = []
        for err in exc.errors():
            where = ".".join(str(p) for p in err["loc"]) or "manifest"
            message = err["msg"].removeprefix("Value error, ")
            problems.append(f"{where}: {message}")
        raise ManifestError(problems[:8])


class ManifestError(Exception):
    def __init__(self, problems: list[str]) -> None:
        super().__init__("; ".join(problems))
        self.problems = problems
