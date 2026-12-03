"""Picks an AI brain. Providers are tried in priority order; unconfigured ones are skipped."""
from functools import lru_cache

from app.core.config import get_settings
from app.services.llm.base import ChatTurn, LLMError, LLMProvider, LLMResult
from app.services.llm.gemini import GeminiProvider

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


@lru_cache
def get_llm_router() -> LLMRouter:
    s = get_settings()
    return LLMRouter(
        [GeminiProvider(s.gemini_api_key, s.gemini_model, timeout=float(s.llm_timeout_seconds))]
    )
