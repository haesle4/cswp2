"""One-time import of the HSK 3.0 (2021) word lists, levels 1-4.

Source: https://github.com/drkameleon/complete-hsk-vocabulary (MIT; meanings from CC-CEDICT).
Writes app/vocab/hsk30_1-4.json as [{word, level, freq, pinyin, meaning}], sorted by level
then frequency (lower = more common). Re-run only to refresh the data:
    .venv/bin/python scripts/import_hsk.py            # downloads the lists
    .venv/bin/python scripts/import_hsk.py DIR        # or reads 1.json..4.json already downloaded to DIR

A character with several readings has one CC-CEDICT entry per reading (中: zhōng "middle",
zhòng "to hit"). We keep the reading a learner meets at this level: READING below if listed,
otherwise the word's usual pronunciation (pypinyin's default).
"""
import json
import re
import sys
import unicodedata
from pathlib import Path

import httpx
from pypinyin import Style, pinyin

BASE = "https://raw.githubusercontent.com/drkameleon/complete-hsk-vocabulary/main"
LEVELS = [1, 2, 3, 4]
EXPECTED = {1: 500, 2: 772, 3: 973, 4: 1000}   # official HSK 3.0 counts, approximate
OUT_DIR = Path(__file__).resolve().parent.parent / "app" / "vocab"

# CC-CEDICT glosses that are useless as a learner prompt.
_JUNK = re.compile(r"^(surname|(old |archaic |erhua )?variant of|abbr\.|see |used in|also written|"
                   r"\(Tw\)|\(old\)|\(archaic\)|\(dialect\)|Japanese|CL:|pr\.|\(Cantonese\))", re.I)


def clean_meanings(meanings: list[str]) -> list[str]:
    return [m.strip() for m in meanings if m.strip() and not _JUNK.match(m.strip())]


# Words whose HSK sense is not their usual pypinyin reading, checked by hand.
READING = {
    "长": "cháng",    # HSK 2 长 "long" (zhǎng "to grow; chief" is a separate sense)
    "脏": "zāng",     # "dirty", not zàng "organ"
    "为": "wèi",      # "for" (为了, 因为 are their own words)
    "得": "de",       # HSK 2 得: the complement particle (跑得快)
    "转": "zhuǎn",    # "to turn; to change"
    "转动": "zhuàn dòng",  # "to rotate" (zhuǎn dòng is "to swivel sth")
    "子": "zǐ",          # "son; child" (zi, the noun suffix, is no use as a prompt)
    "所长": "suǒ zhǎng",   # "head of an institute" (HSK 3)
    "大夫": "dài fu",      # "doctor" (dà fū is "senior official")
}

# Meanings to use instead of the dictionary's first three, where those miss the learner's sense.
MEANING = {
    "卡": "card; truck; to block",   # CC-CEDICT lists "card" fourth
}

_TONE_MARKS = {"\u0300", "\u0301", "\u0304", "\u030c"}   # keep ü's diaeresis


def toneless(syllable: str) -> str:
    return unicodedata.normalize("NFC", "".join(
        c for c in unicodedata.normalize("NFD", syllable) if c not in _TONE_MARKS))


def syllables(p: str) -> list[str]:
    return p.lower().replace("·", " ").split()


def usual_reading(word: str) -> list[str]:
    return READING[word].split() if word in READING else [r[0] for r in pinyin(word, style=Style.TONE)]


def same_reading(form: list[str], want: list[str]) -> bool:
    """Equal syllables, where a toneless (neutral) syllable in the dictionary also matches a toned one:
    pypinyin often gives full tones in words HSK reads with a neutral tone (东西 dōng xi)."""
    return len(form) == len(want) and all(
        f == w or (f == toneless(f) and f == toneless(w)) for f, w in zip(form, want))


def _pinyin_of(form: dict) -> str:
    return form.get("transcriptions", {}).get("pinyin", "")


def best_form(forms: list[dict], word: str = "") -> tuple[dict, list[str]]:
    """The reading a learner meets (see module docstring) and its usable meanings.

    Among the forms with that reading (a character can have several, one per traditional spelling:
    年 "year" and "harvest"), and when none has it, among all forms: common words before names
    (西 xī before Xī "the West"), then the most usable meanings, then the first."""
    forms = forms or [{}]
    usable = [f for f in forms if clean_meanings(f.get("meanings") or [])] or forms
    if word:
        want = usual_reading(word)
        usable = [f for f in usable if same_reading(syllables(_pinyin_of(f)), want)] or usable
    scored = [(not _pinyin_of(f)[:1].isupper(), len(clean_meanings(f.get("meanings") or [])), -i, f)
              for i, f in enumerate(usable)]
    form = max(scored, key=lambda t: t[:3])[3]
    return form, clean_meanings(form.get("meanings") or []) or (form.get("meanings") or [])


def load_level(level: int, local: Path | None) -> list[dict]:
    if local:
        return json.loads((local / f"{level}.json").read_text(encoding="utf-8"))
    r = httpx.get(f"{BASE}/wordlists/exclusive/new/{level}.json", timeout=60, follow_redirects=True)
    r.raise_for_status()
    return r.json()


def main() -> int:
    local = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    words, seen = [], set()
    for level in LEVELS:
        entries = load_level(level, local)
        added = 0
        for e in entries:
            w = e["simplified"].strip()
            if not w or w in seen:
                continue
            form, meanings = best_form(e.get("forms") or [{}], w)
            words.append({
                "word": w,
                "level": level,
                "freq": e.get("frequency", 10**9),
                "pinyin": form.get("transcriptions", {}).get("pinyin", ""),
                "meaning": MEANING.get(w) or "; ".join(meanings[:3]),
            })
            seen.add(w)
            added += 1
        expected = EXPECTED[level]
        print(f"HSK {level}: {len(entries)} entries, {added} added (official ≈ {expected})")
        if abs(added - expected) > expected * 0.15:
            print(f"ERROR: level {level} count is far from the official number", file=sys.stderr)
            return 1

    words.sort(key=lambda x: (x["level"], x["freq"]))
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = OUT_DIR / "hsk30_1-4.json"
    with out.open("w", encoding="utf-8") as f:
        f.write("[\n" + ",\n".join(json.dumps(w, ensure_ascii=False) for w in words) + "\n]\n")
    if not local:
        lic = httpx.get(f"{BASE}/LICENSE", timeout=60, follow_redirects=True)
        (OUT_DIR / "LICENSE-hsk-vocabulary.txt").write_text(
            "HSK word data from https://github.com/drkameleon/complete-hsk-vocabulary\n"
            "Definitions originate from CC-CEDICT (CC BY-SA 4.0).\n\n" + lic.text, encoding="utf-8")
    print(f"Wrote {len(words)} words to {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
