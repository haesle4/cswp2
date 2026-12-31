"""Pinyin for a revealed answer, written word by word: "Wǒ xǐhuan lǎoshī."

Words are found by backward maximum matching against the HSK vocabulary, so multi-character words
take the dictionary pinyin (with neutral tones: xǐhuan, nǎr). Every other character gets pypinyin's
reading, which uses the sentence for context (e.g. 得 → de after a verb). Swap point: any object with
`romanize(chinese) -> str` can replace this.
"""
import re
from typing import Iterable, Protocol

from pypinyin import Style, pinyin

from .srs.known import HAN

PUNCT = {"。": ".", "，": ",", "、": ",", "？": "?", "！": "!", "：": ":", "；": ";",
         "（": "(", "）": ")", "《": "“", "》": "”", "…": "…", "—": "-"}
SENTENCE_END = set(".?!")
OPENING = {"(", "“", "‘"}   # attach to the following word
# Single characters whose usual reading in learner sentences differs from pypinyin's default.
SINGLE_CHAR = {"得": "de"}   # the complement particle (做得好); 觉得/记得 etc. come from the dictionary


class Romanizer(Protocol):
    def romanize(self, chinese: str) -> str: ...


class PinyinRomanizer:
    def __init__(self, dictionary: Iterable[tuple[str, str]], max_word_len: int = 4):
        # Multi-character words only: single characters read better from pypinyin's context.
        self.words = {w: re.sub(r"[\s\d]", "", p) for w, p in dictionary if len(w) > 1 and p}
        self.max_len = max([max_word_len] + [len(w) for w in self.words]) if self.words else 1

    def segment(self, run: str) -> list[str]:
        """Backward maximum matching over a run of Han characters."""
        out, end = [], len(run)
        while end > 0:
            for size in range(min(self.max_len, end), 0, -1):
                piece = run[end - size:end]
                if size == 1 or piece in self.words:
                    out.append(piece)
                    end -= size
                    break
        return out[::-1]

    def _han_run(self, run: str) -> list[str]:
        readings = [r[0] for r in pinyin(run, style=Style.TONE, heteronym=False)]
        tokens, i = [], 0
        for word in self.segment(run):
            tokens.append(self.words.get(word) or SINGLE_CHAR.get(word) or "".join(readings[i:i + len(word)]))
            i += len(word)
        return tokens

    def romanize(self, chinese: str) -> str:
        tokens: list[str] = []        # words and punctuation, in order
        for run in re.findall(rf"{HAN.pattern}+|\s+|[A-Za-z0-9]+|.", chinese):
            if HAN.match(run):
                tokens += self._han_run(run)
            elif not run.isspace():
                tokens.append(PUNCT.get(run, run))
        text, capitalize, glue = "", True, True
        for t in tokens:
            is_punct = not any(ch.isalpha() for ch in t)
            if is_punct and t not in OPENING:
                text += t
            else:
                if capitalize and t[:1].isalpha():
                    t, capitalize = t[0].upper() + t[1:], False
                text += ("" if glue else " ") + t
            glue = t in OPENING
            if t in SENTENCE_END or t == "“":
                capitalize = True
        return text.strip()
