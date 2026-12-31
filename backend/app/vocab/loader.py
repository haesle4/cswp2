"""The static study vocabulary (HSK 3.0 levels 1-4), loaded from hsk30_1-4.json.

Swap point: another word list (HSK 2.0, a textbook's lists) is just another JSON file in the
same format, selected in config.json ("vocab_file").
"""
import json
from pathlib import Path

from ..srs.models import VocabWord

VOCAB_DIR = Path(__file__).parent


class Vocabulary:
    def __init__(self, words: list[VocabWord]):
        # Study order: level, then frequency (most common first).
        self.words = sorted(words, key=lambda w: (w.level, w.freq))
        self.by_word = {w.word: w for w in self.words}

    @classmethod
    def load(cls, filename: str = "hsk30_1-4.json") -> "Vocabulary":
        data = json.loads((VOCAB_DIR / filename).read_text(encoding="utf-8"))
        return cls([VocabWord(**d) for d in data])

    def __len__(self) -> int:
        return len(self.words)

    def get(self, word: str) -> VocabWord | None:
        return self.by_word.get(word)

    def next_new(self, started: set[str], start_level: int) -> VocabWord | None:
        """First word in study order, at or above start_level, not yet started."""
        for w in self.words:
            if w.level >= start_level and w.word not in started:
                return w
        return None

    def words_below(self, level: int) -> list[VocabWord]:
        """Every word from the levels below `level`, in study order (the levels a learner skipped as known)."""
        return [w for w in self.words if w.level < level]

    def count_new(self, started: set[str], start_level: int) -> int:
        return sum(1 for w in self.words if w.level >= start_level and w.word not in started)
