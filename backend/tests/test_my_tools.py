from types import SimpleNamespace

import pytest

from app.main import app
from app.services import net_guard, tool_registry
from app.services.llm.router import LLMRouter, get_llm_router
from tests.test_tool_registry import BASE, ScriptedProvider, http_manifest, open_url_manifest


@pytest.fixture(autouse=True)
def _public_dns(monkeypatch):
    # No real DNS in tests: every host counts as public, unless a test passes a literal IP.
    real = net_guard.check_url

    def fake(url, **kwargs):
        return real(url, resolver=lambda host, port: ["8.8.8.8"], **kwargs)

    monkeypatch.setattr(net_guard, "check_url", fake)


def test_user_adds_a_personal_tool_and_only_they_see_it(client, make_user):
    _, alice = make_user("alice@evox.dev")
    _, bob = make_user("bob@evox.dev")
    r = client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=alice)
    assert r.status_code == 201, r.text
    assert r.json()["outcome"] == "created"
    assert [t["name"] for t in client.get(f"{BASE}/my-tools", headers=alice).json()] == ["wiki_bn"]
    assert client.get(f"{BASE}/my-tools", headers=bob).json() == []
    # the phone of Alice can open it, Bob's phone does not even know it
    mine = client.get(f"{BASE}/tools/registry", headers=alice).json()["tools"]
    assert [t["name"] for t in mine] == ["wiki_bn"]
    assert client.get(f"{BASE}/tools/registry", headers=bob).json()["tools"] == []


def test_same_tool_again_is_unchanged_and_a_new_version_replaces_it(client, make_user):
    _, h = make_user()
    client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=h)
    again = client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=h)
    assert again.status_code == 200 and again.json()["outcome"] == "unchanged"
    newer = client.post(
        f"{BASE}/my-tools", json={"manifest": open_url_manifest(version="1.1.0")}, headers=h
    )
    assert newer.json()["outcome"] == "replaced" and newer.json()["tool"]["version"] == "1.1.0"


@pytest.mark.parametrize(
    "http_changes, code",
    [
        ({"secret_env": "EVOX_TOOL_SECRET_PLACES"}, "personal_secret"),
        ({"method": "POST"}, "personal_get_only"),
        ({"url": "https://127.0.0.1/v1/search"}, "unsafe_url"),
    ],
)
def test_personal_http_tools_are_restricted(client, make_user, http_changes, code):
    manifest = http_manifest()
    manifest["http"].update(http_changes)
    _, h = make_user()
    r = client.post(f"{BASE}/my-tools", json={"manifest": manifest}, headers=h)
    assert r.status_code in (409, 422), r.text
    assert code in r.text


def test_a_personal_tool_cannot_take_an_owner_tool_name(client, make_user, admin_headers):
    client.post(f"{BASE}/admin/tools", json={"manifest": open_url_manifest()}, headers=admin_headers)
    _, h = make_user()
    r = client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=h)
    assert r.status_code == 409 and "name_taken" in r.text


def test_limit_per_user(client, make_user, monkeypatch):
    real = tool_registry.get_settings()
    monkeypatch.setattr(
        tool_registry,
        "get_settings",
        lambda: SimpleNamespace(
            tools_per_user_max=1,
            tools_max_installed=real.tools_max_installed,
            tools_in_prompt_max=real.tools_in_prompt_max,
            tools_allow_private_network=False,
        ),
    )
    _, h = make_user()
    assert client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=h).status_code == 201
    second = open_url_manifest(name="wiki_two")
    r = client.post(f"{BASE}/my-tools", json={"manifest": second}, headers=h)
    assert r.status_code == 409 and "too_many_tools" in r.text


def test_switch_off_delete_and_other_users_cannot_touch_it(client, make_user):
    _, alice = make_user("alice@evox.dev")
    _, bob = make_user("bob@evox.dev")
    client.post(f"{BASE}/my-tools", json={"manifest": open_url_manifest()}, headers=alice)
    assert client.patch(f"{BASE}/my-tools/wiki_bn", json={"enabled": True}, headers=bob).status_code == 404
    assert client.delete(f"{BASE}/my-tools/wiki_bn", headers=bob).status_code == 404
    off = client.patch(f"{BASE}/my-tools/wiki_bn", json={"enabled": False}, headers=alice)
    assert off.status_code == 200 and off.json()["enabled"] is False
    assert client.get(f"{BASE}/tools/registry", headers=alice).json()["tools"] == []
    assert client.delete(f"{BASE}/my-tools/wiki_bn", headers=alice).status_code == 204
    assert client.get(f"{BASE}/my-tools", headers=alice).json() == []


def test_chat_runs_a_personal_server_tool_with_the_personal_flag(client, make_user, monkeypatch):
    _, h = make_user()
    client.post(f"{BASE}/my-tools", json={"manifest": http_manifest()}, headers=h)
    seen = []

    def fake_run(manifest, arg, **kwargs):
        seen.append((manifest.name, arg, kwargs.get("personal")))
        return tool_registry.ToolRun(manifest.name, True, '{"country":"Bangladesh"}')

    monkeypatch.setattr(tool_registry, "run_http_tool", fake_run)
    provider = ScriptedProvider("[[action:place_lookup|Dhaka]]", "ঢাকা বাংলাদেশে।")
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    r = client.post(f"{BASE}/chat", json={"message": "ঢাকা কোথায়?"}, headers=h)
    assert r.status_code == 200, r.text
    assert seen == [("place_lookup", "Dhaka", True)]


def test_personal_tool_never_runs_with_a_server_secret_or_private_network():
    manifest = tool_registry.parse_manifest(http_manifest())
    spec = manifest.http.model_copy(update={"secret_env": "EVOX_TOOL_SECRET_X"})
    hacked = manifest.model_copy(update={"http": spec})
    run = tool_registry.run_http_tool(hacked, "x", personal=True)
    assert not run.ok
