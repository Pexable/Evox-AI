from app.main import app
from app.services.llm.router import LLMRouter, get_llm_router
from tests.test_tool_registry import ScriptedProvider

API = "/api/v1"
PACKS = {
    "packs": [
        {"number": 1, "label": "হ্যালো", "meaning": "হ্যালো, কেমন আছেন?"},
        {"number": 7, "label": "ধন্যবাদ", "meaning": "ধন্যবাদ জানানো"},
    ]
}


def _create(client, admin_headers, name="muku", **extra):
    r = client.post(f"{API}/admin/robots", json={"name": name, **extra}, headers=admin_headers)
    assert r.status_code == 201, r.text
    return r.json()


def _auth(key):
    return {"Authorization": f"Bearer {key}"}


def _use(*texts):
    provider = ScriptedProvider(*texts)
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    return provider


def _hear(client, key, text="হ্যালো মুকু"):
    return client.post(f"{API}/robot/hear", json={"text": text}, headers=_auth(key))


def test_key_is_shown_once_and_only_the_owner_manages_robots(client, admin_headers, make_user):
    robot = _create(client, admin_headers)
    key = robot["api_key"]
    assert key.startswith("evx_dev_") and len(key) > 40
    listed = client.get(f"{API}/admin/robots", headers=admin_headers).json()
    assert listed[0]["name"] == "muku" and "api_key" not in listed[0] and key not in str(listed)
    _, user = make_user()
    assert client.get(f"{API}/admin/robots", headers=user).status_code == 403
    assert client.post(f"{API}/admin/robots", json={"name": "x1"}, headers=user).status_code == 403
    assert client.put(f"{API}/admin/voice-packs", json=PACKS, headers=user).status_code == 403
    dup = client.post(f"{API}/admin/robots", json={"name": "muku"}, headers=admin_headers)
    assert dup.json()["detail"]["code"] == "robot_exists"


def test_robot_needs_its_own_key(client, admin_headers):
    robot = _create(client, admin_headers)
    assert client.get(f"{API}/robot/ping").status_code == 401
    assert client.get(f"{API}/robot/ping", headers=_auth("evx_dev_wrong")).status_code == 401
    owner_login = client.post(
        f"{API}/auth/login", json={"email": "owner@evox.dev", "password": "OwnerPass123!"}
    ).json()["access_token"]
    # a normal login token is not a robot key
    assert client.get(f"{API}/robot/ping", headers=_auth(owner_login)).status_code == 401
    ok = client.get(f"{API}/robot/ping", headers=_auth(robot["api_key"]))
    assert ok.status_code == 200 and ok.json() == {"ok": True, "robot": "muku"}


def test_hear_returns_a_voice_pack_number(client, admin_headers):
    key = _create(client, admin_headers)["api_key"]
    client.put(f"{API}/admin/voice-packs", json=PACKS, headers=admin_headers)
    provider = _use('{"reply":"হ্যালো, কেমন আছেন?","voice_pack":1}')
    r = _hear(client, key)
    assert r.status_code == 200, r.text
    assert r.json() == {
        "play": "voice_pack", "voice_pack": 1, "reply": "হ্যালো, কেমন আছেন?", "provider": "script",
    }
    # the AI was told the recorded lines and how to answer
    assert "1: হ্যালো" in provider.systems[0] and "7: ধন্যবাদ" in provider.systems[0]
    assert provider.calls[0][-1].content == "হ্যালো মুকু"


def test_hear_returns_text_when_no_pack_fits_and_ignores_made_up_numbers(client, admin_headers):
    key = _create(client, admin_headers)["api_key"]
    client.put(f"{API}/admin/voice-packs", json=PACKS, headers=admin_headers)
    _use('{"reply":"আজ আকাশ মেঘলা।","voice_pack":null}', '{"reply":"ঠিক আছে","voice_pack":99}', "সরাসরি লেখা উত্তর")
    first = _hear(client, key, "আজ আবহাওয়া কেমন?").json()
    assert (first["play"], first["voice_pack"], first["reply"]) == ("text", None, "আজ আকাশ মেঘলা।")
    assert _hear(client, key).json()["voice_pack"] is None
    assert _hear(client, key).json()["reply"] == "সরাসরি লেখা উত্তর"


def test_robot_keeps_context_between_sentences(client, admin_headers):
    key = _create(client, admin_headers)["api_key"]
    provider = _use('{"reply":"এক","voice_pack":null}', '{"reply":"দুই","voice_pack":null}')
    _hear(client, key, "প্রথম কথা")
    _hear(client, key, "দ্বিতীয় কথা")
    second_turns = [t.content for t in provider.calls[1]]
    assert second_turns[0] == "প্রথম কথা" and second_turns[-1] == "দ্বিতীয় কথা"


def test_robot_is_not_limited_by_the_daily_chat_quota(client, admin_headers):
    key = _create(client, admin_headers, rate_limit_per_minute=0)["api_key"]
    _use(*['{"reply":"ok","voice_pack":null}'] * 12)
    # the test server limits ordinary users to 3 requests a day; the robot goes far beyond that
    assert all(_hear(client, key, f"কথা {i}").status_code == 200 for i in range(12))
    robot = client.get(f"{API}/admin/robots", headers=admin_headers).json()[0]
    assert robot["requests_total"] == 12 and robot["tokens_total"] == 12 * 15 and robot["last_seen_at"]


def test_safety_brake_and_switch_off(client, admin_headers):
    robot = _create(client, admin_headers, rate_limit_per_minute=2)
    key = robot["api_key"]
    _use(*['{"reply":"ok","voice_pack":null}'] * 5)
    assert _hear(client, key).status_code == 200 and _hear(client, key).status_code == 200
    third = _hear(client, key)
    assert (third.status_code, third.json()["detail"]["code"]) == (429, "robot_rate_limited")

    client.patch(f"{API}/admin/robots/{robot['id']}", json={"enabled": False}, headers=admin_headers)
    off = _hear(client, key)
    assert (off.status_code, off.json()["detail"]["code"]) == (403, "robot_disabled")
    client.patch(f"{API}/admin/robots/{robot['id']}", json={"enabled": True, "rate_limit_per_minute": 0}, headers=admin_headers)
    assert _hear(client, key).status_code == 200


def test_rotating_the_key_stops_the_old_one(client, admin_headers):
    robot = _create(client, admin_headers)
    old = robot["api_key"]
    new = client.post(f"{API}/admin/robots/{robot['id']}/rotate-key", headers=admin_headers).json()["api_key"]
    assert new != old
    assert client.get(f"{API}/robot/ping", headers=_auth(old)).status_code == 401
    assert client.get(f"{API}/robot/ping", headers=_auth(new)).status_code == 200
    assert client.delete(f"{API}/admin/robots/{robot['id']}", headers=admin_headers).status_code == 204
    assert client.get(f"{API}/robot/ping", headers=_auth(new)).status_code == 401


def test_input_checks(client, admin_headers):
    key = _create(client, admin_headers)["api_key"]
    assert _hear(client, key, "   ").status_code == 422
    assert _hear(client, key, "ক" * 501).status_code == 422
    assert client.post(f"{API}/robot/hear", json={}, headers=_auth(key)).status_code == 422


def test_voice_pack_list_rules(client, admin_headers):
    key = _create(client, admin_headers)["api_key"]
    assert client.put(f"{API}/admin/voice-packs", json=PACKS, headers=admin_headers).status_code == 200
    assert [p["number"] for p in client.get(f"{API}/robot/voice-packs", headers=_auth(key)).json()] == [1, 7]
    dup = {"packs": [{"number": 3, "label": "a"}, {"number": 3, "label": "b"}]}
    assert client.put(f"{API}/admin/voice-packs", json=dup, headers=admin_headers).status_code == 422
    bad = {"packs": [{"number": 0, "label": "a"}]}
    assert client.put(f"{API}/admin/voice-packs", json=bad, headers=admin_headers).status_code == 422
    assert client.delete(f"{API}/admin/voice-packs/7", headers=admin_headers).status_code == 204
    assert client.delete(f"{API}/admin/voice-packs/7", headers=admin_headers).status_code == 404
    # the failed replacements above changed nothing
    assert [p["number"] for p in client.get(f"{API}/admin/voice-packs", headers=admin_headers).json()] == [1]
