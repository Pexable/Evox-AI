import json

import httpx
import pytest

from app.main import app
from app.services import net_guard, tool_registry
from app.services.llm.base import LLMResult
from app.services.llm.router import LLMRouter, get_llm_router
from app.services.tool_manifest import ManifestError, parse_manifest

BASE = "/api/v1"


def open_url_manifest(**changes):
    data = {
        "schema": "evox-tool/1",
        "name": "wiki_bn",
        "version": "1.0.0",
        "title": "উইকি",
        "description": "Searches Bangla Wikipedia for a topic.",
        "kind": "open_url",
        "input": {"name": "topic", "description": "the topic to search"},
        "open_url": {"template": "https://bn.wikipedia.org/w/index.php?search={input}"},
    }
    data.update(changes)
    return data


def http_manifest(**changes):
    data = {
        "schema": "evox-tool/1",
        "name": "place_lookup",
        "version": "1.0.0",
        "title": "জায়গা",
        "description": "Looks up a place and returns its details.",
        "kind": "http",
        "input": {"name": "place", "description": "the place name in English"},
        "http": {
            "url": "https://geocoding.example.com/v1/search",
            "query_param": "name",
            "static_query": {"count": "1"},
            "read_only": True,
        },
    }
    data.update(changes)
    return data


# ------------------------------------------------------------------ manifest rules
@pytest.mark.parametrize(
    "changes",
    [
        {"name": "play_song"},  # built-in name
        {"name": "Bad Name"},
        {"version": "1.0"},
        {"schema": "evox-tool/9"},
        {"unknown_field": 1},
        {"open_url": {"template": "http://bn.wikipedia.org/?q={input}"}},  # not https
        {"open_url": {"template": "https://{input}.evil.com/"}},  # input inside the host
        {"open_url": {"template": "https://a.com/?q={input}&r={input}"}},  # twice
        {"kind": "http"},  # section missing
    ],
)
def test_bad_manifests_are_refused(changes):
    with pytest.raises(ManifestError):
        parse_manifest(open_url_manifest(**changes))


def test_http_tool_must_be_read_only_and_secret_names_are_limited():
    bad = http_manifest()
    bad["http"]["read_only"] = False
    with pytest.raises(ManifestError):
        parse_manifest(bad)
    bad = http_manifest()
    bad["http"]["secret_env"] = "JWT_SECRET"  # must not read the server's own secrets
    with pytest.raises(ManifestError):
        parse_manifest(bad)
    good = http_manifest()
    good["http"]["secret_env"] = "EVOX_TOOL_SECRET_PLACES"
    assert parse_manifest(good).http.secret_env == "EVOX_TOOL_SECRET_PLACES"


# ------------------------------------------------------------------ network guard
def _public(host, port):
    return ["93.184.216.34"]


@pytest.mark.parametrize(
    "url",
    [
        "http://example.com/",  # plain http
        "https://127.0.0.1/",
        "https://[::1]/",
        "https://10.0.0.5/",
        "https://192.168.1.10/",
        "https://169.254.169.254/latest/meta-data",  # cloud metadata
        "https://[::ffff:127.0.0.1]/",
        "file:///etc/passwd",
        "https://user:pw@example.com/",
    ],
)
def test_net_guard_blocks_unsafe_addresses(url):
    with pytest.raises(net_guard.UnsafeUrl):
        net_guard.check_url(url, resolver=_public)


def test_net_guard_blocks_a_name_that_resolves_to_a_private_address():
    with pytest.raises(net_guard.UnsafeUrl):
        net_guard.check_url("https://a.example.com/", resolver=lambda h, p: ["8.8.8.8", "10.0.0.1"])


def test_net_guard_allows_private_only_when_the_owner_opted_in():
    net_guard.check_url("http://192.168.1.10/robot", allow_private=True)
    with pytest.raises(net_guard.UnsafeUrl):  # metadata stays blocked even then
        net_guard.check_url("http://169.254.169.254/", allow_private=True)


def test_fetch_connects_to_the_checked_ip_and_keeps_the_host_name():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["host_in_url"] = request.url.host
        seen["host_header"] = request.headers["host"]
        seen["sni"] = request.extensions.get("sni_hostname")
        seen["query"] = dict(request.url.params)
        return httpx.Response(200, json={"ok": True})

    status, body = net_guard.fetch(
        "GET",
        "https://geocoding.example.com/v1/search",
        params={"name": "Dhaka"},
        resolver=_public,
        transport=httpx.MockTransport(handler),
    )
    assert status == 200 and json.loads(body) == {"ok": True}
    assert seen["host_in_url"] == "93.184.216.34"
    assert seen["host_header"] == "geocoding.example.com"
    assert seen["sni"] == "geocoding.example.com"
    assert seen["query"] == {"name": "Dhaka"}


def test_fetch_does_not_follow_redirects():
    def handler(request):
        return httpx.Response(302, headers={"Location": "https://169.254.169.254/"})

    status, _ = net_guard.fetch(
        "GET", "https://a.example.com/", resolver=_public, transport=httpx.MockTransport(handler)
    )
    assert status == 302


def test_run_http_tool_results_and_failures(monkeypatch):
    manifest = parse_manifest(http_manifest())

    def ok(request):
        assert request.url.params["count"] == "1" and request.url.params["name"] == "Dhaka"
        return httpx.Response(200, json={"results": [{"name": "Dhaka"}]})

    run = tool_registry.run_http_tool(
        manifest, "Dhaka", transport=httpx.MockTransport(ok), resolver=_public
    )
    assert run.ok and run.text == '{"results":[{"name":"Dhaka"}]}'

    run = tool_registry.run_http_tool(
        manifest,
        "Dhaka",
        transport=httpx.MockTransport(lambda r: httpx.Response(500, text="boom")),
        resolver=_public,
    )
    assert not run.ok and "HTTP 500" in run.text

    run = tool_registry.run_http_tool(manifest, "Dhaka", resolver=lambda h, p: ["127.0.0.1"])
    assert not run.ok and "blocked" in run.text

    run = tool_registry.run_http_tool(manifest, "   ", resolver=_public)
    assert not run.ok


def test_secret_is_read_from_the_server_and_sent_as_a_header(monkeypatch):
    data = http_manifest()
    data["http"].update(
        secret_env="EVOX_TOOL_SECRET_PLACES", secret_header="X-Api-Key", secret_prefix=""
    )
    manifest = parse_manifest(data)
    missing = tool_registry.run_http_tool(manifest, "Dhaka", resolver=_public)
    assert not missing.ok and "not set up" in missing.text

    monkeypatch.setenv("EVOX_TOOL_SECRET_PLACES", "s3cret")
    seen = {}

    def handler(request):
        seen["key"] = request.headers.get("x-api-key")
        return httpx.Response(200, json={"ok": 1})

    run = tool_registry.run_http_tool(
        manifest, "Dhaka", transport=httpx.MockTransport(handler), resolver=_public
    )
    assert run.ok and seen["key"] == "s3cret" and "s3cret" not in run.text


# ------------------------------------------------------------------ admin API
def test_only_the_owner_can_manage_tools(client, make_user, admin_headers):
    r = client.get(f"{BASE}/admin/tools")
    assert r.status_code == 401
    _, user_headers = make_user()
    for method, path in [("get", "/admin/tools"), ("post", "/admin/tools"), ("delete", "/admin/tools/x")]:
        kwargs = {"json": {"manifest": open_url_manifest()}} if method == "post" else {}
        r = getattr(client, method)(f"{BASE}{path}", headers=user_headers, **kwargs)
        assert r.status_code == 403, (method, r.text)
        assert r.json()["detail"]["code"] == "admin_only"


def test_install_upgrade_versions_and_rollback(client, admin_headers):
    post = lambda manifest: client.post(  # noqa: E731
        f"{BASE}/admin/tools", json={"manifest": manifest}, headers=admin_headers
    )
    r = post(open_url_manifest())
    assert r.status_code == 201 and r.json()["outcome"] == "created"

    assert post(open_url_manifest()).json()["outcome"] == "unchanged"

    changed = open_url_manifest(title="উইকি পেজ")
    r = post(changed)  # same version, other content
    assert (r.status_code, r.json()["detail"]["code"]) == (409, "version_exists")

    r = post(open_url_manifest(version="1.1.0", title="উইকি পেজ"))
    assert r.json()["outcome"] == "upgraded" and r.json()["tool"]["version"] == "1.1.0"
    assert r.json()["tool"]["versions"] == ["1.1.0", "1.0.0"]

    r = post(open_url_manifest(version="0.9.0"))
    assert (r.status_code, r.json()["detail"]["code"]) == (409, "version_older")

    r = client.post(
        f"{BASE}/admin/tools/wiki_bn/rollback", json={"version": "1.0.0"}, headers=admin_headers
    )
    assert r.status_code == 200 and r.json()["version"] == "1.0.0" and r.json()["title"] == "উইকি"
    r = client.post(
        f"{BASE}/admin/tools/wiki_bn/rollback", json={"version": "7.7.7"}, headers=admin_headers
    )
    assert r.status_code == 404


def test_bad_manifest_gives_a_clear_message(client, admin_headers):
    r = client.post(
        f"{BASE}/admin/tools",
        json={"manifest": open_url_manifest(name="play_song")},
        headers=admin_headers,
    )
    assert r.status_code == 422 and r.json()["detail"]["code"] == "bad_manifest"
    assert "built-in" in r.json()["detail"]["message"]
    r = client.post(
        f"{BASE}/admin/tools/validate", json={"manifest": open_url_manifest()}, headers=admin_headers
    )
    assert r.status_code == 200 and r.json()["name"] == "wiki_bn"
    assert client.get(f"{BASE}/admin/tools", headers=admin_headers).json() == []  # validate saves nothing


def test_switch_off_and_delete(client, make_user, admin_headers):
    client.post(f"{BASE}/admin/tools", json={"manifest": open_url_manifest()}, headers=admin_headers)
    _, user_headers = make_user()
    names = lambda: [t["name"] for t in client.get(f"{BASE}/tools/registry", headers=user_headers).json()["tools"]]  # noqa: E731
    assert names() == ["wiki_bn"]

    r = client.patch(f"{BASE}/admin/tools/wiki_bn", json={"enabled": False}, headers=admin_headers)
    assert r.status_code == 200 and r.json()["enabled"] is False
    assert names() == []

    # an upgrade keeps the switch where the owner left it
    r = client.post(
        f"{BASE}/admin/tools",
        json={"manifest": open_url_manifest(version="1.0.1")},
        headers=admin_headers,
    )
    assert r.json()["tool"]["enabled"] is False

    assert client.delete(f"{BASE}/admin/tools/wiki_bn", headers=admin_headers).status_code == 204
    assert client.get(f"{BASE}/admin/tools", headers=admin_headers).json() == []
    assert client.delete(f"{BASE}/admin/tools/wiki_bn", headers=admin_headers).status_code == 404


def test_admin_only_tools_are_hidden_from_users(client, make_user, admin_headers):
    client.post(
        f"{BASE}/admin/tools",
        json={"manifest": open_url_manifest(audience="admin")},
        headers=admin_headers,
    )
    _, user_headers = make_user()
    assert client.get(f"{BASE}/tools/registry", headers=user_headers).json()["tools"] == []
    assert len(client.get(f"{BASE}/tools/registry", headers=admin_headers).json()["tools"]) == 1


def test_registry_gives_the_phone_the_template_and_no_secrets(client, make_user, admin_headers):
    client.post(f"{BASE}/admin/tools", json={"manifest": open_url_manifest()}, headers=admin_headers)
    client.post(f"{BASE}/admin/tools", json={"manifest": http_manifest()}, headers=admin_headers)
    _, user_headers = make_user()
    tools = client.get(f"{BASE}/tools/registry", headers=user_headers).json()["tools"]
    by_name = {t["name"]: t for t in tools}
    assert by_name["wiki_bn"]["template"].startswith("https://bn.wikipedia.org/")
    assert "template" not in by_name["place_lookup"]
    assert "geocoding.example.com" not in json.dumps(tools)


# ------------------------------------------------------------------ pack files
def test_pack_folder_installs_and_skips_bad_files(client, tmp_path):
    (tmp_path / "good.evoxtool.json").write_text(json.dumps(open_url_manifest()), encoding="utf-8")
    (tmp_path / "broken.evoxtool.json").write_text("{not json", encoding="utf-8")
    (tmp_path / "evil.evoxtool.json").write_text(
        json.dumps(open_url_manifest(name="call")), encoding="utf-8"
    )
    (tmp_path / "ignored.json").write_text("{}", encoding="utf-8")
    with client.session_factory() as db:
        report = tool_registry.sync_pack_files(db, tmp_path)
    assert [line.split(":")[0] for line in report] == [
        "broken.evoxtool.json",
        "evil.evoxtool.json",
        "good.evoxtool.json",
    ]
    assert report[2].endswith("created")
    with client.session_factory() as db:
        assert tool_registry.sync_pack_files(db, tmp_path)[2].endswith("unchanged")
    assert tool_registry.sync_pack_files(None, tmp_path / "missing") == []


def test_the_shipped_example_packs_are_valid():
    from pathlib import Path

    folder = Path(__file__).resolve().parents[1] / "tool_packs"
    files = sorted(folder.glob("*.evoxtool.json"))
    assert files
    for path in files:
        parse_manifest(json.loads(path.read_text(encoding="utf-8")))


# ------------------------------------------------------------------ chat integration
class ScriptedProvider:
    name = "script"

    def __init__(self, *texts):
        self.texts = list(texts)
        self.systems, self.calls = [], []

    def is_configured(self):
        return True

    def generate(self, system, turns):
        self.systems.append(system)
        self.calls.append(list(turns))
        return LLMResult(self.texts.pop(0), 10, 5, 15, "script", "s-1")


def _use(provider):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])


def test_prompt_lists_installed_tools_and_instructions(client, make_user, admin_headers):
    client.post(f"{BASE}/admin/tools", json={"manifest": open_url_manifest()}, headers=admin_headers)
    instruction = {
        "schema": "evox-tool/1",
        "name": "tutor_style",
        "version": "1.0.0",
        "title": "Tutor",
        "description": "Explain things like a patient tutor.",
        "kind": "instruction",
        "instruction": {"text": "Explain step by step in very simple Bangla."},
    }
    client.post(f"{BASE}/admin/tools", json={"manifest": instruction}, headers=admin_headers)
    provider = ScriptedProvider("ok")
    _use(provider)
    _, h = make_user()
    assert client.post(f"{BASE}/chat", json={"message": "hi"}, headers=h).status_code == 200
    system = provider.systems[0]
    assert "wiki_bn" in system and "step by step in very simple Bangla" in system


def test_chat_runs_a_server_tool_and_answers_from_its_result(client, make_user, admin_headers, monkeypatch):
    client.post(f"{BASE}/admin/tools", json={"manifest": http_manifest()}, headers=admin_headers)
    ran = []

    def fake_run(manifest, arg, **kwargs):
        ran.append((manifest.name, arg))
        return tool_registry.ToolRun(manifest.name, True, '{"country":"Bangladesh"}')

    monkeypatch.setattr(tool_registry, "run_http_tool", fake_run)
    provider = ScriptedProvider(
        "দেখছি। [[action:place_lookup|Dhaka]]", "ঢাকা বাংলাদেশে। [[action:place_lookup|x]]"
    )
    _use(provider)
    _, h = make_user()
    r = client.post(f"{BASE}/chat", json={"message": "ঢাকা কোথায়?"}, headers=h)
    assert r.status_code == 200, r.text
    assert r.json()["reply"]["content"] == "ঢাকা বাংলাদেশে।"  # tags of server tools never reach the phone
    assert ran == [("place_lookup", "Dhaka")]
    assert len(provider.calls) == 2
    follow_up = provider.calls[1][-1].content
    assert "Bangladesh" in follow_up and "ডেটা" in follow_up
    assert r.json()["usage"]["tokens_today"] == 30  # both AI calls are counted


def test_chat_ignores_tags_of_tools_that_are_off(client, make_user, admin_headers, monkeypatch):
    client.post(f"{BASE}/admin/tools", json={"manifest": http_manifest()}, headers=admin_headers)
    client.patch(f"{BASE}/admin/tools/place_lookup", json={"enabled": False}, headers=admin_headers)
    monkeypatch.setattr(
        tool_registry, "run_http_tool", lambda *a, **k: pytest.fail("must not run a disabled tool")
    )
    provider = ScriptedProvider("[[action:place_lookup|Dhaka]]")
    _use(provider)
    _, h = make_user()
    assert client.post(f"{BASE}/chat", json={"message": "x"}, headers=h).status_code == 200
    assert len(provider.calls) == 1
