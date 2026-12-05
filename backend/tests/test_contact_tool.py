from app.main import app
from app.services import contact_tool
from app.services.llm.base import LLMResult
from app.services.llm.router import LLMRouter, get_llm_router


class EchoProvider:
    name = "fake"

    def is_configured(self):
        return True

    def generate(self, system, turns):
        return LLMResult(
            text=turns[-1].content,
            prompt_tokens=5,
            completion_tokens=5,
            total_tokens=10,
            provider="fake",
            model="fake-1",
        )


def _use_echo():
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([EchoProvider()])


# ---- pure functions ----
def test_parse_variants_and_number():
    p = contact_tool.parse_tag_argument("Rabin / রবিন / robin / Rabin")
    assert p["name_variants"] == ["Rabin", "রবিন", "robin"]
    assert contact_tool.parse_tag_argument("+880 1711-111111")["phone_number"] == "+880 1711-111111"
    assert contact_tool.to_tag_argument(["রবিন", "Robin"], None) == "রবিন / Robin"


def test_not_found_is_explicit_and_never_starts_a_call():
    r = contact_tool.build_tool_response("Zoya", [], "not_found")
    assert r["status"] == "not_found" and r["call_started"] is False
    assert "পাওয়া যায়নি" in r["user_message_bn"]
    assert "নম্বরে" in contact_tool.build_tool_response("0171", [], by_number=True)["user_message_bn"]


def test_report_is_not_trusted_blindly():
    assert contact_tool.build_tool_response("X", [], "found_one")["status"] == "not_found"
    assert contact_tool.build_tool_response("X", ["A", "a", "B"], "not_found")["status"] == "found_multiple"
    assert contact_tool.build_tool_response("X", ["A"], "found_one")["call_started"] is False


def test_sanitize_reply():
    assert contact_tool.sanitize_reply("কল প্রস্তুত করছি। [[action:call_contact|Rabin]]") == (
        "[[action:call_contact|Rabin]]"
    )
    assert contact_tool.sanitize_reply("রবিনকে কল করছি") == contact_tool.NO_FAKE_CALL_BN
    assert contact_tool.sanitize_reply("আজ আবহাওয়া ভালো") == "আজ আবহাওয়া ভালো"


def test_guard_final_reply():
    nf = contact_tool.build_tool_response("Zoya", [])
    assert contact_tool.guard_final_reply("কল করছি", nf) == nf["user_message_bn"]
    assert contact_tool.guard_final_reply("পাওয়া যায়নি।", nf) == "পাওয়া যায়নি।"


# ---- API ----
def test_chat_drops_fake_call_text(client, make_user):
    _use_echo()
    _, h = make_user()
    r = client.post(
        "/api/v1/chat", json={"message": "কল প্রস্তুত করছি। [[action:call_contact|Zoya]]"}, headers=h
    )
    assert r.status_code == 200, r.text
    assert r.json()["reply"]["content"] == "[[action:call_contact|Zoya]]"


def test_contact_result_requires_login(client):
    assert client.post("/api/v1/tools/contact-result", json={}).status_code == 401


def test_contact_result_is_saved_in_history(client, make_user):
    _use_echo()
    _, h = make_user()
    conv = client.post("/api/v1/chat", json={"message": "hi"}, headers=h).json()["conversation_id"]
    r = client.post(
        "/api/v1/tools/contact-result",
        json={"conversation_id": conv, "query": "Zoya / জোয়া", "names": [], "status": "not_found"},
        headers=h,
    )
    assert r.status_code == 200, r.text
    data = r.json()
    assert data["status"] == "not_found" and data["call_started"] is False
    assert "Zoya" in data["user_message_bn"] and "জোয়া" not in data["user_message_bn"]
    msgs = client.get(f"/api/v1/conversations/{conv}/messages", headers=h).json()
    assert msgs[-1]["role"] == "assistant"
    assert "পাওয়া যায়নি" in msgs[-1]["content"]


def test_contact_result_other_users_chat_is_404(client, make_user):
    _use_echo()
    _, h1 = make_user("a@evox.dev")
    _, h2 = make_user("b@evox.dev")
    conv = client.post("/api/v1/chat", json={"message": "hi"}, headers=h1).json()["conversation_id"]
    r = client.post(
        "/api/v1/tools/contact-result",
        json={"conversation_id": conv, "query": "x", "status": "not_found"},
        headers=h2,
    )
    assert r.status_code == 404


def test_contact_result_without_conversation_still_answers(client, make_user):
    _, h = make_user()
    r = client.post(
        "/api/v1/tools/contact-result",
        json={"query": "Rabin", "names": ["Rabin"], "status": "found_one"},
        headers=h,
    )
    assert r.status_code == 200
    assert r.json()["status"] == "found_one"
