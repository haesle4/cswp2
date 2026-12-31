"""Chooses a grammar pattern, topic, sentence type, time frame and subject for each prompt,
so consecutive sentences differ. Data lives in grammar_patterns.json / dimensions.json
(edit freely). Only patterns at or below the learner's level, whose marker characters the
learner already knows, are picked.
"""
import json
import random
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from ..models import PracticeItem
from ..srs.known import han_chars

DATA_DIR = Path(__file__).parent
DIMENSIONS = ("pattern", "topic", "sentence_type", "time_frame", "subject")


@dataclass(frozen=True)
class Pattern:
    id: str
    level: int
    pattern: str
    hint: str
    example: str
    chars: str


@dataclass(frozen=True)
class VariationSpec:
    pattern: Optional[Pattern]
    topic: str
    sentence_type: str
    time_frame: str
    subject: Optional[str]
    level: int
    recent: tuple[str, ...] = ()   # recent Chinese sentences, newest first
    disabled: frozenset = frozenset()   # dimensions left out of the prompt entirely (see DIMENSIONS)

    def without(self, *dims: str) -> "VariationSpec":
        """The same spec with these dimensions switched off."""
        from dataclasses import replace
        return replace(self, disabled=self.disabled | frozenset(dims))

    def as_meta(self) -> dict:
        meta = {"pattern_id": self.pattern.id if self.pattern else None, "topic": self.topic,
                "sentence_type": self.sentence_type, "time_frame": self.time_frame,
                "subject": self.subject, "level": self.level}
        for d in self.disabled:   # what the prompt actually asked for
            meta["pattern_id" if d == "pattern" else d] = None
        return meta


class VariationPicker:
    def __init__(self, rng: Optional[random.Random] = None, recent_patterns: int = 10, recent_topics: int = 5,
                 dimensions: Optional[list[str]] = None):
        self.rng = rng or random.Random()
        unknown = set(dimensions or ()) - set(DIMENSIONS)
        if unknown:
            raise ValueError(f"Unknown variation dimensions {sorted(unknown)}; use {list(DIMENSIONS)}")
        self.disabled = frozenset(DIMENSIONS) - frozenset(DIMENSIONS if dimensions is None else dimensions)
        self.patterns = [Pattern(**p) for p in json.loads((DATA_DIR / "grammar_patterns.json").read_text("utf-8"))]
        dims = json.loads((DATA_DIR / "dimensions.json").read_text("utf-8"))
        self.topics: list[str] = dims["topics"]
        self.sentence_types: list[str] = dims["sentence_types"]
        self.time_frames: list[str] = dims["time_frames"]
        self.subjects: list[str] = dims["subjects"]
        self.recent_patterns = recent_patterns
        self.recent_topics = recent_topics

    def usable_patterns(self, level: int, allowed: set[str]) -> list[Pattern]:
        return [p for p in self.patterns if p.level <= level and han_chars(p.chars) <= allowed]

    def _choose_avoiding(self, options: list, avoid: set):
        fresh = [o for o in options if o not in avoid]
        return self.rng.choice(fresh or options) if options else None

    def pick(self, level: int, allowed: set[str], recent: list[PracticeItem]) -> VariationSpec:
        used_patterns = {i.meta.get("pattern_id") for i in recent[: self.recent_patterns]}
        used_topics = {i.meta.get("topic") for i in recent[: self.recent_topics]}
        usable = self.usable_patterns(level, allowed)
        fresh = [p for p in usable if p.id not in used_patterns]
        pattern = self.rng.choice(fresh or usable) if usable else None
        subjects = [s for s in self.subjects if han_chars(s) <= allowed]
        recent_sentences = tuple(i.chinese for i in recent[: self.recent_patterns]
                                 if i.meta.get("generator") != "word_only")
        return VariationSpec(
            pattern=pattern,
            topic=self._choose_avoiding(self.topics, used_topics),
            sentence_type=self.rng.choice(self.sentence_types),
            time_frame=self.rng.choice(self.time_frames),
            subject=self.rng.choice(subjects) if subjects else None,
            level=level,
            recent=recent_sentences,
            disabled=self.disabled,
        )
