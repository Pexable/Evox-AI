from app.services.reply_cleanup import strip_leaked_labels


def test_removes_leading_thought_line():
    assert strip_leaked_labels("thought\nআমি গান চালাচ্ছি।") == "আমি গান চালাচ্ছি।"
    assert strip_leaked_labels("Thought:\n\nHello") == "Hello"
    assert strip_leaked_labels("thought\nthought\nHi") == "Hi"


def test_keeps_normal_text():
    assert strip_leaked_labels("I thought about it.\nOK") == "I thought about it.\nOK"
    assert strip_leaked_labels("thoughtful answer") == "thoughtful answer"
    assert strip_leaked_labels("  hello  ") == "hello"


def test_never_empties_a_reply():
    assert strip_leaked_labels("thought") == "thought"
    assert strip_leaked_labels("") == ""
