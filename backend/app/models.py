"""API contract. These pydantic models define the JSON the iOS app sends and receives.

If you change a model here, update its mirror in ios/HanziPractice/Models/.
New, experimental data goes in `meta` first, so old app builds keep decoding.
"""
from typing import Any

from pydantic import BaseModel, Field, field_validator

from .words import normalize_words


class WordList(BaseModel):
    words: list[str] = Field(default_factory=list, description="Chinese words/characters being studied")

    @field_validator("words")
    @classmethod
    def _normalize(cls, v: list[str]) -> list[str]:
        return normalize_words(v)


class PracticeItem(BaseModel):
    id: str
    english: str = Field(description="Prompt shown to the user")
    chinese: str = Field(description="Target answer, revealed on submit")
    target_words: list[str] = Field(description="Words from the study list this sentence practices")
    meta: dict[str, Any] = Field(default_factory=dict, description="Free-form extras (generator, model, ...)")
