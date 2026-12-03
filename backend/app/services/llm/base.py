"""Common types for every AI brain (Gemini now; Claude/OpenAI adapters plug in the same way)."""
from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class ChatTurn:
    role: str  # "user" | "assistant"
    content: str


@dataclass(frozen=True)
class LLMResult:
    text: str
    prompt_tokens: int
    completion_tokens: int
    total_tokens: int
    provider: str
    model: str


class LLMError(Exception):
    """A failure from an AI brain, already phrased for the end user (no secrets inside)."""

    def __init__(self, code: str, message: str, status_code: int = 502) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code


class LLMProvider(Protocol):
    name: str

    def is_configured(self) -> bool: ...

    def generate(self, system: str, turns: list[ChatTurn]) -> LLMResult: ...
