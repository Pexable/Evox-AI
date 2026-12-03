from app.main import app
from app.services.llm.base import LLMResult
from app.services.llm.router import LLMRouter, get_llm_router


class FakeMemoryProvider:
    name = "fake"

    def __init__(self) -> None:
        self.last_system: str | None = None

    def is_configured(self) -> bool:
        return True

    def generate(self, system: str, turns: list) -> LLMResult:
        self.last_system = system
        return LLMResult(
            text="বুঝে নিয়েছি।",
            prompt_tokens=10,
            completion_tokens=5,
            total_tokens=15,
            provider="fake",
            model="fake-1",
        )


def test_memory_crud_and_user_isolation(client, make_user) -> None:
    _, alice = make_user("alice@evox.dev")
    _, bob = make_user("bob@evox.dev")

    create_res = client.post(
        "/api/v1/memories",
        json={
            "category": "preference",
            "title": "সংক্ষিপ্ত উত্তর",
            "content": "সরাসরি কাজের কোড ও সংক্ষিপ্ত ব্যাখ্যা পছন্দ করি",
        },
        headers=alice,
    )
    assert create_res.status_code == 201
    memory_id = create_res.json()["id"]

    assert client.get("/api/v1/memories", headers=bob).json() == []
    assert (
        client.patch(
            f"/api/v1/memories/{memory_id}",
            json={"title": "বদলে ফেলা নাম"},
            headers=bob,
        ).status_code
        == 404
    )
    assert client.delete(f"/api/v1/memories/{memory_id}", headers=bob).status_code == 404

    edit_res = client.patch(
        f"/api/v1/memories/{memory_id}",
        json={
            "category": "dislike",
            "content": "অপ্রয়োজনীয় বড় ভূমিকা অপছন্দ",
        },
        headers=alice,
    )
    assert edit_res.status_code == 200
    assert edit_res.json()["category"] == "dislike"
    assert edit_res.json()["content"] == "অপ্রয়োজনীয় বড় ভূমিকা অপছন্দ"

    del_res = client.delete(f"/api/v1/memories/{memory_id}", headers=alice)
    assert del_res.status_code == 204
    assert client.get("/api/v1/memories", headers=alice).json() == []


def test_memory_included_in_chat_prompt(client, make_user) -> None:
    provider = FakeMemoryProvider()
    app.dependency_overrides[get_llm_router] = lambda: LLMRouter([provider])
    _, alice = make_user("alice@evox.dev")

    client.post(
        "/api/v1/memories",
        json={
            "category": "preference",
            "title": "উত্তরের ভাষা",
            "content": "সহজ বাংলায় উত্তর দিতে হবে",
        },
        headers=alice,
    )

    chat_res = client.post(
        "/api/v1/chat",
        json={"message": "একটা হেল্প দাও"},
        headers=alice,
    )
    assert chat_res.status_code == 200
    assert provider.last_system is not None
    assert "সহজ বাংলায় উত্তর দিতে হবে" in provider.last_system
