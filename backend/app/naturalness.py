"""An optional check after a sentence passes the hard rules: is it something a native speaker would say?

Two strategies, chosen with `generation.naturalness` in config.json:
- RateAndRetry: the model rates the sentence 1-5; below `min_score` it goes back to the generator with the
  reason, like a rule failure (it counts toward the retries).
- Rewrite: the model rewrites the sentence to sound natural with the same known words; the generator checks
  the rules again and keeps the original if the rewrite breaks one.
Swap point: anything with `name` and `check(...) -> Verdict`.
"""
from dataclasses import dataclass
from pathlib import Path
from string import Template
from typing import Optional, Protocol

from .llm.base import LLMClient, LLMError

PROMPTS_DIR = Path(__file__).parent / "prompts"


@dataclass(frozen=True)
class Verdict:
    ok: bool
    score: Optional[int] = None
    problem: str = ""
    replacement: Optional[dict] = None   # {"chinese": ..., "english": ...} from a rewrite


class NaturalnessStep(Protocol):
    name: str

    def check(self, chinese: str, english: str, word: str, known_label: str, known: str) -> Verdict: ...


def _prompt(name: str) -> Template:
    return Template((PROMPTS_DIR / name).read_text(encoding="utf-8"))


RATE_SCHEMA = {
    "type": "object",
    "properties": {
        "score": {"type": "integer", "minimum": 1, "maximum": 5},
        "problem": {"type": "string", "description": "What sounds unnatural, or empty if nothing"},
    },
    "required": ["score", "problem"],
}

REWRITE_SCHEMA = {
    "type": "object",
    "properties": {
        "chinese": {"type": "string"},
        "english": {"type": "string"},
        "changed": {"type": "boolean"},
    },
    "required": ["chinese", "english", "changed"],
}


class RateAndRetry:
    name = "rate"

    def __init__(self, llm: LLMClient, min_score: int = 4):
        self.llm = llm
        self.min_score = min_score
        self.template = _prompt("rate.md")

    def check(self, chinese, english, word, known_label, known) -> Verdict:
        user = self.template.safe_substitute(chinese=chinese, english=english, word=word)
        try:
            out = self.llm.complete_json("You are a native Mandarin speaker and an exacting Chinese teacher.",
                                         user, RATE_SCHEMA)
            score = int(out.get("score", 0))
        except (LLMError, TypeError, ValueError):
            return Verdict(ok=True)   # the check is advisory: never lose a valid sentence to a failed rating
        problem = str(out.get("problem", "")).strip() or "it sounds stiff"
        return Verdict(ok=score >= self.min_score, score=score, problem=problem)


class Rewrite:
    name = "rewrite"

    def __init__(self, llm: LLMClient):
        self.llm = llm
        self.template = _prompt("rewrite.md")

    def check(self, chinese, english, word, known_label, known) -> Verdict:
        user = self.template.safe_substitute(chinese=chinese, english=english, word=word,
                                             known_label=known_label, known=known)
        try:
            out = self.llm.complete_json("You are a native Mandarin speaker and a careful Chinese teacher.",
                                         user, REWRITE_SCHEMA)
        except LLMError:
            return Verdict(ok=True)
        new_chinese = str(out.get("chinese", "")).strip()
        if not out.get("changed") or not new_chinese or new_chinese == chinese:
            return Verdict(ok=True)
        return Verdict(ok=True, replacement={"chinese": new_chinese, "english": str(out.get("english", "")).strip()})


def build_naturalness(kind: str, llm: LLMClient, min_score: int = 4) -> Optional[NaturalnessStep]:
    if kind in (None, "", "off"):
        return None
    if kind == "rate":
        return RateAndRetry(llm, min_score)
    if kind == "rewrite":
        return Rewrite(llm)
    raise ValueError(f"Unknown generation.naturalness {kind!r}; use off, rate or rewrite")
