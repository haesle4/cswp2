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


class KnownWords(list):
    """The words a learner knows, in study order (so it works anywhere a word list does), plus how they
    know them, so a prompt can describe the vocabulary instead of listing it:
    every word of HSK 1..`assumed_level` (levels before the one they practise, taken as known)
    and `practising`, the words they have started since."""

    def __init__(self, assumed_level: int, assumed: Iterable[str], practising: Iterable[str]):
        assumed = list(dict.fromkeys(assumed))
        seen = set(assumed)
        self.assumed_level = assumed_level
        self.practising = [w for w in dict.fromkeys(practising) if w not in seen]
        super().__init__(assumed + self.practising)
