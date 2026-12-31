"""Generates a sentence for every model x variant x scenario and appends rows to out/runs.jsonl.

    cd backend && .venv/bin/python -m experiments.naturalness.run [--quick] [--models qwen2.5:7b ...]
Resumable: rows already in the output file are skipped. Grouped by model so Ollama loads each once.
"""
import argparse
import json
import time
from pathlib import Path

from app.errors import GenerationError
from app.generator import LLMSentenceGenerator
from app.llm.ollama import OllamaClient
from app.naturalness import build_naturalness
from app.srs.known import allowed_chars, unknown_chars
from app.srs.models import VocabWord
from app.variation.picker import VariationPicker, VariationSpec
from app.vocab.loader import Vocabulary

from .conditions import COMBINED, DEFAULT_MODELS, MODELS, QUICK_SCENARIOS, VARIANTS

HERE = Path(__file__).parent


class CountingLLM:
    """Counts calls and remembers the first prompt, so rows can report them."""

    def __init__(self, inner):
        self.inner, self.name, self.calls, self.first_user = inner, inner.name, 0, None

    def complete_json(self, system, user, schema):
        self.calls += 1
        if self.first_user is None:
            self.first_user = user
        return self.inner.complete_json(system, user, schema)


def known_words(vocab: Vocabulary, scenario: dict, scope: str) -> list[str]:
    words = [w.word for w in vocab.words[:scenario["known_size"]]]
    if scope == "level":   # every word at or below the learner's level, plus what they know
        words += [w.word for w in vocab.words_below(scenario["level"] + 1)]
    return list(dict.fromkeys(words))


def build_spec(scenario: dict, patterns: dict, disabled) -> VariationSpec:
    s = scenario["spec"]
    return VariationSpec(pattern=patterns.get(s["pattern_id"]), topic=s["topic"], sentence_type=s["sentence_type"],
                         time_frame=s["time_frame"], subject=s["subject"], level=scenario["level"],
                         recent=(), disabled=frozenset(disabled))


def run_one(llm_client, vocab, patterns, scenario, variant: dict, keep_prompt: bool) -> dict:
    t = scenario["target"]
    target = VocabWord(t["word"], t["level"], 0, t["pinyin"], t["meaning"])
    known = known_words(vocab, scenario, variant.get("vocab_scope", "started"))
    allowed = allowed_chars(known, [target.word])
    strict_allowed = allowed_chars([w.word for w in vocab.words[:scenario["known_size"]]], [target.word])
    llm = CountingLLM(llm_client)
    gen = LLMSentenceGenerator(llm, max_retries=3, max_unseen_chars=variant.get("max_unseen_chars", 0),
                               naturalness=build_naturalness(variant.get("naturalness", "off"), llm))
    spec = build_spec(scenario, patterns, variant.get("disabled", []))
    started = time.monotonic()
    row = {"error": None}
    try:
        item = gen.generate(target, spec, allowed, known)
        m = item.meta
        row.update(chinese=item.chinese, english=item.english, fell_back=m.get("generator") == "word_only",
                   fallback_reason=m.get("fallback_reason"), attempts=m.get("attempts"),
                   pattern_used=m.get("pattern_used"),
                   unseen_strict=unknown_chars(item.chinese, strict_allowed),
                   naturalness_score=m.get("naturalness_score"), rewritten_from=m.get("rewritten_from"),
                   rewrite_rejected=m.get("rewrite_rejected"))
    except GenerationError as e:
        row["error"] = str(e)
    row.update(seconds=round(time.monotonic() - started, 2), llm_calls=llm.calls)
    if keep_prompt:
        row["first_prompt"] = llm.first_user
    return row


def battery_percent() -> int | None:
    """The Mac's battery level, or None without a battery (macOS `pmset`)."""
    import re
    import subprocess
    try:
        out = subprocess.run(["pmset", "-g", "batt"], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    m = re.search(r"(\d+)%", out)
    return int(m.group(1)) if m else None


def wait_for_battery(low: int = 15, resume: int = 30):
    """macOS throttles the GPU ~10x on a nearly empty battery, which would make timings meaningless.
    Below `low`%, pause until the battery is back to `resume`%."""
    level = battery_percent()
    if level is None or level >= low:
        return
    print(f"battery at {level}%: pausing until {resume}% (the Mac slows down a lot on low battery)", flush=True)
    while (level := battery_percent()) is not None and level < resume:
        time.sleep(120)
    print(f"battery at {level}%: resuming", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", nargs="*", default=DEFAULT_MODELS)
    ap.add_argument("--variants", nargs="*", default=list(VARIANTS))
    ap.add_argument("--quick", action="store_true", help="4 scenarios only, to check everything works")
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    scenarios = json.loads((HERE / "scenarios.json").read_text(encoding="utf-8"))
    if args.quick:
        scenarios = [s for s in scenarios if s["id"] in QUICK_SCENARIOS]
    out = Path(args.out) if args.out else HERE / "out" / ("quick.jsonl" if args.quick else "runs.jsonl")
    out.parent.mkdir(exist_ok=True)
    done = set()
    if out.exists():
        done = {json.loads(l)["key"] for l in out.read_text(encoding="utf-8").splitlines() if l.strip()}

    vocab = Vocabulary.load()
    patterns = {p.id: p for p in VariationPicker().patterns}
    total = len(args.models) * len(args.variants) * len(scenarios)
    n = len(done)
    with out.open("a", encoding="utf-8") as f:
        for label in args.models:
            m = MODELS[label]
            client = OllamaClient(m["model"], temperature=0.8, timeout_s=300, num_ctx=8192, think=m["think"])
            for vname in args.variants:
                for i, sc in enumerate(scenarios):
                    key = f"{label}|{vname}|{sc['id']}"
                    if key in done:
                        continue
                    wait_for_battery()
                    row = {"key": key, "model": label, "variant": vname, "scenario": sc["id"],
                           "known_size": sc["known_size"], "level": sc["level"], "target": sc["target"]["word"],
                           **run_one(client, vocab, patterns, sc, {**VARIANTS, **COMBINED}[vname], keep_prompt=(i == 0))}
                    f.write(json.dumps(row, ensure_ascii=False) + "\n")
                    f.flush()
                    n += 1
                    print(f"[{n}/{total}] {key} {row.get('seconds')}s {row.get('chinese') or row.get('error')}",
                          flush=True)


if __name__ == "__main__":
    main()
