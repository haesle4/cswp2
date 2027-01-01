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
from .naturalness import NaturalnessStep
from .srs.known import HAN, KnownWords, unknown_chars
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


def known_block(words: list[str], allowed: set[str], max_listed: int) -> tuple[str, str]:
    """The learner's vocabulary for a prompt: the word list, or the characters when the list is too long."""
    words = list(dict.fromkeys(words))
    if len(words) <= max_listed:
        return "KNOWN WORDS (use nothing else)", "、".join(words)
    return "KNOWN CHARACTERS (use nothing else)", "".join(sorted(allowed))


def levels(n: int) -> str:
    return "HSK 1" if n == 1 else f"HSK 1-{n}"


def guideline_block(known: KnownWords, max_listed: int) -> tuple[str, str]:
    """The learner's vocabulary described as a guideline: the levels taken as known, then the words
    they have started since (the most recent ones if the list is long)."""
    started = known.practising[-max_listed:]
    parts = []
    if known.assumed_level >= 1:
        parts.append(f"every {levels(known.assumed_level)} word")
    if started:
        parts.append(("plus these words they have started: " if parts else "these words they have started: ")
                     + "、".join(started))
    return "WORDS THE LEARNER KNOWS (a guideline: use mostly these)", (", ".join(parts) or "none yet") + "."


STRICT_RULE = ("Build the sentence ONLY from the KNOWN WORDS in the request (you may reuse their individual characters), "
               "plus Chinese punctuation (，。？！). Any other character makes the sentence unusable. "
               "This rule matters more than every other instruction.$unseen_exception")
GUIDELINE_RULE = ("Build the sentence from the WORDS THE LEARNER KNOWS in the request and the target word, plus Chinese "
                  "punctuation (，。？！). This is a strong guideline, not an absolute rule: if a natural sentence really "
                  "needs another very common word, you may use it, but never advanced or rare words.")


def variety_block(spec: VariationSpec, use_pattern: bool = True) -> str:
    """The REQUESTED VARIETY lines, leaving out dimensions switched off in `spec.disabled`; empty when all are off."""
    off = spec.disabled
    p = spec.pattern if use_pattern else None
    pattern = (f"{p.pattern} ({p.hint}). Structure example, do not copy its words: {p.example}"
               if p else "none; any simple structure")
    lines = [
        None if "pattern" in off else f"- Grammar pattern: {pattern}",
        None if "topic" in off else f"- Topic (if possible): {spec.topic}",
        None if "sentence_type" in off else f"- Sentence type: {spec.sentence_type}",
        None if "time_frame" in off else f"- Time frame: {spec.time_frame}",
        None if "subject" in off else f"- Subject: {spec.subject or 'any'}",
    ]
    lines = [l for l in lines if l]
    return "\nREQUESTED VARIETY:\n" + "\n".join(lines) + "\n" if lines else ""


class LLMSentenceGenerator:
    def __init__(self, llm: LLMClient, script: str = "Simplified", max_retries: int = 3,
                 max_unseen_chars: int = 0, naturalness: NaturalnessStep | None = None):
        self.llm = llm
        self.script = script
        self.max_retries = max(0, max_retries)   # retries after the first attempt
        self.max_unseen_chars = max(0, max_unseen_chars)   # Han characters allowed outside the known set
        self.naturalness = naturalness                     # optional check after the rules (rate or rewrite)
        self.system_t = _load_prompt("system.md")
        self.user_t = _load_prompt("generate.md")

    # Above this many known words, list characters instead (the word list would not fit the context).
    MAX_LISTED_WORDS = 800

    def render(self, target: VocabWord, spec: VariationSpec, allowed: set[str], known_words: list[str],
               use_pattern: bool = True, feedback: str = "") -> tuple[str, str]:
        n = self.max_unseen_chars
        values = {
            "script": self.script, "word": target.word, "pinyin": target.pinyin,
            "meaning": short_meaning(target.meaning, 3), "level": spec.level,
            "variety": variety_block(spec, use_pattern),
            "recent": "\n".join(f"- {s}" for s in spec.recent) or "(none yet)",
            "feedback": f"\nIMPORTANT: {feedback}\n" if feedback else "",
            "unseen_exception": (f" Exception: you may use at most {n} other character{'s' if n > 1 else ''}, "
                                 "only if the sentence would otherwise sound unnatural." if n else ""),
            "unseen_rule": (f"(You may use at most {n} character{'s' if n > 1 else ''} not listed above, "
                            "only if it makes the sentence much more natural.)\n" if n else ""),
        }
        values["known_label"], values["known"] = self.vocabulary(target, allowed, known_words)
        values["vocab_rule"] = Template(GUIDELINE_RULE if isinstance(known_words, KnownWords)
                                        else STRICT_RULE).safe_substitute(values)
        return self.system_t.safe_substitute(values), self.user_t.safe_substitute(values)

    def vocabulary(self, target: VocabWord, allowed: set[str], known_words: list[str]) -> tuple[str, str]:
        """A KnownWords is described as a guideline; a plain word list is a strict limit."""
        if isinstance(known_words, KnownWords):
            return guideline_block(known_words, self.MAX_LISTED_WORDS)
        return known_block([*known_words, target.word], allowed, self.MAX_LISTED_WORDS)

    def generate(self, target: VocabWord, spec: VariationSpec, allowed: set[str],
                 known_words: list[str]) -> PracticeItem:
        feedback, last_problem = "", "no attempts made"
        attempts = self.max_retries + 1
        for attempt in range(1, attempts + 1):
            use_pattern = attempt < attempts or attempts == 1   # last try drops the pattern constraint
            system, user = self.render(target, spec, allowed, known_words, use_pattern, feedback)
            try:
                out = self.llm.complete_json(system, user, LLM_OUTPUT_SCHEMA)
            except LLMError as e:
                raise GenerationError(str(e)) from e   # connection problems won't fix themselves

            problem = self.validate(out, target.word, allowed, self.max_unseen_chars)
            extra: dict = {}
            if problem is None and self.naturalness is not None:
                out, problem, extra = self._naturalness(out, target, allowed, known_words)
            if problem is None:
                chinese = out["chinese"].strip()
                return PracticeItem(
                    id=str(uuid.uuid4()),
                    english=out["english"].strip(),
                    chinese=chinese,
                    target_words=[target.word],
                    meta={"generator": "llm", "model": self.llm.name, "attempts": attempt,
                          "pattern_used": bool(out.get("pattern_used")) and use_pattern,
                          "unseen_chars": unknown_chars(chinese, allowed), **extra, **spec.as_meta()},
                )
            last_problem = problem
            feedback = (f"Your previous answer was rejected because {problem}. Write a new sentence that fixes this. "
                        "A short, simple sentence of 3 to 6 characters is fine.")
            log.info("Rejected LLM output (attempt %d/%d): %s | %r", attempt, attempts, problem, out)

        return word_only_item(target, last_problem)

    def _naturalness(self, out: dict, target: VocabWord, allowed: set[str],
                     known_words: list[str]) -> tuple[dict, str | None, dict]:
        """Runs the naturalness step on a rule-valid sentence. Returns (output, problem, meta)."""
        known_label, known = self.vocabulary(target, allowed, known_words)
        verdict = self.naturalness.check(out["chinese"].strip(), out["english"].strip(), target.word,
                                         known_label, known)
        meta = {"naturalness_step": self.naturalness.name, "naturalness_score": verdict.score}
        if verdict.replacement is not None:
            rewritten = {**out, **verdict.replacement}
            bad = self.validate(rewritten, target.word, allowed, self.max_unseen_chars)
            if bad is None:
                meta["rewritten_from"] = out["chinese"].strip()
                return rewritten, None, meta
            meta["rewrite_rejected"] = bad   # the rewrite broke a rule: keep the original
            return out, None, meta
        if not verdict.ok:
            return out, f"the sentence {out['chinese'].strip()!r} does not sound natural: {verdict.problem}", meta
        return out, None, meta

    @staticmethod
    def validate(out: dict, word: str, allowed: set[str], max_unseen: int = 0) -> str | None:
        """Return why the output is unusable, or None if it's fine."""
        chinese, english = out.get("chinese"), out.get("english")
        if not isinstance(chinese, str) or not chinese.strip():
            return "you returned no sentence"
        if not isinstance(english, str) or not english.strip():
            return "the English translation was missing"
        if _LATIN_OR_DIGIT.search(chinese):
            return f"the Chinese sentence {chinese!r} contains Latin letters or digits"
        if word not in chinese:
            return f"the Chinese sentence {chinese!r} does not contain the target word {word}"
        bad = unknown_chars(chinese, allowed)
        if len(bad) > max_unseen:
            limit = f" (at most {max_unseen} is allowed)" if max_unseen else ""
            return f"it used {'、'.join(bad)}, which are not in the allowed characters{limit}"
        if HAN.search(english):
            return f"the English translation {english!r} contains Chinese characters"
        if not _LATIN.search(english):
            return f"the English translation {english!r} has no English words"
        return None
