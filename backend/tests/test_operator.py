import json

from app.main import app
from app.services.llm.router import LLMRouter, get_llm_router
from tests.test_tool_registry import BASE, ScriptedProvider

NODES = [
    {"id": 1, "text": "Search", "kind": "edit", "edit": True},
    {"id": 2, "text": "Password", "kind": "edit", "edit": True, "password": True},
    {"id": 3, "text": "রিটার্ন জমা দিন", "kind": "button", "click": True},
    {"id": 4, "text": "Next", "kind": "button", "click": True},
]


def _step(client, h, reply, nodes=NODES, goal="test", step=0):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([ScriptedProvider(reply)])
    r = client.post(
        f"{BASE}/operator/step",
        json={"goal": goal, "step": step, "package": "com.android.chrome", "nodes": nodes, "history": []},
        headers=h,
    )
    assert r.status_code == 200, r.text
    return r.json()


def _ai(action, say="ঠিক আছে"):
    return json.dumps({"say": say, "action": action})


def test_click_on_a_normal_button_needs_no_confirmation(client, make_user):
    _, h = make_user()
    out = _step(client, h, _ai({"type": "click", "id": 4}))
    assert out["action"] == {"type": "click", "id": 4, "label": "Next"} and out["needs_confirm"] is False


def test_submit_like_button_always_needs_confirmation(client, make_user):
    _, h = make_user()
    out = _step(client, h, _ai({"type": "click", "id": 3}))
    assert out["action"]["type"] == "click" and out["action"]["label"] == "রিটার্ন জমা দিন"
    assert out["needs_confirm"] is True


def test_ai_cannot_type_into_a_password_field(client, make_user):
    _, h = make_user()
    out = _step(client, h, _ai({"type": "type", "id": 2, "text": "secret123"}))
    assert out["action"]["type"] == "ask_user" and "secret123" not in json.dumps(out)


def test_unknown_node_and_unknown_action_become_fail(client, make_user):
    _, h = make_user()
    out = _step(client, h, _ai({"type": "click", "id": 99}))
    assert out["action"]["type"] == "retry" and "99" in out["action"]["message"]
    assert _step(client, h, _ai({"type": "run_shell", "cmd": "rm -rf /"}))["action"]["type"] == "fail"
    assert _step(client, h, "not json at all")["action"]["type"] == "fail"


def test_open_url_only_allows_public_https():
    # Called directly (no HTTP): five requests in one test would hit the daily quota.
    from app.services.operator_service import validate_action

    ok, _, _ = validate_action({"type": "open_url", "url": "https://example.com/a"}, [])
    assert ok["type"] == "open_url"
    for bad in ("http://example.com", "https://127.0.0.1/x", "javascript:alert(1)", "https://localhost/"):
        action, _, _ = validate_action({"type": "open_url", "url": bad}, [])
        assert action["type"] == "fail", bad


def test_password_text_is_never_sent_to_the_ai(client, make_user):
    _, h = make_user()
    provider = ScriptedProvider(_ai({"type": "done", "message": "ok"}))
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    nodes = [{"id": 1, "text": "hunter2", "kind": "edit", "edit": True, "password": True}]
    r = client.post(
        f"{BASE}/operator/step",
        json={"goal": "x", "step": 0, "package": "p", "nodes": nodes, "history": []},
        headers=h,
    )
    assert r.status_code == 200
    assert "hunter2" not in provider.calls[0][0].content


def test_requires_login_and_limits_steps(client, make_user):
    assert client.post(f"{BASE}/operator/step", json={"goal": "x", "step": 0}).status_code in (401, 403)
    _, h = make_user()
    r = client.post(f"{BASE}/operator/step", json={"goal": "x", "step": 41, "nodes": []}, headers=h)
    assert r.status_code == 422


def test_scroll_without_a_valid_id_uses_the_first_scrollable_node():
    from app.services.operator_service import sanitize_nodes, validate_action

    nodes = sanitize_nodes([{"id": 5, "text": "page", "kind": "other", "scroll": True}])
    action, confirm, _ = validate_action({"type": "scroll", "dir": "down"}, nodes)
    assert action == {"type": "scroll", "id": 5, "dir": "down"} and confirm is False
    # nothing scrollable on the screen: the AI is told to look again
    none, _, _ = validate_action({"type": "scroll"}, sanitize_nodes([{"id": 1, "text": "x"}]))
    assert none["type"] == "retry"
