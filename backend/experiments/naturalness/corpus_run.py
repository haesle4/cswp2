"""Run the Tatoeba-first generator (qwen3:8b + rate step as fallback) on the 50 scenarios -> out/corpus.jsonl.

    cd backend && .venv/bin/python -m experiments.naturalness.corpus_run
Same row format as run.py, so judge.py and report.py work on it (variant "tatoeba_first").
"""
import json
import random
import time

from app.generator import LLMSentenceGenerator
from app.llm.ollama import OllamaClient
from app.naturalness import build_naturalness
from app.sentence_bank import CorpusFirstGenerator, SentenceBank
from app.srs.known import allowed_chars, unknown_chars
from app.srs.models import VocabWord
from app.variation.picker import DIMENSIONS, VariationPicker
from app.vocab.loader import Vocabulary

from .run import HERE, CountingLLM, build_spec, known_words


def main():
    scenarios = json.loads((HERE / "scenarios.json").read_text(encoding="utf-8"))
    vocab, bank = Vocabulary.load(), SentenceBank.load()
    patterns = {p.id: p for p in VariationPicker().patterns}
    client = OllamaClient("qwen3:8b", temperature=0.8, timeout_s=300, num_ctx=8192, think=False)
    out = (HERE / "out" / "corpus.jsonl").open("w", encoding="utf-8")
    for sc in scenarios:
        t = sc["target"]
        target = VocabWord(t["word"], t["level"], 0, t["pinyin"], t["meaning"])
        known = known_words(vocab, sc, "level")
        allowed = allowed_chars(known, [target.word])
        llm = CountingLLM(client)
        writer = LLMSentenceGenerator(llm, max_retries=3, naturalness=build_naturalness("rate", llm))
        gen = CorpusFirstGenerator(bank, writer, rng=random.Random(sc["id"]))
        started = time.monotonic()
        item = gen.generate(target, build_spec(sc, patterns, list(DIMENSIONS)), allowed, known)
        m = item.meta
        row = {"key": f"qwen3:8b|tatoeba_first|{sc['id']}", "model": "qwen3:8b", "variant": "tatoeba_first",
               "scenario": sc["id"], "known_size": sc["known_size"], "level": sc["level"], "target": target.word,
               "error": None, "chinese": item.chinese, "english": item.english,
               "fell_back": m.get("generator") == "word_only", "fallback_reason": m.get("fallback_reason"),
               "source": m.get("generator"), "source_id": m.get("source_id"), "corpus_candidates": len(bank.find(target.word, allowed)),
               "unseen_strict": unknown_chars(item.chinese, allowed), "seconds": round(time.monotonic() - started, 2),
               "llm_calls": llm.calls}
        out.write(json.dumps(row, ensure_ascii=False) + "\n")
        out.flush()
        print(f"{sc['id']:9} {row['source']:9} {row['corpus_candidates']:4} {item.chinese} | {item.english}", flush=True)


if __name__ == "__main__":
    main()
