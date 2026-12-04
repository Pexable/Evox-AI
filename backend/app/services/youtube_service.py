"""Finds the best matching YouTube video for a song/video name (YouTube Data API v3)."""
from dataclasses import dataclass
from functools import lru_cache

import httpx

from app.core.errors import api_error

_URL = "https://www.googleapis.com/youtube/v3/search"


@dataclass(frozen=True)
class Video:
    video_id: str
    title: str
    channel: str


class YouTubeClient:
    def __init__(
        self, api_key: str, *, client: httpx.Client | None = None, timeout: float = 15.0
    ) -> None:
        self._key = api_key.strip()
        self._client = client or httpx.Client(timeout=timeout)

    def is_configured(self) -> bool:
        return bool(self._key)

    def first_video(self, query: str) -> Video:
        if not self.is_configured():
            raise api_error(
                503,
                "youtube_not_configured",
                "The server has no YouTube key yet. The owner must add YOUTUBE_API_KEY.",
            )
        params = {
            "part": "snippet",
            "type": "video",
            "maxResults": "1",
            "videoEmbeddable": "any",
            "safeSearch": "none",
            "q": query,
        }
        try:
            # Key in a header, not in the URL, so it never lands in logs.
            response = self._client.get(_URL, params=params, headers={"x-goog-api-key": self._key})
        except httpx.TimeoutException:
            raise api_error(504, "youtube_timeout", "YouTube took too long to answer.")
        except httpx.HTTPError:
            raise api_error(502, "youtube_unreachable", "The server cannot reach YouTube.")

        if response.status_code == 403 and "quota" in response.text.lower():
            raise api_error(429, "youtube_quota", "Today's YouTube search limit is used up.")
        if response.status_code != 200:
            raise api_error(502, "youtube_error", "YouTube could not search right now.")
        try:
            items = response.json().get("items") or []
            first = items[0]
            snippet = first.get("snippet") or {}
            return Video(
                video_id=str(first["id"]["videoId"]),
                title=str(snippet.get("title") or ""),
                channel=str(snippet.get("channelTitle") or ""),
            )
        except (ValueError, IndexError, KeyError, TypeError):
            raise api_error(404, "video_not_found", "No matching video was found.")


@lru_cache
def _shared_http() -> httpx.Client:
    return httpx.Client(timeout=15.0)


def get_youtube() -> YouTubeClient:
    from app.core.config import get_settings

    return YouTubeClient(get_settings().youtube_api_key, client=_shared_http())
