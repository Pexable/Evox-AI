"""OpenAI ChatGPT adapter (REST Chat Completions API)."""
import logging

import httpx

from app.services.llm.base import ChatTurn, LLMError, LLMResult

log = logging.getLogger("evox.llm")

_URL = "https://api.openai.com/v1/chat/completions"


class OpenAIProvider:
    name = "openai"

    def __init__(
        self,
        api_key: str,
        model: str,
        timeout: float = 60.0,
        client: httpx.Client | None = None,
    ) -> None:
        self._api_key = api_key.strip()
        self.model = model
        self._client = client or httpx.Client(timeout=timeout)

    def is_configured(self) -> bool:
        return bool(self._api_key)

    def generate(self, system: str, turns: list[ChatTurn]) -> LLMResult:
        messages = [{"role": "system", "content": system}] + [
            {"role": "user" if t.role == "user" else "assistant", "content": t.content}
            for t in turns
        ]
        payload = {"model": self.model, "messages": messages}
        try:
            # The key goes in a header, never in the URL or in an error message.
            response = self._client.post(
                _URL, json=payload, headers={"Authorization": f"Bearer {self._api_key}"}
            )
        except httpx.TimeoutException:
            raise LLMError("llm_timeout", "The AI took too long to answer. Please try again.", 504)
        except httpx.HTTPError as exc:
            log.warning("OpenAI unreachable: %s", type(exc).__name__)
            raise LLMError(
                "llm_unreachable", "The server cannot reach the AI service right now.", 502
            )
        if response.status_code != 200:
            raise self._map_error(response)
        return self._parse(response, turns)

    def _map_error(self, response: httpx.Response) -> LLMError:
        status = response.status_code
        log.warning("OpenAI HTTP %s: %s", status, response.text[:300])
        if status in (401, 403):
            return LLMError(
                "llm_auth",
                "The AI service rejected the server's API key. The owner must check OPENAI_API_KEY.",
                502,
            )
        if status == 404:
            return LLMError(
                "llm_model",
                f"AI model '{self.model}' was not found. The owner must set a valid OPENAI_MODEL.",
                502,
            )
        if status == 429:
            return LLMError(
                "llm_rate_limited",
                "The AI service is busy or its limit/credit is reached. Try again later.",
                503,
            )
        return LLMError("llm_error", "The AI service returned an error. Please try again.", 502)

    def _parse(self, response: httpx.Response, turns: list[ChatTurn]) -> LLMResult:
        try:
            data = response.json()
        except ValueError:
            raise LLMError("llm_error", "The AI service returned an unreadable answer.", 502)
        choices = data.get("choices") or []
        if not choices:
            raise LLMError("llm_empty", "The AI returned an empty answer. Please try again.", 502)
        message = choices[0].get("message") or {}
        if message.get("refusal"):
            raise LLMError(
                "llm_blocked", "The AI could not answer this message. Try rephrasing it.", 422
            )
        text = (message.get("content") or "").strip()
        if not text:
            raise LLMError("llm_empty", "The AI returned an empty answer. Please try again.", 502)
        usage = data.get("usage") or {}
        prompt = int(usage.get("prompt_tokens") or 0)
        completion = int(usage.get("completion_tokens") or 0)
        total = int(usage.get("total_tokens") or 0)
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
