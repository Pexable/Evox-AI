"""Picks an AI brain. Providers are tried in priority order; unconfigured ones are skipped."""
from functools import lru_cache

from app.core.config import get_settings
from app.services.llm.base import ChatTurn, LLMError, LLMProvider, LLMResult
from app.services.llm.claude import ClaudeProvider
from app.services.llm.gemini import GeminiProvider
from app.services.llm.openai import OpenAIProvider

# Errors worth trying the next brain for. Auth/model/blocked errors are not retried elsewhere.
_FALLBACK_CODES = {"llm_timeout", "llm_unreachable", "llm_rate_limited", "llm_error"}


class LLMRouter:
    def __init__(self, providers: list[LLMProvider]) -> None:
        self._providers = providers

    def available(self) -> list[LLMProvider]:
        return [p for p in self._providers if p.is_configured()]

    def describe(self) -> list[dict]:
        """Status of every registered brain (never includes API keys)."""
        return [
            {
                "name": p.name,
                "configured": p.is_configured(),
                "model": getattr(p, "model", None),
            }
            for p in self._providers
        ]

    def generate(self, system: str, turns: list[ChatTurn]) -> LLMResult:
        providers = self.available()
        if not providers:
            raise LLMError(
                "llm_not_configured",
                "No AI brain is configured on the server. The owner must add an API key.",
                503,
            )
        last_error: LLMError | None = None
        for provider in providers:
            try:
                return provider.generate(system, turns)
            except LLMError as exc:
                if exc.code not in _FALLBACK_CODES:
                    raise
                last_error = exc
        assert last_error is not None
        raise last_error


    def transcribe(self, audio: bytes, mime_type: str) -> LLMResult:
        """Speech to text with the first configured brain that can listen."""
        configured = self.available()
        if not configured:
            raise LLMError(
                "llm_not_configured",
                "No AI brain is configured on the server. The owner must add an API key.",
                503,
            )
        listeners = [p for p in configured if hasattr(p, "transcribe")]
        if not listeners:
            raise LLMError(
                "voice_unsupported",
                "None of the configured AI brains can understand voice yet.",
                501,
            )
        last_error: LLMError | None = None
        for provider in listeners:
            try:
                return provider.transcribe(audio, mime_type)  # type: ignore[attr-defined]
            except LLMError as exc:
                if exc.code not in _FALLBACK_CODES:
                    raise
                last_error = exc
        assert last_error is not None
        raise last_error


@lru_cache
def get_llm_router() -> LLMRouter:
    s = get_settings()
    return LLMRouter(
        [
            GeminiProvider(
                s.gemini_api_key,
                s.gemini_model,
                timeout=float(s.llm_timeout_seconds),
                stt_model=s.voice_model,
            ),
            ClaudeProvider(s.claude_api_key, s.claude_model, timeout=float(s.llm_timeout_seconds)),
            OpenAIProvider(s.openai_api_key, s.openai_model, timeout=float(s.llm_timeout_seconds)),
        ]
    )
