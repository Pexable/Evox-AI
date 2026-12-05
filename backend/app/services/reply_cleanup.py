"""Small clean-ups for AI text before it is saved or shown."""
import re

# Some models write the word "thought" on its own first line (a leaked reasoning label).
_LEADING_LABEL = re.compile(r"\A(?:[ \t]*thought[ \t]*:?[ \t]*\r?\n+)+", re.IGNORECASE)


def strip_leaked_labels(text: str) -> str:
    """Removes leading lines that are only the word 'thought'. Never returns an empty string
    for a non-empty input: if nothing else is left, the original text is kept."""
    original = text or ""
    cleaned = _LEADING_LABEL.sub("", original.lstrip()).strip()
    return cleaned or original.strip()
