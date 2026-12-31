"""Turns a target word + a variation spec into a PracticeItem.

Swap points:
- Prompt wording: prompts/system.md, prompts/generate.md ($placeholders).
- Model: implement llm.base.LLMClient and wire it in container.py.
- A different source (sentence bank, cloze...): implement `SentenceGenerator`.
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
from .srs.known import HAN, unknown_chars
from .srs.models import VocabWord
from .variation.picker import VariationSpec

log = logging.getLogger(__name__)

PROMPTS_DIR = Path(__file__).parent / "prompts"

# What the LLM must return. The server adds id / targets / intervals / meta itself.
LLM_OUTPUT_SCHEMA = {
    "type": "object",
    "properties": {
        "chinese": {"type": "string", "description": "Mandarin sentence using only allowed characters"},
        "english": {"type": "string", "description": "English translation, no Chinese characters"},
        "pattern_used": {"type": "boolean"},
    },
    "required": ["chinese", "english", "pattern_used"],
}

_LATIN_OR_DIGIT = re.compile(r"[A-Za-z0-9]")
_LATIN = re.compile(r"[A-Za-z]")


class SentenceGenerator(Protocol):
    def generate(self, target: VocabWord, spec: VariationSpec, allowed: set[str],
                 known_words: list[str]) -> PracticeItem: ...


def _load_prompt(name: str) -> Template:
    return Template((PROMPTS_DIR / name).read_text(encoding="utf-8"))


def short_meaning(meaning: str, parts: int = 2) -> str:
    return "; ".join(m.strip() for m in meaning.split(";")[:parts] if m.strip())


def word_only_item(target: VocabWord, reason: str) -> PracticeItem:
    """Fallback when no valid sentence can be made: practice the word itself."""
    return PracticeItem(
        id=str(uuid.uuid4()),
        english=short_meaning(target.meaning) or target.word,
        chinese=target.word,
        target_words=[target.word],
        meta={"generator": "word_only", "fallback_reason": reason},
    )


class LLMSentenceGenerator:
    def __init__(self, llm: LLMClient, script: str = "Simplified", max_retries: int = 4):
        self.llm = llm
        self.script = script
        self.max_retries = max(1, max_retries)
        self.system_t = _load_prompt("system.md")
        self.user_t = _load_prompt("generate.md")

    # Above this many known words, list characters instead (the word list would not fit the context).
    MAX_LISTED_WORDS = 800

    def render(self, target: VocabWord, spec: VariationSpec, allowed: set[str], known_words: list[str],
               use_pattern: bool = True, feedback: str = "") -> tuple[str, str]:
        p = spec.pattern
        pattern_line = (f"{p.pattern} ({p.hint}). Structure example, do not copy its words: {p.example}"
                        if p and use_pattern else "none; any simple structure")
        values = {
            "script": self.script, "word": target.word, "pinyin": target.pinyin,
            "meaning": short_meaning(target.meaning, 3), "level": spec.level,
            "pattern_line": pattern_line,
            "topic": spec.topic, "sentence_type": spec.sentence_type, "time_frame": spec.time_frame,
            "subject": spec.subject or "any", "recent": "\n".join(f"- {s}" for s in spec.recent) or "(none yet)",
            "feedback": f"\nIMPORTANT: {feedback}\n" if feedback else "",
        }
        words = list(dict.fromkeys([*known_words, target.word]))
        if len(words) <= self.MAX_LISTED_WORDS:
            values["known_label"], values["known"] = "KNOWN WORDS", "、".join(words)
        else:
            values["known_label"], values["known"] = "KNOWN CHARACTERS", "".join(sorted(allowed))
        return self.system_t.safe_substitute(values), self.user_t.safe_substitute(values)

    def generate(self, target: VocabWord, spec: VariationSpec, allowed: set[str],
                 known_words: list[str]) -> PracticeItem:
        feedback, last_problem = "", "no attempts made"
        for attempt in range(1, self.max_retries + 1):
            use_pattern = attempt < self.max_retries   # last try drops the pattern constraint
            system, user = self.render(target, spec, allowed, known_words, use_pattern, feedback)
            try:
                out = self.llm.complete_json(system, user, LLM_OUTPUT_SCHEMA)
            except LLMError as e:
                raise GenerationError(str(e)) from e   # connection problems won't fix themselves

            if isinstance(out.get("chinese"), str) and not out["chinese"].strip():
                return word_only_item(target, "the model could not write a natural sentence with known words")
            problem = self.validate(out, target.word, allowed)
            if problem is None:
                return PracticeItem(
                    id=str(uuid.uuid4()),
                    english=out["english"].strip(),
                    chinese=out["chinese"].strip(),
                    target_words=[target.word],
                    meta={"generator": "llm", "model": self.llm.name, "attempts": attempt,
                          "pattern_used": bool(out.get("pattern_used")) and use_pattern, **spec.as_meta()},
                )
            last_problem = problem
            feedback = f"Your previous answer was rejected because {problem}. Write a new sentence that fixes this."
            log.info("Rejected LLM output (attempt %d/%d): %s | %r", attempt, self.max_retries, problem, out)

        return word_only_item(target, last_problem)

    @staticmethod
    def validate(out: dict, word: str, allowed: set[str]) -> str | None:
        """Return why the output is unusable, or None if it's fine."""
        chinese, english = out.get("chinese"), out.get("english")
        if not isinstance(chinese, str) or not chinese.strip():
            return "the Chinese sentence was missing"
        if not isinstance(english, str) or not english.strip():
            return "the English translation was missing"
        if _LATIN_OR_DIGIT.search(chinese):
            return f"the Chinese sentence {chinese!r} contains Latin letters or digits"
        if word not in chinese:
            return f"the Chinese sentence {chinese!r} does not contain the target word {word}"
        bad = unknown_chars(chinese, allowed)
        if bad:
            return f"it used {'、'.join(bad)}, which are not in the allowed characters"
        if HAN.search(english):
            return f"the English translation {english!r} contains Chinese characters"
        if not _LATIN.search(english):
            return f"the English translation {english!r} has no English words"
        return None
