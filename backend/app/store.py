"""Persistence for the study word list.

Swap point: implement `WordStore` (e.g. SQLite, per-user accounts) and wire it in container.py.
"""
import json
import os
import tempfile
from pathlib import Path
from typing import Protocol

from .words import normalize_words


class WordStore(Protocol):
    def get_words(self) -> list[str]: ...
    def set_words(self, words: list[str]) -> list[str]: ...


class JsonWordStore:
    """Stores {"words": [...]} in a JSON file. Writes are atomic."""

    def __init__(self, path: Path):
        self.path = Path(path)

    def get_words(self) -> list[str]:
        if not self.path.exists():
            return []
        data = json.loads(self.path.read_text(encoding="utf-8"))
        return normalize_words(data.get("words", []))

    def set_words(self, words: list[str]) -> list[str]:
        words = normalize_words(words)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, suffix=".tmp")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"words": words}, f, ensure_ascii=False, indent=2)
        os.replace(tmp, self.path)
        return words


class MemoryWordStore:
    """In-memory store, for tests."""

    def __init__(self, words: list[str] | None = None):
        self._words = normalize_words(words or [])

    def get_words(self) -> list[str]:
        return list(self._words)

    def set_words(self, words: list[str]) -> list[str]:
        self._words = normalize_words(words)
        return list(self._words)
