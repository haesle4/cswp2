"""Build app/corpus/tatoeba_cmn_eng.jsonl: real Chinese sentences with human English translations, from Tatoeba.

Run once (or to refresh), from backend/:
    .venv/bin/pip install -r scripts/requirements-build.txt
    .venv/bin/python scripts/build_corpus.py <dir with the three Tatoeba exports>

Downloads (https://downloads.tatoeba.org/exports/per_language/):
    cmn/cmn_sentences.tsv.bz2, cmn/cmn-eng_links.tsv.bz2, eng/eng_sentences.tsv.bz2

Keeps sentences whose characters are all in HSK 1-4 (the only characters the app can ever allow), 3-25 characters
long, without Latin letters, digits or quotes. Each sentence is split into words once here (jieba), so the app can tell 白 the word from 白 inside 明白 without needing jieba itself.
Tatoeba content is CC BY 2.0 FR: keep app/corpus/LICENSE-tatoeba.txt and the sentence ids.
"""
import bz2
import csv
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

import jieba

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app.srs.known import HAN  # noqa: E402
from app.vocab.loader import Vocabulary  # noqa: E402

OUT = Path(__file__).resolve().parents[1] / "app" / "corpus" / "tatoeba_cmn_eng.jsonl"
HALF_TO_FULL = str.maketrans({",": "，", "?": "？", "!": "！", ":": "：", ";": "；", ".": "。"})
SKIP = re.compile(r"[A-Za-z0-9\"“”‘’'「」『』《》（）()\[\]【】/\\…—\-~·]")


def rows(path: Path):
    with bz2.open(path, "rt", encoding="utf-8") as f:
        yield from csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE)


def main(src: Path):
    csv.field_size_limit(10 ** 7)
    vocab = Vocabulary.load()
    hsk_chars = {c for w in vocab.words for c in HAN.findall(w.word)}
    # jieba's own dictionary, deliberately without the HSK words added: forcing 以及 in would split 以及时 as
    # 以及 + 时 instead of 以 + 及时. A target may span several words (有 + 一点儿), so HSK words still match.
    jieba.setLogLevel(60)

    cmn = {}
    for sid, _, text in rows(src / "cmn_sentences.tsv.bz2"):
        zh = text.strip().translate(HALF_TO_FULL)
        han = HAN.findall(zh)
        if 3 <= len(han) <= 25 and not SKIP.search(zh) and set(han) <= hsk_chars:
            cmn[sid] = zh
    links = defaultdict(list)
    for a, b in rows(src / "cmn-eng_links.tsv.bz2"):
        if a in cmn:
            links[a].append(b)
    wanted = {b for v in links.values() for b in v}
    eng = {sid: text.strip() for sid, _, text in rows(src / "eng_sentences.tsv.bz2") if sid in wanted}

    seen, out = set(), []
    for sid, zh in cmn.items():
        translations = [eng[e] for e in links.get(sid, []) if e in eng and len(eng[e]) <= 120]
        if not translations or zh in seen:
            continue
        seen.add(zh)
        out.append({"id": int(sid), "zh": zh, "en": translations[0], "words": jieba.lcut(zh, HMM=False)})
    out.sort(key=lambda r: r["id"])
    OUT.parent.mkdir(exist_ok=True)
    with OUT.open("w", encoding="utf-8") as f:
        for r in out:
            f.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"{len(cmn)} Chinese sentences in HSK 1-4 characters; {len(out)} with an English translation -> {OUT}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
