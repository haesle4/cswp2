"""Chooses which study words the next sentence should practice.

Swap point: an FSRS/eSR selector that reads review history and returns the most-needed
terms. Implement `TermSelector` and wire it in container.py.
"""
import random
from typing import Protocol


class TermSelector(Protocol):
    def select(self, words: list[str]) -> list[str]:
        """Return the target words for the next sentence (non-empty if `words` is non-empty)."""
        ...


class RandomSelector:
    def __init__(self, count: int = 1, rng: random.Random | None = None):
        self.count = count
        self.rng = rng or random.Random()

    def select(self, words: list[str]) -> list[str]:
        if not words:
            return []
        return self.rng.sample(words, k=min(self.count, len(words)))
