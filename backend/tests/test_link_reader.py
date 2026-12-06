import httpx

from app.main import app
from app.services import link_reader
from app.services.llm.router import LLMRouter, get_llm_router
from tests.test_tool_registry import BASE, ScriptedProvider

ARTICLE = (
    "<html><head><title>বড় খবর</title><script>var secret='x'</script></head><body>"
    "<nav><p>মেনু হোম</p></nav><article><h1>বড় খবর</h1>"
    + "<p>" + "আজ ঢাকায় একটি গুরুত্বপূর্ণ ঘটনা ঘটেছে। " * 20 + "</p>"
    "<p>দ্বিতীয় অনুচ্ছেদে আরও তথ্য আছে।</p></article><footer>কপিরাইট</footer></body></html>"
)


def _public(host, port):
    return ["93.184.216.34"]


def _transport(handler):
    return httpx.MockTransport(handler)


def test_extract_keeps_article_and_drops_menu_script_footer():
    title, text = link_reader.extract_text(ARTICLE)
    assert title == "বড় খবর"
    assert "গুরুত্বপূর্ণ ঘটনা" in text and "দ্বিতীয় অনুচ্ছেদ" in text
    assert "মেনু" not in text and "secret" not in text and "কপিরাইট" not in text


def test_reads_a_page_and_follows_a_redirect_safely():
    def handler(request):
        if request.headers["host"] == "old.example.com":
            return httpx.Response(301, headers={"location": "https://new.example.com/a"})
        assert request.headers["host"] == "new.example.com"
        return httpx.Response(200, headers={"content-type": "text/html; charset=utf-8"}, content=ARTICLE.encode())

    run = link_reader.read("http://old.example.com/x", resolver=_public, transport=_transport(handler))
    assert run.ok and "বড় খবর" in run.text and "new.example.com" in run.text


def test_private_and_internal_addresses_are_blocked():
    for url in ("https://127.0.0.1/a", "https://169.254.169.254/latest", "https://10.0.0.5/x"):
        run = link_reader.read(url, transport=_transport(lambda r: httpx.Response(200)))
        assert not run.ok and "not allowed" in run.text


def test_a_redirect_to_a_private_address_is_blocked():
    def handler(request):
        return httpx.Response(302, headers={"location": "https://192.168.0.1/admin"})

    run = link_reader.read("https://example.com/a", resolver=_public, transport=_transport(handler))
    assert not run.ok and "not allowed" in run.text


def test_non_text_pages_and_empty_pages_fail_honestly():
    pdf = lambda r: httpx.Response(200, headers={"content-type": "application/pdf"}, content=b"%PDF")
    assert not link_reader.read("https://example.com/a.pdf", resolver=_public, transport=_transport(pdf)).ok
    empty = lambda r: httpx.Response(200, headers={"content-type": "text/html"}, content=b"<html><body></body></html>")
    run = link_reader.read("https://example.com/", resolver=_public, transport=_transport(empty))
    assert not run.ok and "No readable text" in run.text


def test_chat_reads_the_link_then_answers_from_the_page(client, make_user, monkeypatch):
    from app.services.tool_registry import ToolRun

    monkeypatch.setattr(link_reader, "read", lambda url: ToolRun("read_link", True, "Page: খবর\n\nআজ ঢাকায় বৃষ্টি হয়েছে।"))
    _, h = make_user()
    provider = ScriptedProvider("[[action:read_link|https://example.com/news]]", "সারাংশ: ঢাকায় বৃষ্টি।")
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    r = client.post(f"{BASE}/chat", json={"message": "https://example.com/news সারাংশ দাও"}, headers=h)
    assert r.status_code == 200, r.text
    assert r.json()["reply"]["content"] == "সারাংশ: ঢাকায় বৃষ্টি।"
    second = provider.calls[1][-1].content
    assert "আজ ঢাকায় বৃষ্টি হয়েছে" in second and "ডেটা" in second  # marked as data
    assert "read_link" not in r.json()["reply"]["content"]
