"""Word-list parsing. Keep in sync with ios/HanziPractice/Models/WordList.swift (WordParser)."""
import re
from typing import Iterable

# ASCII comma, full-width comma, enumeration comma, newline
_SEPARATORS = re.compile(r"[,，、\n\r]+")


def parse_words(text: str) -> list[str]:
    """'学校, 喜欢，朋友' -> ['学校', '喜欢', '朋友']"""
    return normalize_words(_SEPARATORS.split(text))


def normalize_words(words: Iterable[str]) -> list[str]:
    """Split any embedded separators, trim, drop blanks, de-duplicate (order kept)."""
    out: list[str] = []
    seen: set[str] = set()
    for w in words:
        for part in _SEPARATORS.split(w):
            part = part.strip()
            if part and part not in seen:
                seen.add(part)
                out.append(part)
    return out
