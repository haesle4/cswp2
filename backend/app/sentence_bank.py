"""Real sentences with human translations (Tatoeba), used before asking the LLM to write one.

`CorpusFirstGenerator` is a `SentenceGenerator`: for a target word it picks a corpus sentence that
- contains the target as whole words (白 alone counts, 白 inside 明白 does not; 有一点儿 may span 有 + 一点儿),
- uses only characters the learner is allowed,
- wasn't shown recently,
preferring sentences whose English mentions the word's meaning and that are 4-16 characters long,
and otherwise hands the request to the fallback generator (the LLM). The corpus file is built by
scripts/build_corpus.py; Tatoeba content is CC BY 2.0 FR (see corpus/LICENSE-tatoeba.txt).
"""
import json
import random
import re
import uuid
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from .generator import SentenceGenerator
from .models import PracticeItem
from .srs.known import HAN, allowed_chars
from .srs.models import VocabWord
from .variation.picker import VariationSpec

CORPUS_FILE = Path(__file__).parent / "corpus" / "tatoeba_cmn_eng.jsonl"


@dataclass(frozen=True)
class Entry:
    id: int
    zh: str
    en: str
    words: tuple[str, ...]


def contains_word(words: tuple[str, ...] | list[str], target: str) -> bool:
    """True if `target` occurs in the sentence starting and ending on word boundaries."""
    text = "".join(words)
    starts, ends, pos = set(), set(), 0
    for w in words:
        starts.add(pos)
        pos += len(w)
        ends.add(pos)
    i = text.find(target)
    while i != -1:
        if i in starts and i + len(target) in ends:
            return True
        i = text.find(target, i + 1)
    return False


_STOP = {"the", "and", "for", "with", "sth", "something", "someone", "measure", "word", "used", "particle",
         "indicating", "etc", "see", "also", "classifier", "one", "get", "make", "have"}


def _stems(text: str) -> set[str]:
    return {w[:5] for w in re.findall(r"[a-z]+", text.lower()) if len(w) > 2 and w not in _STOP}


def meaning_in_translation(meaning: str, english: str) -> bool:
    """Does the English translation mention one of the word's dictionary meanings? (crude stem match)
    Catches most wrong matches (以及 in 以及时 → "get there in time"), but also misses fine ones
    (measure words, loose translations), so it ranks sentences rather than rejecting them."""
    return bool(_stems(meaning) & _stems(english))


class SentenceBank:
    def __init__(self, entries: list[Entry]):
        self.entries = entries
        self.by_char: dict[str, list[int]] = defaultdict(list)   # first-character index for quick lookup
        for i, e in enumerate(entries):
            for c in set(e.zh):
                self.by_char[c].append(i)

    @classmethod
    def load(cls, path: Path = CORPUS_FILE) -> "SentenceBank":
        entries = []
        with path.open(encoding="utf-8") as f:
            for line in f:
                if line.strip():
                    r = json.loads(line)
                    entries.append(Entry(r["id"], r["zh"], r["en"], tuple(r["words"])))
        return cls(entries)

    def find(self, word: str, allowed: set[str]) -> list[Entry]:
        if not word:
            return []
        out = []
        for i in self.by_char.get(word[0], ()):
            e = self.entries[i]
            if word in e.zh and contains_word(e.words, word) and all(c in allowed for c in HAN.findall(e.zh)):
                out.append(e)
        return out


class CorpusFirstGenerator:
    def __init__(self, bank: SentenceBank, fallback: SentenceGenerator, min_len: int = 4, max_len: int = 16,
                 rng: Optional[random.Random] = None, known_words_only: bool = False):
        self.bank = bank
        # True: a sentence may only use characters from the learner's known words (plus the target),
        # even where `allowed` (the LLM's safety net) is wider.
        self.known_words_only = known_words_only
        self.fallback = fallback
        self.min_len, self.max_len = min_len, max_len   # preferred length in characters (shorter/longer only if nothing else)
        self.rng = rng or random.Random()

    def pick(self, target: VocabWord, spec: VariationSpec, allowed: set[str]) -> Optional[Entry]:
        recent = set(spec.recent)
        found = [e for e in self.bank.find(target.word, allowed) if e.zh not in recent]
        if not found:
            return None
        fits = lambda e: self.min_len <= len(HAN.findall(e.zh)) <= self.max_len
        means = lambda e: meaning_in_translation(target.meaning, e.en)
        for tier in ([e for e in found if fits(e) and means(e)], [e for e in found if means(e)],
                     [e for e in found if fits(e)], found):
            if tier:
                return self.rng.choice(tier)
        return None

    def generate(self, target: VocabWord, spec: VariationSpec, allowed: set[str],
                 known_words: list[str]) -> PracticeItem:
        strict = allowed & allowed_chars(known_words, [target.word]) if self.known_words_only else allowed
        e = self.pick(target, spec, strict)
        if e is None:
            item = self.fallback.generate(target, spec, allowed, known_words)
            item.meta["corpus"] = "no matching sentence"
            return item
        return PracticeItem(
            id=str(uuid.uuid4()), english=e.en, chinese=e.zh, target_words=[target.word],
            meta={"generator": "tatoeba", "source": "Tatoeba", "source_id": e.id,
                  "source_url": f"https://tatoeba.org/en/sentences/show/{e.id}", "license": "CC BY 2.0 FR"},
        )
