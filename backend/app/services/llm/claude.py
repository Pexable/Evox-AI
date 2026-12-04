"""Anthropic Claude adapter (REST Messages API)."""
import logging

import httpx

from app.services.llm.base import ChatTurn, LLMError, LLMResult

log = logging.getLogger("evox.llm")

_URL = "https://api.anthropic.com/v1/messages"
_VERSION = "2023-06-01"


def _build_messages(turns: list[ChatTurn]) -> list[dict]:
    """Claude needs alternating roles that start with 'user'. Merge neighbours of the same role."""
    messages: list[dict] = []
    for turn in turns:
        role = "user" if turn.role == "user" else "assistant"
        if messages and messages[-1]["role"] == role:
            messages[-1]["content"] += "\n\n" + turn.content
        else:
            messages.append({"role": role, "content": turn.content})
    while messages and messages[0]["role"] != "user":
        messages.pop(0)
    return messages


class ClaudeProvider:
    name = "claude"

    def __init__(
        self,
        api_key: str,
        model: str,
        timeout: float = 60.0,
        client: httpx.Client | None = None,
        max_tokens: int = 1024,
    ) -> None:
        self._api_key = api_key.strip()
        self.model = model
        self._max_tokens = max_tokens
        self._client = client or httpx.Client(timeout=timeout)

    def is_configured(self) -> bool:
        return bool(self._api_key)

    def generate(self, system: str, turns: list[ChatTurn]) -> LLMResult:
        messages = _build_messages(turns)
        if not messages:
            raise LLMError("llm_error", "There is no message to send to the AI.", 422)
        payload = {
            "model": self.model,
            "max_tokens": self._max_tokens,
            "system": system,
            "messages": messages,
        }
        try:
            # The key goes in a header, never in the URL or in an error message.
            response = self._client.post(
                _URL,
                json=payload,
                headers={"x-api-key": self._api_key, "anthropic-version": _VERSION},
            )
        except httpx.TimeoutException:
            raise LLMError("llm_timeout", "The AI took too long to answer. Please try again.", 504)
        except httpx.HTTPError as exc:
            log.warning("Claude unreachable: %s", type(exc).__name__)
            raise LLMError(
                "llm_unreachable", "The server cannot reach the AI service right now.", 502
            )
        if response.status_code != 200:
            raise self._map_error(response)
        return self._parse(response, turns)

    def _map_error(self, response: httpx.Response) -> LLMError:
        status = response.status_code
        log.warning("Claude HTTP %s: %s", status, response.text[:300])
        if status in (401, 403):
            return LLMError(
                "llm_auth",
                "The AI service rejected the server's API key. The owner must check CLAUDE_API_KEY.",
                502,
            )
        if status == 404:
            return LLMError(
                "llm_model",
                f"AI model '{self.model}' was not found. The owner must set a valid CLAUDE_MODEL.",
                502,
            )
        if status == 429:
            return LLMError(
                "llm_rate_limited",
                "The AI service is busy or its limit is reached. Try again in a minute.",
                503,
            )
        # 5xx including 529 "overloaded": temporary, the router may try the next brain.
        return LLMError("llm_error", "The AI service returned an error. Please try again.", 502)

    def _parse(self, response: httpx.Response, turns: list[ChatTurn]) -> LLMResult:
        try:
            data = response.json()
        except ValueError:
            raise LLMError("llm_error", "The AI service returned an unreadable answer.", 502)
        blocks = data.get("content") or []
        text = "".join(b.get("text", "") for b in blocks if b.get("type") == "text").strip()
        if not text:
            if data.get("stop_reason") == "refusal":
                raise LLMError(
                    "llm_blocked", "The AI could not answer this message. Try rephrasing it.", 422
                )
            raise LLMError("llm_empty", "The AI returned an empty answer. Please try again.", 502)
        usage = data.get("usage") or {}
        prompt = int(usage.get("input_tokens") or 0)
        completion = int(usage.get("output_tokens") or 0)
        total = prompt + completion
        if total <= 0:
            chars = sum(len(t.content) for t in turns) + len(text)
            total = max(1, chars // 4)
        return LLMResult(
            text=text,
            prompt_tokens=prompt,
            completion_tokens=completion,
            total_tokens=total,
            provider=self.name,
            model=self.model,
        )
