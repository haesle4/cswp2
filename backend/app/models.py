"""API contract. These pydantic models define the JSON the iOS app sends and receives.

If you change a model here, update its mirror in ios/HanziPractice/Models/.
New, experimental data goes in `meta` first, so old app builds keep decoding.
"""
from datetime import datetime
from typing import Any, Literal, Optional

from pydantic import BaseModel, Field


class TargetWord(BaseModel):
    word: str
    pinyin: str = ""
    meaning: str = ""
    level: int
    is_new: bool


class PracticeItem(BaseModel):
    id: str
    english: str = Field(description="Prompt shown to the user")
    chinese: str = Field(description="Target answer, revealed on submit")
    pinyin: str = Field("", description="Pinyin of the answer, word by word, shown under it on reveal")
    target_words: list[str] = Field(description="Study words this sentence practices")
    targets: list[TargetWord] = Field(default_factory=list)
    grade_intervals: dict[str, float] = Field(
        default_factory=dict, description='Days until next review for each grade, {"1": 0.4, ...}')
    meta: dict[str, Any] = Field(default_factory=dict, description="Free-form extras (generator, model, pattern, ...)")


class DailyStats(BaseModel):
    done: int = Field(description="Words finished today")
    total: int = Field(description="done + due_remaining + new_remaining")
    due_remaining: int
    new_remaining: int
    new_per_day: int
    level_reached: int = Field(description="Highest HSK level among started words (or the start level)")
    introduced: int = Field(description="Words started so far")
    vocab_total: int
    finished: bool
    reviews_today: int = Field(0, description="Cards graded today for words seen before")
    new_today: int = Field(0, description="Words tested for the first time today")
    reviews_total: int = Field(0, description="All-time cards graded for words seen before")
    words_seen: int = Field(0, description="All-time words tested at least once")


class LevelProgress(BaseModel):
    level: int
    total: int = Field(description="Words in this HSK level")
    started: int = Field(description="Words introduced so far")
    learned: int = Field(description="Started words whose next review is at least `learned_days` away")
    skipped: bool = Field(description="Below the start level: counted as known, never studied")


class Progress(BaseModel):
    levels: list[LevelProgress]
    learned_days: int = Field(description="Review interval (days) from which a word counts as well learned")


class NextResponse(BaseModel):
    item: Optional[PracticeItem] = Field(None, description="null when today's plan is finished")
    today: DailyStats


class ReviewRequest(BaseModel):
    item_id: str
    grade: int = Field(ge=1, le=4, description="1=Again, 2=Hard, 3=Good, 4=Easy")


class CardState(BaseModel):
    word: str
    due: datetime
    interval_days: float
    stability: float
    difficulty: float


class ReviewResponse(BaseModel):
    cards: list[CardState]
    today: DailyStats


SentenceSource = Literal["tatoeba", "qwen"]   # see container.build_generators


class StudySettings(BaseModel):
    new_per_day: int = Field(10, ge=1, le=50)
    start_level: int = Field(1, ge=1, le=5)   # 5 = "HSK 5+": all of HSK 1-4 known (see Vocabulary.practice_from)
    # Where sentences come from: "tatoeba" = a real Tatoeba sentence (the LLM writes one when none fits),
    # "qwen" = always written by the local LLM.
    sentence_source: SentenceSource = "tatoeba"


class ExportedItem(BaseModel):
    item: PracticeItem
    graded: bool


class ProgressExport(BaseModel):
    """Everything the backend knows about the learner, for backups. Cards and reviews are plain
    dicts (field names as in app/srs/models.py) so new fields flow through without API changes."""
    format: str = "hanzi-practice-progress"
    version: int = 1
    exported_at: datetime
    settings: StudySettings
    today: DailyStats
    cards: list[dict[str, Any]]
    reviews: list[dict[str, Any]]
    items: list[ExportedItem]
