"""Pick the blind human-rating sample: 60 distinct judged sentences, stratified by Claude's score.

    cd backend && .venv/bin/python -m experiments.naturalness.sample
Writes out/human_sample.json (id, n, chinese, english, target): the rows that get seeded into the rating page.
Nothing about model, setting or Claude's score goes into the sample, so the rating stays blind.
"""
import json
import random

from .judge import OUT, load_jsonl

SEED = 20261231
SIZE = 60


def pick(judgments: list[dict], size: int = SIZE, seed: int = SEED) -> list[dict]:
    rng = random.Random(seed)
    by_score: dict[int, list[dict]] = {}
    for j in judgments:
        if "naturalness" in j:
            by_score.setdefault(j["naturalness"], []).append(j)
    for group in by_score.values():
        rng.shuffle(group)
    chosen: list[dict] = []
    # round-robin over scores, so rare scores get as many as they have and common ones fill the rest
    while len(chosen) < size and any(by_score.values()):
        for score in sorted(by_score):
            if by_score[score] and len(chosen) < size:
                chosen.append(by_score[score].pop())
    rng.shuffle(chosen)
    return [{"id": j["id"], "n": i, "chinese": j["chinese"], "english": j["english"], "target": j["target"]}
            for i, j in enumerate(chosen)]


def main():
    judgments = [j for j in load_jsonl(OUT / "judgments.jsonl") if "error" not in j]
    sample = pick(judgments)
    (OUT / "human_sample.json").write_text(json.dumps(sample, ensure_ascii=False, indent=1), encoding="utf-8")
    scores = {j["id"]: j["naturalness"] for j in judgments}
    spread = {s: sum(1 for x in sample if scores[x["id"]] == s) for s in range(1, 6)}
    print(f"{len(sample)} sentences -> out/human_sample.json; Claude-score spread {spread}")


if __name__ == "__main__":
    main()
