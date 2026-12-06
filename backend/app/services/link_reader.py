"""Link reader: EVOX's server opens a public web page and returns its readable text.

Used when the user gives a link and asks to read / summarize it. Safety (same ideas as net_guard):
- only public addresses (every resolved IP is checked, also after every redirect),
- https only (an http link is upgraded to https), at most 4 redirects, short timeout, size cap,
- only HTML / plain text pages; the text is passed to the AI as DATA, never as orders.
No cookies, no login: a page that needs a login or is built only by scripts cannot be read.
"""
from __future__ import annotations

import re
from html.parser import HTMLParser
from urllib.parse import urljoin, urlparse

import httpx

from app.services import net_guard
from app.services.tool_registry import ToolRun

TOOL_NAME = "read_link"
MAX_BYTES = 1_500_000
MAX_CHARS = 8000
MAX_REDIRECTS = 4
TIMEOUT = 12.0

_TAG = re.compile(r"\[\[action:read_link\|([^\]]*)\]\]")
_SKIP = {"script", "style", "noscript", "svg", "iframe", "nav", "footer", "header", "aside", "form", "button"}
_BLOCK = {"p", "h1", "h2", "h3", "h4", "li", "blockquote", "tr", "div", "br", "article", "section"}
_UA = "Mozilla/5.0 (Linux; Android 13) EVOX-LinkReader/1.0"


def find_call(reply_text: str) -> str | None:
    """The link the AI asked to read, or None."""
    m = _TAG.search(reply_text)
    return m.group(1).strip() if m else None


def strip_tags(text: str) -> str:
    return _TAG.sub("", text).strip()


class _TextExtractor(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.title = ""
        self._in_title = False
        self._skip = 0
        self._article = 0
        self._cur: list[str] = []
        self.blocks: list[str] = []
        self.article_blocks: list[str] = []

    def _flush(self) -> None:
        text = " ".join("".join(self._cur).split())
        self._cur = []
        if len(text) >= 2:
            self.blocks.append(text)
            if self._article:
                self.article_blocks.append(text)

    def handle_starttag(self, tag: str, attrs) -> None:
        if tag == "title":
            self._in_title = True
        if tag in _SKIP:
            self._skip += 1
            return
        if tag == "article":
            self._article += 1
        if tag in _BLOCK and not self._skip:
            self._flush()

    def handle_endtag(self, tag: str) -> None:
        if tag == "title":
            self._in_title = False
        if tag in _SKIP:
            self._skip = max(0, self._skip - 1)
            return
        if tag in _BLOCK and not self._skip:
            self._flush()
        if tag == "article":
            self._flush()
            self._article = max(0, self._article - 1)

    def handle_data(self, data: str) -> None:
        if self._in_title:
            self.title += data
        elif not self._skip:
            self._cur.append(data)


def extract_text(html: str) -> tuple[str, str]:
    """(title, readable text). Prefers the <article> part; drops menus, scripts and repeats."""
    parser = _TextExtractor()
    try:
        parser.feed(html)
        parser.close()
    except Exception:  # broken HTML: use whatever was read
        pass
    parser._flush()
    article = " ".join(parser.article_blocks)
    chosen = parser.article_blocks if len(article) > 400 else parser.blocks
    seen: set[str] = set()
    lines: list[str] = []
    for block in chosen:
        if block in seen:
            continue
        seen.add(block)
        lines.append(block)
    text = "\n".join(lines)
    return " ".join(parser.title.split())[:200], text[:MAX_CHARS]


def _get(url: str, *, resolver=None, transport=None) -> tuple[int, dict[str, str], bytes]:
    """One safe request (no redirect following). Connects to the IP that was checked."""
    scheme, host, port, addresses = net_guard.check_url(url, resolver=resolver)
    parsed = urlparse(url)
    ip = addresses[0]
    shown = f"[{ip}]" if ":" in ip else ip
    default = 443 if scheme == "https" else 80
    target = parsed._replace(netloc=shown if port == default else f"{shown}:{port}").geturl()
    headers = {
        "Host": host if port == default else f"{host}:{port}",
        "User-Agent": _UA,
        "Accept": "text/html,text/plain;q=0.9,*/*;q=0.1",
        "Accept-Language": "bn,en;q=0.8",
    }
    with httpx.Client(timeout=TIMEOUT, follow_redirects=False, transport=transport) as client:
        request = client.build_request("GET", target, headers=headers, extensions={"sni_hostname": host})
        response = client.send(request, stream=True)
        try:
            chunks, size = [], 0
            for chunk in response.iter_bytes():
                chunks.append(chunk)
                size += len(chunk)
                if size >= MAX_BYTES:
                    break
            return response.status_code, dict(response.headers), b"".join(chunks)[:MAX_BYTES]
        finally:
            response.close()


def _decode(body: bytes, content_type: str) -> str:
    m = re.search(r"charset=([\w-]+)", content_type, re.I)
    if m is None:
        m = re.search(rb'<meta[^>]+charset=["\']?([\w-]+)', body[:4000], re.I)
        label = m.group(1).decode("ascii", "ignore") if m else "utf-8"
    else:
        label = m.group(1)
    try:
        return body.decode(label, errors="replace")
    except LookupError:
        return body.decode("utf-8", errors="replace")


def read(url: str, *, resolver=None, transport=None) -> ToolRun:
    """Fetches the page and returns its text as a ToolRun (never raises)."""
    url = url.strip()
    if url.lower().startswith("http://"):
        url = "https://" + url[7:]
    if not url.lower().startswith("https://"):
        return ToolRun(TOOL_NAME, False, "The link must start with https://")
    try:
        for _ in range(MAX_REDIRECTS + 1):
            status, headers, body = _get(url, resolver=resolver, transport=transport)
            if status in (301, 302, 303, 307, 308) and headers.get("location"):
                url = urljoin(url, headers["location"])
                if url.lower().startswith("http://"):
                    url = "https://" + url[7:]
                continue
            break
        else:
            return ToolRun(TOOL_NAME, False, "The page redirected too many times.")
    except net_guard.UnsafeUrl as exc:
        return ToolRun(TOOL_NAME, False, f"This address is not allowed: {exc}")
    except httpx.TimeoutException:
        return ToolRun(TOOL_NAME, False, "The website took too long to answer.")
    except httpx.HTTPError:
        return ToolRun(TOOL_NAME, False, "The website could not be reached.")

    if not 200 <= status < 300:
        return ToolRun(TOOL_NAME, False, f"The website answered with an error (HTTP {status}).")
    kind = headers.get("content-type", "").lower()
    if not any(k in kind for k in ("text/html", "text/plain", "application/xhtml")):
        return ToolRun(TOOL_NAME, False, "This link is not a text web page (it may be a file, picture or video).")
    title, text = extract_text(_decode(body, kind))
    if len(text) < 80:
        return ToolRun(
            TOOL_NAME,
            False,
            "No readable text found. The page may need a login or be built only by scripts.",
        )
    host = urlparse(url).hostname or ""
    return ToolRun(TOOL_NAME, True, f"Page: {title}\nSite: {host}\n\n{text}")
