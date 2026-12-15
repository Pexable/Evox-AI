from app.services.robot_reply import Pack, build_system_prompt, parse_robot_reply

PACKS = {1: Pack(1, "হ্যালো", "হ্যালো, কেমন আছেন?"), 12: Pack(12, "ধন্যবাদ", "")}


def test_json_answer_with_pack():
    assert parse_robot_reply('{"reply":"হ্যালো!","voice_pack":1}', PACKS) == ("হ্যালো!", 1)
    assert parse_robot_reply('```json\n{"reply":"ok","voice_pack":null}\n```', PACKS) == ("ok", None)
    assert parse_robot_reply('{"reply":"","voice_pack":"1"}', PACKS) == ("হ্যালো, কেমন আছেন?", 1)


def test_unknown_or_wrong_type_pack_numbers_are_ignored():
    assert parse_robot_reply('{"reply":"x","voice_pack":99}', PACKS) == ("x", None)
    assert parse_robot_reply('{"reply":"hi","voice_pack":true}', PACKS) == ("hi", None)


def test_plain_text_and_bare_number_fallbacks():
    assert parse_robot_reply("12", PACKS) == ("ধন্যবাদ", 12)
    assert parse_robot_reply("12", {}) == ("12", None)
    assert parse_robot_reply("thought\nঠিক আছে", PACKS) == ("ঠিক আছে", None)
    assert parse_robot_reply("", PACKS) == ("", None)
    assert parse_robot_reply('{"broken": ', PACKS)[1] is None


def test_spoken_text_is_clean_and_short():
    assert parse_robot_reply("**বাংলা** উত্তর [[action:call|017]]", PACKS) == ("বাংলা উত্তর", None)
    assert len(parse_robot_reply("ক" * 900, PACKS)[0]) == 400


def test_prompt_lists_packs():
    prompt = build_system_prompt("Muku", list(PACKS.values()), lang="bn")
    assert "1: হ্যালো — হ্যালো, কেমন আছেন?" in prompt and "null" in prompt
    assert "ভয়েস প্যাক (" not in build_system_prompt("Muku", [])
