"""One-time import of the HSK 3.0 (2021) word lists, levels 1-4.

Source: https://github.com/drkameleon/complete-hsk-vocabulary (MIT; meanings from CC-CEDICT).
Writes app/vocab/hsk30_1-4.json as [{word, level, freq, pinyin, meaning}], sorted by level
then frequency (lower = more common). Re-run only to refresh the data:
    .venv/bin/python scripts/import_hsk.py
"""
import json
import re
import sys
from pathlib import Path

import httpx

BASE = "https://raw.githubusercontent.com/drkameleon/complete-hsk-vocabulary/main"
LEVELS = [1, 2, 3, 4]
EXPECTED = {1: 500, 2: 772, 3: 973, 4: 1000}   # official HSK 3.0 counts, approximate
OUT_DIR = Path(__file__).resolve().parent.parent / "app" / "vocab"

# CC-CEDICT glosses that are useless as a learner prompt.
_JUNK = re.compile(r"^(surname|(old |archaic |erhua )?variant of|abbr\.|see |used in|also written|"
                   r"\(Tw\)|\(old\)|\(archaic\)|\(dialect\)|Japanese|CL:|pr\.|\(Cantonese\))", re.I)


def clean_meanings(meanings: list[str]) -> list[str]:
    return [m.strip() for m in meanings if m.strip() and not _JUNK.match(m.strip())]


def best_form(forms: list[dict]) -> tuple[dict, list[str]]:
    """The form with the most usable meanings (ties: first), and those meanings."""
    scored = [(len(clean_meanings(f.get("meanings") or [])), -i, f) for i, f in enumerate(forms or [{}])]
    _, _, form = max(scored, key=lambda t: (t[0], t[1]))
    return form, clean_meanings(form.get("meanings") or []) or (form.get("meanings") or [])


def main() -> int:
    words, seen = [], set()
    for level in LEVELS:
        r = httpx.get(f"{BASE}/wordlists/exclusive/new/{level}.json", timeout=60, follow_redirects=True)
        r.raise_for_status()
        entries = r.json()
        added = 0
        for e in entries:
            w = e["simplified"].strip()
            if not w or w in seen:
                continue
            form, meanings = best_form(e.get("forms") or [{}])
            words.append({
                "word": w,
                "level": level,
                "freq": e.get("frequency", 10**9),
                "pinyin": form.get("transcriptions", {}).get("pinyin", ""),
                "meaning": "; ".join(meanings[:3]),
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
    lic = httpx.get(f"{BASE}/LICENSE", timeout=60, follow_redirects=True)
    (OUT_DIR / "LICENSE-hsk-vocabulary.txt").write_text(
        "HSK word data from https://github.com/drkameleon/complete-hsk-vocabulary\n"
        "Definitions originate from CC-CEDICT (CC BY-SA 4.0).\n\n" + lic.text, encoding="utf-8")
    print(f"Wrote {len(words)} words to {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
