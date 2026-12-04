import httpx

from app.main import app
from app.services.youtube_service import YouTubeClient, get_youtube


def _client(handler, key="yt-key"):
    return YouTubeClient(key, client=httpx.Client(transport=httpx.MockTransport(handler)))


def _use(yt):
    app.dependency_overrides[get_youtube] = lambda: yt


OK = {
    "items": [
        {
            "id": {"kind": "youtube#video", "videoId": "abc123"},
            "snippet": {"title": "Shoishob Theke", "channelTitle": "Artist"},
        }
    ]
}


def _post(client, headers, query="শৈশব থেকে শুধু মনে হতো"):
    return client.post("/api/v1/tools/youtube-search", json={"query": query}, headers=headers)


def test_requires_login(client) -> None:
    assert client.post("/api/v1/tools/youtube-search", json={"query": "x"}).status_code == 401


def test_returns_first_video_and_counts_one_request(client, make_user) -> None:
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["key"] = request.headers.get("x-goog-api-key")
        return httpx.Response(200, json=OK)

    _use(_client(handler))
    _, h = make_user()
    r = _post(client, h)
    assert r.status_code == 200, r.text
    assert r.json() == {"video_id": "abc123", "title": "Shoishob Theke", "channel": "Artist"}
    assert "yt-key" not in seen["url"] and seen["key"] == "yt-key"
    assert client.get("/api/v1/me", headers=h).json()["usage"]["requests_today"] == 1


def test_not_configured(client, make_user) -> None:
    _use(_client(lambda r: httpx.Response(200, json=OK), key=""))
    _, h = make_user()
    r = _post(client, h)
    assert (r.status_code, r.json()["detail"]["code"]) == (503, "youtube_not_configured")


def test_no_result_and_failures_cost_nothing(client, make_user) -> None:
    _, h = make_user()
    cases = [
        (httpx.Response(200, json={"items": []}), 404, "video_not_found"),
        (httpx.Response(403, text='{"error":{"errors":[{"reason":"quotaExceeded"}]}}'), 429, "youtube_quota"),
        (httpx.Response(500, text="boom"), 502, "youtube_error"),
    ]
    for response, status, code in cases:
        _use(_client(lambda r, resp=response: resp))
        r = _post(client, h)
        assert (r.status_code, r.json()["detail"]["code"]) == (status, code)
    assert client.get("/api/v1/me", headers=h).json()["usage"]["requests_today"] == 0


def test_network_error(client, make_user) -> None:
    def broken(request):
        raise httpx.ConnectError("down")

    _use(_client(broken))
    _, h = make_user()
    r = _post(client, h)
    assert (r.status_code, r.json()["detail"]["code"]) == (502, "youtube_unreachable")


def test_empty_query_is_rejected(client, make_user) -> None:
    _use(_client(lambda r: httpx.Response(200, json=OK)))
    _, h = make_user()
    assert _post(client, h, query="").status_code == 422
