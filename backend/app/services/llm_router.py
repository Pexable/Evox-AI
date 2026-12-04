from typing import Optional, Tuple
import httpx
from app.core.config import settings


class MultiLLMRouter:
    """Routes prompts across Gemini, Claude, and OpenAI based on preference and configured keys."""

    async def generate(
        self,
        prompt: str,
        system_prompt: str,
        preferred_provider: Optional[str] = None,
    ) -> Tuple[str, str, str]:
        pref = (preferred_provider or "auto").lower().strip()

        order = []
        if pref in ("gemini", "claude", "openai"):
            order.append(pref)
        for p in ("gemini", "openai", "claude"):
            if p not in order:
                order.append(p)

        for provider in order:
            if provider == "gemini" and settings.GEMINI_API_KEY:
                text = await self._call_gemini(prompt, system_prompt)
                if text:
                    return text, "gemini", settings.GEMINI_MODEL
            elif provider == "openai" and settings.OPENAI_API_KEY:
                text = await self._call_openai(prompt, system_prompt)
                if text:
                    return text, "openai", settings.OPENAI_MODEL
            elif provider == "claude" and settings.ANTHROPIC_API_KEY:
                text = await self._call_claude(prompt, system_prompt)
                if text:
                    return text, "claude", settings.ANTHROPIC_MODEL

        fallback = self._local_fallback(prompt)
        return fallback, "local-fallback", "evox-rule-engine-v5"

    async def _call_gemini(self, prompt: str, system_prompt: str) -> Optional[str]:
        url = (
            f"https://generativelanguage.googleapis.com/v1beta/models/"
            f"{settings.GEMINI_MODEL}:generateContent?key={settings.GEMINI_API_KEY}"
        )
        payload = {
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "contents": [{"parts": [{"text": prompt}]}],
        }
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                resp = await client.post(url, json=payload)
                if resp.status_code == 200:
                    data = resp.json()
                    candidates = data.get("candidates", [])
                    if candidates:
                        parts = candidates[0].get("content", {}).get("parts", [])
                        if parts and "text" in parts[0]:
                            return parts[0]["text"]
        except Exception:
            return None
        return None

    async def _call_openai(self, prompt: str, system_prompt: str) -> Optional[str]:
        url = "https://api.openai.com/v1/chat/completions"
        headers = {"Authorization": f"Bearer {settings.OPENAI_API_KEY}"}
        payload = {
            "model": settings.OPENAI_MODEL,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": prompt},
            ],
        }
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                resp = await client.post(url, headers=headers, json=payload)
                if resp.status_code == 200:
                    data = resp.json()
                    return data["choices"][0]["message"]["content"]
        except Exception:
            return None
        return None

    async def _call_claude(self, prompt: str, system_prompt: str) -> Optional[str]:
        url = "https://api.anthropic.com/v1/messages"
        headers = {
            "x-api-key": settings.ANTHROPIC_API_KEY,
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
        }
        payload = {
            "model": settings.ANTHROPIC_MODEL,
            "max_tokens": 1024,
            "system": system_prompt,
            "messages": [{"role": "user", "content": prompt}],
        }
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                resp = await client.post(url, headers=headers, json=payload)
                if resp.status_code == 200:
                    data = resp.json()
                    content = data.get("content", [])
                    if content and "text" in content[0]:
                        return content[0]["text"]
        except Exception:
            return None
        return None

    def _local_fallback(self, prompt: str) -> str:
        lower = prompt.lower().strip()
        if "ক্যামেরা অন" in prompt or "camera on" in lower:
            return "ক্যামেরা সক্রিয় করার কমান্ড শনাক্ত হয়েছে। ক্যামেরা পারমিশন যাচাই করে ক্যামেরা চালু করা হচ্ছে।"
        if "কক্সবাজার" in prompt or "cox" in lower:
            return (
                "কক্সবাজার ভ্রমণের জন্য একটি ধাপে ধাপে পরিকল্পনা প্রস্তুত করা হয়েছে: "
                "১) যাতায়াত ও আসন নির্বাচন, ২) হোটেল ও বাজেট বণ্টন, ৩) দৈনিক ভ্রমণ রুটিন, "
                "এবং ৪) বুকিংয়ের আগে চূড়ান্ত অনুমোদন (Human-in-the-Loop Confirmation)।"
            )
        return f"EVOX AI কমান্ড গ্রহণ করেছে: '{prompt}'। সক্রিয় টুলস ও স্মৃতি যাচাই করে পরবর্তী ধাপ প্রস্তুত।"
