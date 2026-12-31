"""Which characters a sentence may use: those in words already started + the target word's."""
import re
from typing import Iterable

HAN = re.compile(r"[㐀-䶿一-鿿豈-﫿]")


def han_chars(text: str) -> set[str]:
    return set(HAN.findall(text))


def allowed_chars(started_words: Iterable[str], target_words: Iterable[str]) -> set[str]:
    allowed: set[str] = set()
    for w in started_words:
        allowed |= han_chars(w)
    for w in target_words:
        allowed |= han_chars(w)
    return allowed


def unknown_chars(sentence: str, allowed: set[str]) -> list[str]:
    """Han characters in `sentence` that aren't allowed, in order of first appearance."""
    out: list[str] = []
    for c in HAN.findall(sentence):
        if c not in allowed and c not in out:
            out.append(c)
    return out
