"""SRS data types (plain dataclasses; stores persist them)."""
from dataclasses import dataclass, field, replace
from datetime import datetime
from typing import Optional


@dataclass(frozen=True)
class VocabWord:
    word: str
    level: int
    freq: int
    pinyin: str = ""
    meaning: str = ""


@dataclass(frozen=True)
class Card:
    word: str
    level: int
    stability: Optional[float] = None     # None = never reviewed
    difficulty: Optional[float] = None
    due: Optional[datetime] = None
    last_review: Optional[datetime] = None
    reps: int = 0
    lapses: int = 0
    introduced_at: Optional[datetime] = None

    @property
    def is_new(self) -> bool:
        return self.stability is None

    def with_(self, **kw) -> "Card":
        return replace(self, **kw)


@dataclass(frozen=True)
class ReviewLog:
    word: str
    item_id: str
    grade: int
    reviewed_at: datetime
    elapsed_days: Optional[float]
    retrievability: Optional[float]
    s_before: Optional[float]
    d_before: Optional[float]
    s_after: float
    d_after: float
