"""Claude rates every generated sentence (blind to model and setting) and appends to out/judgments.jsonl.

    cd backend && .venv/bin/python -m experiments.naturalness.judge --test 5    # 5 direct calls, prints cost
    cd backend && .venv/bin/python -m experiments.naturalness.judge             # everything left, as one batch
Credentials: `ant auth login`, or ANTHROPIC_API_KEY in the environment. Identical sentences are judged once.
Word-only fallbacks and errors aren't judged.
"""
import argparse
import hashlib
import json
import time
from pathlib import Path

import anthropic
from anthropic.types.message_create_params import MessageCreateParamsNonStreaming
from anthropic.types.messages.batch_create_params import Request

HERE = Path(__file__).parent
OUT = HERE / "out"
MODEL = "claude-opus-5-5"
PRICE_IN, PRICE_OUT = 4.00, 20.00   # $ per million tokens (batch: half)

SYSTEM = """You are a native Mandarin speaker and an experienced Chinese teacher. You review short practice \
sentences written for learners of Chinese, who will read the English and write the Chinese by hand.

Rate how natural the Chinese sentence is, using this scale:
5 = a native speaker would naturally say or write exactly this
4 = natural and correct, just slightly plain, bookish or textbook-like
3 = understandable and mostly grammatical, but a native speaker would not say it this way
2 = awkward, odd in meaning, or ungrammatical
1 = broken, contradictory or nonsensical

Short and simple sentences are fine and can score 5. Judge the Chinese itself: meaning, word choice, \
collocations, grammar, measure words and register. Then check whether the English is a correct translation \
of the Chinese, and whether the target word is used with a correct meaning and grammar.
Keep "reason" to one short sentence."""

SCHEMA = {
    "type": "object",
    "properties": {
        "naturalness": {"type": "integer", "enum": [1, 2, 3, 4, 5]},
        "translation_correct": {"type": "boolean"},
        "target_word_used_correctly": {"type": "boolean"},
        "reason": {"type": "string"},
    },
    "required": ["naturalness", "translation_correct", "target_word_used_correctly", "reason"],
    "additionalProperties": False,
}


def sentence_id(chinese: str, english: str, target: str) -> str:
    return hashlib.sha1(f"{target}\n{chinese}\n{english}".encode()).hexdigest()


def params(s: dict) -> dict:
    return dict(
        model=MODEL, max_tokens=4000, system=SYSTEM,
        output_config={"effort": "low", "format": {"type": "json_schema", "schema": SCHEMA}},
        messages=[{"role": "user", "content":
                   f"TARGET WORD: {s['target']}\nCHINESE: {s['chinese']}\nENGLISH: {s['english']}"}],
    )


def load_jsonl(path: Path) -> list[dict]:
    return [json.loads(l) for l in path.read_text(encoding="utf-8").splitlines() if l.strip()] if path.exists() else []


def pending(run_files: list[Path]) -> list[dict]:
    judged = {j["id"] for j in load_jsonl(OUT / "judgments.jsonl")}
    todo = {}
    for f in run_files:
        for r in load_jsonl(f):
            if r.get("error") or r.get("fell_back") or not r.get("chinese"):
                continue
            sid = sentence_id(r["chinese"], r["english"], r["target"])
            if sid not in judged:
                todo[sid] = {"id": sid, "chinese": r["chinese"], "english": r["english"], "target": r["target"]}
    return list(todo.values())


def parse(message) -> dict:
    if message.stop_reason == "refusal":
        return {"error": f"refusal: {getattr(message.stop_details, 'category', None)}"}
    text = next((b.text for b in message.content if b.type == "text"), "")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return {"error": f"unparseable: {text[:100]!r} (stop_reason {message.stop_reason})"}


def record(f, s: dict, message, batch: bool, totals: dict):
    u = message.usage
    totals["in"] += u.input_tokens
    totals["out"] += u.output_tokens
    totals["cost"] += (u.input_tokens * PRICE_IN + u.output_tokens * PRICE_OUT) / 1e6 * (0.5 if batch else 1)
    row = {**s, **parse(message), "judge": MODEL, "input_tokens": u.input_tokens, "output_tokens": u.output_tokens}
    f.write(json.dumps(row, ensure_ascii=False) + "\n")
    return row


def run_direct(client, items, totals):
    with (OUT / "judgments.jsonl").open("a", encoding="utf-8") as f:
        for s in items:
            row = record(f, s, client.messages.create(**params(s)), batch=False, totals=totals)
            print(f"{row.get('naturalness', '?')} | {s['chinese']} | {s['english']} | {row.get('reason') or row.get('error')}")


def run_batch(client, items, totals):
    state = OUT / "judge_batch.json"
    by_id = {s["id"]: s for s in items}
    if state.exists():   # resume polling a batch sent earlier
        saved = json.loads(state.read_text())
        batch_id, by_id = saved["batch_id"], {s["id"]: s for s in saved["items"]}
    else:
        batch = client.messages.batches.create(requests=[
            Request(custom_id=s["id"], params=MessageCreateParamsNonStreaming(**params(s))) for s in items])
        batch_id = batch.id
        state.write_text(json.dumps({"batch_id": batch_id, "items": items}, ensure_ascii=False))
        print(f"sent batch {batch_id} with {len(items)} sentences")
    while (b := client.messages.batches.retrieve(batch_id)).processing_status != "ended":
        print(f"waiting: {b.request_counts.processing} processing, {b.request_counts.succeeded} done", flush=True)
        time.sleep(60)
    retry = []
    with (OUT / "judgments.jsonl").open("a", encoding="utf-8") as f:
        for result in client.messages.batches.results(batch_id):
            s = by_id[result.custom_id]
            if result.result.type == "succeeded":
                record(f, s, result.result.message, batch=True, totals=totals)
            else:
                retry.append(s)
    if retry:   # errored / expired / canceled: once more, directly
        print(f"retrying {len(retry)} directly")
        run_direct(client, retry, totals)
    state.unlink()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", nargs="*", default=[str(OUT / "runs.jsonl")])
    ap.add_argument("--test", type=int, default=0, help="judge N sentences directly and stop")
    args = ap.parse_args()
    items = pending([Path(p) for p in args.runs])
    client = anthropic.Anthropic()
    totals = {"in": 0, "out": 0, "cost": 0.0}
    resuming = (OUT / "judge_batch.json").exists()
    if not items and not resuming:
        print("nothing left to judge")
        return
    if args.test:
        run_direct(client, items[:args.test], totals)
    else:
        run_batch(client, items, totals)
    print(f"tokens in {totals['in']:,} out {totals['out']:,}  cost ${totals['cost']:.2f}")


if __name__ == "__main__":
    main()
