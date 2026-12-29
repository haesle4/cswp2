"""Turns target words into a PracticeItem.

Swap points:
- Prompt wording: prompts/system.md, prompts/generate.md ($placeholders).
- Model: implement llm.base.LLMClient and wire it in container.py.
- A totally different source (sentence bank, multi-sentence, cloze...): implement
  `SentenceGenerator` and wire it in container.py.
"""
import logging
import re
import uuid
from pathlib import Path
from string import Template
from typing import Protocol

from .errors import GenerationError
from .llm.base import LLMClient, LLMError
from .models import PracticeItem

log = logging.getLogger(__name__)

PROMPTS_DIR = Path(__file__).parent / "prompts"

# What the LLM must return. The server adds id / target_words / meta itself.
LLM_OUTPUT_SCHEMA = {
    "type": "object",
    "properties": {
        "chinese": {"type": "string", "description": "Mandarin sentence, Chinese characters only"},
        "english": {"type": "string", "description": "English translation, no Chinese characters"},
    },
    "required": ["chinese", "english"],
}

_HAN = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")
_LATIN = re.compile(r"[A-Za-z]")
MIN_HAN_CHARS = 4


class SentenceGenerator(Protocol):
    def generate(self, target_words: list[str]) -> PracticeItem: ...


def _load_prompt(name: str) -> Template:
    return Template((PROMPTS_DIR / name).read_text(encoding="utf-8"))


class LLMSentenceGenerator:
    def __init__(self, llm: LLMClient, script: str = "Simplified", max_retries: int = 3):
        self.llm = llm
        self.script = script
        self.max_retries = max(1, max_retries)
        self.system_t = _load_prompt("system.md")
        self.user_t = _load_prompt("generate.md")

    def generate(self, target_words: list[str]) -> PracticeItem:
        values = {"words": "、".join(target_words), "script": self.script}
        system = self.system_t.safe_substitute(values)
        user = self.user_t.safe_substitute(values)

        last_problem = "no attempts made"
        for attempt in range(1, self.max_retries + 1):
            try:
                out = self.llm.complete_json(system, user, LLM_OUTPUT_SCHEMA)
            except LLMError as e:
                # Connection problems won't fix themselves on retry.
                raise GenerationError(str(e)) from e

            problem = self._validate(out, target_words)
            if problem is None:
                return PracticeItem(
                    id=str(uuid.uuid4()),
                    english=out["english"].strip(),
                    chinese=out["chinese"].strip(),
                    target_words=target_words,
                    meta={"generator": "llm", "model": self.llm.name, "attempts": attempt},
                )
            last_problem = problem
            log.info("Rejected LLM output (attempt %d/%d): %s | %r",
                     attempt, self.max_retries, problem, out)

        raise GenerationError(
            f"Could not generate a valid sentence after {self.max_retries} attempts: {last_problem}")

    @staticmethod
    def _validate(out: dict, target_words: list[str]) -> str | None:
        """Return a description of what's wrong, or None if the output is usable."""
        chinese, english = out.get("chinese"), out.get("english")
        if not isinstance(chinese, str) or not chinese.strip():
            return "missing 'chinese'"
        if not isinstance(english, str) or not english.strip():
            return "missing 'english'"
        if _LATIN.search(chinese):
            return f"'chinese' contains Latin letters: {chinese!r}"
        if len(_HAN.findall(chinese)) < MIN_HAN_CHARS:
            return f"'chinese' is too short: {chinese!r}"
        if _HAN.search(english):
            return f"'english' contains Chinese characters: {english!r}"
        if not _LATIN.search(english):
            return f"'english' has no English words: {english!r}"
        missing = [w for w in target_words if w not in chinese]
        if missing:
            return f"sentence {chinese!r} does not contain {missing}"
        return None
