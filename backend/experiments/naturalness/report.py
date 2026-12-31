"""Join runs + Claude's judgments + the human ratings into out/results.json (the data behind the report page).

    cd backend && .venv/bin/python -m experiments.naturalness.report [--runs out/runs.jsonl out/combined.jsonl]
Human ratings are read from out/human_ratings.json ({rater: {sentence id: {score, note}}}) if it exists.

"usable" = generated a sentence (no word-only fallback), Claude rates it 4-5, the translation is correct and
the target word is used correctly. Fallbacks count as not usable, so usable rate is the headline number.
Variant deltas are paired by scenario (same 50 scenarios everywhere) with 95% bootstrap intervals.
"""
import argparse
import json
import random
from collections import defaultdict
from pathlib import Path

from .judge import OUT, load_jsonl, sentence_id

BOOT = 2000
rng = random.Random(7)


def mean(xs):
    return sum(xs) / len(xs) if xs else None


def boot_ci(xs, stat=mean):
    if len(xs) < 2:
        return [None, None]
    vals = sorted(stat([xs[rng.randrange(len(xs))] for _ in xs]) for _ in range(BOOT))
    return [vals[int(0.025 * BOOT)], vals[int(0.975 * BOOT)]]


def spearman(a, b):
    def ranks(v):
        order = sorted(range(len(v)), key=lambda i: v[i])
        r = [0.0] * len(v)
        i = 0
        while i < len(v):
            j = i
            while j + 1 < len(v) and v[order[j + 1]] == v[order[i]]:
                j += 1
            for k in range(i, j + 1):
                r[order[k]] = (i + j) / 2
            i = j + 1
        return r
    ra, rb = ranks(a), ranks(b)
    ma, mb = mean(ra), mean(rb)
    cov = sum((x - ma) * (y - mb) for x, y in zip(ra, rb))
    va = sum((x - ma) ** 2 for x in ra) ** .5
    vb = sum((y - mb) ** 2 for y in rb) ** .5
    return cov / (va * vb) if va and vb else None


def agreement(pairs):
    """pairs of (rater A score, rater B score); for Claude vs a person, Claude is A."""
    a, b = [p[0] for p in pairs], [p[1] for p in pairs]
    return {"n": len(pairs),
            "exact": mean([float(x == y) for x, y in pairs]),
            "within_1": mean([float(abs(x - y) <= 1) for x, y in pairs]),
            "spearman": spearman(a, b),
            "mean_a": mean(a), "mean_b": mean(b),
            "matrix": [[sum(1 for x, y in pairs if x == i and y == j) for j in range(1, 6)] for i in range(1, 6)],
            "usable_agree": mean([float((x >= 4) == (y >= 4)) for x, y in pairs])}


def enrich(rows, judgments):
    out = []
    for r in rows:
        if r.get("error"):
            continue
        j = None if r.get("fell_back") else judgments.get(sentence_id(r["chinese"], r["english"], r["target"]))
        nat = j.get("naturalness") if j else None
        usable = bool(j and nat is not None and nat >= 4 and j.get("translation_correct")
                      and j.get("target_word_used_correctly"))
        out.append({**r, "sid": sentence_id(r["chinese"], r["english"], r["target"]),
                    "nat": nat, "usable": usable, "judged": nat is not None,
                    "reason": j.get("reason") if j else None,
                    "translation_correct": j.get("translation_correct") if j else None,
                    "target_ok": j.get("target_word_used_correctly") if j else None})
    return out


def summarize(rows):
    nats = [r["nat"] for r in rows if r["nat"] is not None]
    gen = [r for r in rows if not r["fell_back"]]
    return {
        "n": len(rows),
        "judged": len(nats),
        "usable_rate": mean([float(r["usable"]) for r in rows]),
        "usable_ci": boot_ci([float(r["usable"]) for r in rows]),
        "naturalness": mean(nats),
        "naturalness_ci": boot_ci(nats),
        "fallback_rate": mean([float(r["fell_back"]) for r in rows]),
        "seconds": mean([r["seconds"] for r in rows if r.get("seconds") is not None]),
        "llm_calls": mean([r["llm_calls"] for r in rows if r.get("llm_calls") is not None]),
        "unseen_rate": mean([float(bool(r.get("unseen_strict"))) for r in gen]) if gen else None,
        "translation_ok": mean([float(r["translation_correct"]) for r in rows if r["translation_correct"] is not None]),
        "target_ok": mean([float(r["target_ok"]) for r in rows if r["target_ok"] is not None]),
        "rewritten": sum(1 for r in rows if r.get("rewritten_from")),
        **diversity([r["chinese"] for r in gen]),
    }


def diversity(sentences):
    """How repetitive a condition's sentences are, across its 50 scenarios (no judge needed).
    same_opening: share of sentences whose first two characters another sentence also starts with.
    distinct_bigrams: distinct character pairs / all pairs (higher = more varied wording)."""
    if len(sentences) < 2:
        return {"same_opening": None, "distinct_bigrams": None, "top_opening": None, "length": None}
    openings = [s[:2] for s in sentences]
    counts = {o: openings.count(o) for o in set(openings)}
    bigrams = [s[i:i + 2] for s in sentences for i in range(len(s) - 1)]
    top = max(counts.items(), key=lambda kv: kv[1])
    return {"same_opening": mean([float(counts[o] > 1) for o in openings]),
            "distinct_bigrams": len(set(bigrams)) / len(bigrams) if bigrams else None,
            "top_opening": f"{top[0]}… ×{top[1]}",
            "length": mean([len(s) for s in sentences])}


def paired_delta(base, other, field):
    b = {r["scenario"]: r for r in base}
    pairs = []
    for r in other:
        if r["scenario"] in b:
            x, y = b[r["scenario"]][field], r[field]
            if x is not None and y is not None:
                pairs.append(float(y) - float(x))
    return {"delta": mean(pairs), "ci": boot_ci(pairs), "pairs": len(pairs)}


def example(r):
    return {k: r.get(k) for k in ("model", "variant", "scenario", "known_size", "target", "chinese", "english",
                                  "nat", "reason", "rewritten_from")}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", nargs="+", default=[str(OUT / "runs.jsonl")])
    args = ap.parse_args()
    judgments = {j["id"]: j for j in load_jsonl(OUT / "judgments.jsonl") if "error" not in j}
    rows = enrich([r for f in args.runs for r in load_jsonl(Path(f))], judgments)

    groups = defaultdict(list)
    for r in rows:
        groups[(r["model"], r["variant"])].append(r)

    conditions = [{"model": m, "variant": v, **summarize(g)} for (m, v), g in sorted(groups.items())]

    by_size = []
    for (m, v), g in sorted(groups.items()):
        sizes = defaultdict(list)
        for r in g:
            sizes[r["known_size"]].append(r)
        for n, gs in sorted(sizes.items()):
            s = summarize(gs)
            by_size.append({"model": m, "variant": v, "known_size": n,
                            **{k: s[k] for k in ("n", "usable_rate", "naturalness", "fallback_rate", "seconds")}})

    deltas = []
    for (m, v), g in sorted(groups.items()):
        base = groups.get((m, "baseline"))
        if v == "baseline" or not base:
            continue
        deltas.append({"model": m, "variant": v,
                       "usable": paired_delta(base, g, "usable"),
                       "naturalness": paired_delta(base, g, "nat"),
                       "fallback": paired_delta(base, g, "fell_back")})

    examples = {}
    for (m, v), g in sorted(groups.items()):
        judged = sorted([r for r in g if r["nat"] is not None], key=lambda r: (-r["nat"], r["scenario"]))
        examples[f"{m}|{v}"] = {"best": [example(r) for r in judged[:3]],
                                "worst": [example(r) for r in judged[::-1][:3]]}

    human = {}
    hp = OUT / "human_ratings.json"   # {rater label: {sentence id: {"score": 1-5, "note": str}}}
    if hp.exists():
        raters = json.loads(hp.read_text())
        human = {"raters": {}, "notes": [], "between_raters": None}
        for name, ratings in raters.items():
            pairs = [(judgments[i]["naturalness"], r["score"]) for i, r in ratings.items() if i in judgments]
            human["notes"] += [{"rater": name, "chinese": judgments[i]["chinese"], "note": r["note"],
                                "score": r["score"], "claude": judgments[i]["naturalness"]}
                               for i, r in ratings.items() if r.get("note") and i in judgments]
            if pairs:
                human["raters"][name] = agreement(pairs)
        names = list(raters)
        if len(names) >= 2:
            a, b = raters[names[0]], raters[names[1]]
            both = [(a[i]["score"], b[i]["score"]) for i in a if i in b]
            if both:
                human["between_raters"] = {"between": names[:2], **agreement(both)}

    judged_rows = [j for j in judgments.values()]
    cost = {"sentences_judged": len(judged_rows),
            "input_tokens": sum(j.get("input_tokens", 0) for j in judged_rows),
            "output_tokens": sum(j.get("output_tokens", 0) for j in judged_rows)}

    # per target word, per model, over every setting: which words are hard regardless of settings
    per_target = defaultdict(list)
    for r in rows:
        per_target[(r["known_size"], r["target"], r["model"])].append(r)
    targets = [{"known_size": n, "target": t, "model": m, "n": len(g),
                "usable_rate": mean([float(r["usable"]) for r in g]),
                "naturalness": mean([r["nat"] for r in g if r["nat"] is not None]),
                "fallback_rate": mean([float(r["fell_back"]) for r in g])}
               for (n, t, m), g in sorted(per_target.items())]

    result = {"conditions": conditions, "by_size": by_size, "deltas": deltas, "examples": examples,
              "targets": targets, "human": human, "judge": cost, "rows": len(rows)}
    (OUT / "results.json").write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")

    print(f"{len(rows)} rows, {cost['sentences_judged']} judged sentences -> out/results.json")
    print(f"{'model':12} {'variant':17} {'usable':>7} {'nat':>5} {'fallbk':>7} {'sec':>6}")
    for c in conditions:
        f = lambda x, p=2: "-" if x is None else f"{x:.{p}f}"
        print(f"{c['model']:12} {c['variant']:17} {f(c['usable_rate']):>7} {f(c['naturalness']):>5} "
              f"{f(c['fallback_rate']):>7} {f(c['seconds'], 1):>6}")
    for name, h in (human.get("raters") or {}).items():
        print(f"{name} vs Claude: n={h['n']} exact={h['exact']:.2f} within1={h['within_1']:.2f} "
              f"spearman={h['spearman'] or 0:.2f}")
    if human.get("between_raters"):
        h = human["between_raters"]
        print(f"{' vs '.join(h['between'])}: n={h['n']} exact={h['exact']:.2f} within1={h['within_1']:.2f}")


if __name__ == "__main__":
    main()
