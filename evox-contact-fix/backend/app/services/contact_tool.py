"""Contact search tool: schema, argument handling and the "no fake action" guard.

Contacts live only on the phone, so the server cannot search them. The flow is:

1. The AI asks for a contact search (tag ``[[action:call_contact|Rabin / রবিন]]`` today,
   or the ``search_contact`` function in CONTACT_TOOL_SCHEMA when function calling is used).
2. The phone searches its own contacts and reports only the matched NAMES
   (never phone numbers) to ``POST /tools/contact-result``.
3. ``build_tool_response`` turns that report into a structured answer. When nothing was
   found, the answer says so clearly in Bangla and ``call_started`` is always False.

This module uses only the standard library, so it is easy to test.
"""
from __future__ import annotations

import re
from typing import Any

# --------------------------------------------------------------------------- schema
CONTACT_TOOL_SCHEMA: dict[str, Any] = {
    "name": "search_contact",
    "description": (
        "ব্যবহারকারীর ফোনের কন্টাক্ট লিস্টে নাম বা নম্বর দিয়ে খোঁজে। কাউকে কল করতে বললে বা "
        "কারও নম্বর জানতে চাইলে এটি কল করো। ফলাফল আসার আগে ব্যবহারকারীকে কিছু বলবে না। "
        "কন্টাক্টে কে আছে তুমি জানো না, শুধু এই টুলের রেজাল্টই সত্য। নামের সব সম্ভাব্য বানান "
        "name_variants-এ দাও। ব্যবহারকারী নম্বর দিলে phone_number দাও। নাম বা নম্বর অন্তত একটি থাকতেই হবে।"
    ),
    "parameters": {
        "type": "object",
        "properties": {
            "name_variants": {
                "type": "array",
                "items": {"type": "string"},
                "description": (
                    "নামের ভ্যারিয়েশন: বাংলা বানান ও সব সম্ভাব্য ইংরেজি বানান (৩-৭টি)। "
                    'যেমন ["রবিন", "Robin", "Rabin"]। ভাই/আপু/bhai/sir/পদবি বাদ দাও।'
                ),
            },
            "phone_number": {
                "type": "string",
                "description": "ব্যবহারকারী নম্বর বললে সেই নম্বর, যেমন বলেছে তেমনই। না বললে বাদ দাও।",
            },
            "purpose": {
                "type": "string",
                "enum": ["call", "lookup"],
                "description": "call = কল করতে চায় (ব্যবহারকারী নিশ্চিত করবে), lookup = শুধু নাম/নম্বর জানতে চায়।",
            },
        },
        "required": ["purpose"],
    },
}

MAX_VARIANTS = 7
MAX_NAMES = 5
FOUND_STATUSES = ("found_one", "found_multiple")
ALL_STATUSES = FOUND_STATUSES + ("not_found", "permission_denied", "error")

CALL_TOOLS = ("call_contact", "call")

# ----------------------------------------------------------- arguments <-> tag text
_VARIANT_SPLIT = re.compile(r"[/|,]")
_LETTERS = re.compile(r"[A-Za-z\u0980-\u09FF]")


def looks_like_number(text: str) -> bool:
    """True for '+880 1711-111111' style text: no letters and at least 5 digits."""
    t = text.strip()
    if not t or _LETTERS.search(t):
        return False
    return len(re.findall(r"[0-9]", t)) >= 5


def parse_tag_argument(arg: str) -> dict[str, Any]:
    """'Rabin / রবিন / Robin' -> {'name_variants': [...], 'phone_number': None} (or a number)."""
    arg = (arg or "").strip()
    if looks_like_number(arg):
        return {"name_variants": [], "phone_number": arg}
    seen: set[str] = set()
    variants: list[str] = []
    for part in _VARIANT_SPLIT.split(arg):
        v = part.strip()
        if v and v.lower() not in seen:
            seen.add(v.lower())
            variants.append(v)
    return {"name_variants": variants[:MAX_VARIANTS], "phone_number": None}


def to_tag_argument(name_variants: list[str] | None, phone_number: str | None) -> str:
    """The reverse: function arguments -> the text after 'call_contact|' in the tag."""
    if phone_number and phone_number.strip():
        return phone_number.strip()
    return parse_and_join(name_variants or [])


def parse_and_join(variants: list[str]) -> str:
    parsed = parse_tag_argument(" / ".join(v for v in variants if isinstance(v, str)))
    return " / ".join(parsed["name_variants"])


# ------------------------------------------------------------ structured response
def _clean_names(names: list[str] | None) -> list[str]:
    seen: set[str] = set()
    out: list[str] = []
    for n in names or []:
        n = str(n).strip()[:100]
        if n and n.lower() not in seen:
            seen.add(n.lower())
            out.append(n)
    return out[:MAX_NAMES]


def build_tool_response(
    query: str,
    names: list[str] | None,
    status: str = "not_found",
    by_number: bool = False,
) -> dict[str, Any]:
    """The structured answer for the AI (and the chat history).

    The phone's report is not trusted blindly: ``found_*`` without any name becomes
    ``not_found``, and names present always mean ``found_*``.
    ``call_started`` is always False, because only the user's tap on the phone starts a call.
    """
    q = (query or "").strip()[:80]
    clean = _clean_names(names)

    if status == "permission_denied":
        return {
            "status": "permission_denied",
            "call_started": False,
            "searched": q,
            "user_message_bn": (
                "কন্টাক্ট দেখার অনুমতি নেই। ফোনের Settings → Apps → EVOX AI → Permissions → "
                "Contacts চালু করুন। কোনো কল শুরু করা হয়নি।"
            ),
            "instruction_to_assistant": "অনুমতি নেই, এটুকুই বলো। কল নিয়ে আর কিছু বলবে না।",
        }
    if status == "error":
        return {
            "status": "error",
            "call_started": False,
            "searched": q,
            "user_message_bn": "কন্টাক্ট খুঁজতে সমস্যা হয়েছে। কোনো কল শুরু করা হয়নি। আবার চেষ্টা করুন।",
            "instruction_to_assistant": "সমস্যা হয়েছে, এটুকুই বলো। কল নিয়ে আর কিছু বলবে না।",
        }

    if not clean:
        what = "নম্বরে" if by_number else "নামে"
        shown = q or "এই"
        return {
            "status": "not_found",
            "call_started": False,
            "searched": q,
            "user_message_bn": (
                f"\"{shown}\" {what} কন্টাক্ট লিস্টে কাউকে পাওয়া যায়নি। কোনো কল শুরু করা হয়নি।"
            ),
            "instruction_to_assistant": (
                "কাউকে পাওয়া যায়নি, কল শুরু হয়নি। 'প্রস্তুতি নিচ্ছি', 'কল করছি', 'যোগাযোগ করছি' "
                "জাতীয় কিছু বলবে না। user_message_bn বাংলায় জানাও। চাইলে অন্য বানানে বা পুরো নামে "
                "চেষ্টা করতে বলতে পারো।"
            ),
        }

    one = len(clean) == 1
    return {
        "status": "found_one" if one else "found_multiple",
        "call_started": False,
        "searched": q,
        "match_count": len(clean),
        "matched_names": clean,
        "user_message_bn": (
            f"{clean[0]}-কে পেয়েছি। নিচে নিশ্চিত করলে কল হবে।"
            if one
            else f"{len(clean)}জনকে পেয়েছি। নিচ থেকে একজনকে বেছে নিশ্চিত করুন।"
        ),
        "instruction_to_assistant": (
            "শুধু বলো কতজন পাওয়া গেছে এবং ব্যবহারকারী স্ক্রিনে নিশ্চিত করবে। কল হয়ে গেছে বা "
            "হচ্ছে এমন কিছু বলবে না। কোনো নম্বর বানাবে না।"
        ),
    }


# ----------------------------------------------------------------- reply guards
_TAG = re.compile(r"\[\[action:([a-z_]+)\|([^\]]*)\]\]")

# Claims like "কল করছি" / "প্রস্তুতি নিচ্ছি" / "calling": the AI cannot make calls itself.
FAKE_ACTION = re.compile(
    r"(প্রস্তুতি\s*নিচ্ছি"
    r"|কল\s*(করছি|করে\s*দিচ্ছি|দিচ্ছি|লাগাচ্ছি|করা\s*হচ্ছে|করেছি|করে\s*দিয়েছি|হচ্ছে)"
    r"|ডায়াল\s*(করছি|করা\s*হচ্ছে)"
    r"|যোগাযোগ\s*(করছি|করার\s*চেষ্টা)"
    r"|\b(calling|dialing)\b"
    r"|preparing (the )?call)",
    re.IGNORECASE,
)

NO_FAKE_CALL_BN = (
    "আমি নিজে কল শুরু করতে পারি না। কাকে কল করতে চান, নামটা বলুন। আমি কন্টাক্টে খুঁজব, "
    "আপনি স্ক্রিনে নিশ্চিত করলে কল হবে।"
)


def sanitize_reply(text: str) -> str:
    """Last line of defence on every chat reply.

    - A reply that asks for a call/contact action keeps ONLY its tags. The phone writes the
      message itself after it has really searched, so the AI cannot claim "calling Rabin"
      for a person who does not exist.
    - A reply that claims a call without any tag is replaced with an honest sentence.
    """
    text = (text or "").strip()
    tags = list(_TAG.finditer(text))
    if any(m.group(1) in CALL_TOOLS for m in tags):
        return "".join(m.group(0) for m in tags)
    if FAKE_ACTION.search(text):
        return NO_FAKE_CALL_BN
    return text


def guard_final_reply(llm_text: str, response: dict[str, Any]) -> str:
    """For the function-calling path: the AI wrote a final answer after the tool result.

    If it is empty or pretends a call is happening, use the tool's own Bangla message.
    """
    text = (llm_text or "").strip()
    if not text or FAKE_ACTION.search(text):
        return str(response["user_message_bn"])
    return text
