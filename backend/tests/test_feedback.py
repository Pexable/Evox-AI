from app.main import app
from app.services.llm.router import LLMRouter, get_llm_router
from tests.test_tool_registry import BASE, ScriptedProvider


def _chat(client, h, provider, text="ঢাকা কোথায়?", conversation_id=None):
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    body = {"message": text}
    if conversation_id:
        body["conversation_id"] = conversation_id
    r = client.post(f"{BASE}/chat", json=body, headers=h)
    assert r.status_code == 200, r.text
    return r.json()


def test_thumbs_up_is_saved_without_creating_a_lesson(client, make_user):
    _, h = make_user()
    data = _chat(client, h, ScriptedProvider("ঢাকা বাংলাদেশের রাজধানী।"))
    mid = data["reply"]["id"]
    r = client.post(f"{BASE}/feedback/messages/{mid}", json={"rating": 1}, headers=h)
    assert r.status_code == 200 and r.json()["rating"] == 1 and r.json()["lesson_saved"] is False
    ratings = client.get(f"{BASE}/feedback/conversations/{data['conversation_id']}", headers=h).json()
    assert ratings["ratings"] == {str(mid): 1}


def test_thumbs_down_with_a_correction_becomes_a_visible_lesson_used_next_time(client, make_user):
    _, h = make_user()
    data = _chat(client, h, ScriptedProvider("Dhaka is a city."), text="ঢাকা কোথায়?")
    mid = data["reply"]["id"]
    r = client.post(
        f"{BASE}/feedback/messages/{mid}",
        json={"rating": -1, "correction": "সবসময় ছোট বাংলা বাক্যে উত্তর দাও"},
        headers=h,
    )
    assert r.status_code == 200 and r.json()["lesson_saved"] is True
    memories = client.get(f"{BASE}/memories", headers=h).json()
    lessons = [m for m in memories if m["category"] == "lesson"]
    assert len(lessons) == 1 and "ছোট বাংলা বাক্যে" in lessons[0]["content"]
    assert lessons[0]["source"] == "feedback"

    provider = ScriptedProvider("ঠিক আছে।")
    _chat(client, h, provider, text="ঢাকা কোথায়?")
    assert "User Lessons" in provider.systems[0] and "ছোট বাংলা বাক্যে" in provider.systems[0]


def test_correcting_the_same_answer_again_updates_the_lesson(client, make_user):
    _, h = make_user()
    mid = _chat(client, h, ScriptedProvider("x"))["reply"]["id"]
    client.post(f"{BASE}/feedback/messages/{mid}", json={"rating": -1, "correction": "প্রথম সংশোধন"}, headers=h)
    client.post(f"{BASE}/feedback/messages/{mid}", json={"rating": -1, "correction": "দ্বিতীয় সংশোধন"}, headers=h)
    lessons = [m for m in client.get(f"{BASE}/memories", headers=h).json() if m["category"] == "lesson"]
    assert len(lessons) == 1 and "দ্বিতীয় সংশোধন" in lessons[0]["content"]


def test_lesson_is_not_saved_when_learning_is_off_or_it_looks_secret(client, make_user):
    _, h = make_user()
    mid = _chat(client, h, ScriptedProvider("x"))["reply"]["id"]
    secret = client.post(
        f"{BASE}/feedback/messages/{mid}",
        json={"rating": -1, "correction": "my password is hunter2"},
        headers=h,
    ).json()
    assert secret["lesson_saved"] is False and secret["reason"] == "sensitive"
    client.patch(f"{BASE}/memories/settings/learning", json={"enabled": False}, headers=h)
    off = client.post(
        f"{BASE}/feedback/messages/{mid}", json={"rating": -1, "correction": "ছোট করে বলো"}, headers=h
    ).json()
    assert off["lesson_saved"] is False and off["reason"] == "learning_off"


def test_only_your_own_answers_can_be_rated(client, make_user):
    _, alice = make_user("alice@evox.dev")
    _, bob = make_user("bob@evox.dev")
    data = _chat(client, alice, ScriptedProvider("x"))
    mid = data["reply"]["id"]
    assert client.post(f"{BASE}/feedback/messages/{mid}", json={"rating": 1}, headers=bob).status_code == 404
    msgs = client.get(f"{BASE}/conversations/{data['conversation_id']}/messages", headers=alice).json()
    user_msg = next(m for m in msgs if m["role"] == "user")
    assert client.post(f"{BASE}/feedback/messages/{user_msg['id']}", json={"rating": 1}, headers=alice).status_code == 422
    assert client.get(f"{BASE}/feedback/conversations/{data['conversation_id']}", headers=bob).status_code == 404
