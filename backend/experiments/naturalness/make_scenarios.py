"""Builds scenarios.json: the fixed set every model and setting is tested on.

Run once (seeded); after that scenarios.json is frozen and can be read or edited by hand.
    cd backend && .venv/bin/python -m experiments.naturalness.make_scenarios
Each scenario is a simulated learner who knows the first N words in study order, a target word they'd
meet next, and a full variation spec (pattern, topic, sentence type, time frame, subject).
"""
import json
import random
from pathlib import Path

from app.srs.known import allowed_chars, han_chars
from app.variation.picker import VariationPicker
from app.vocab.loader import Vocabulary

HERE = Path(__file__).parent
SIZES = [50, 150, 500, 1250, 2200]     # ≈ start, early, end of HSK 1, end of HSK 2, end of HSK 3
PER_SIZE = 10
WINDOW = 100                           # targets come from the next 100 new words after N
LENGTH_MIX = {1: 3, 2: 5, 3: 2}        # characters per target word (3 = three or more)
SEED = 20261231


def pick_targets(candidates, rng):
    by_len = {1: [], 2: [], 3: []}
    for w in candidates:
        by_len[min(len(w.word), 3)].append(w)
    chosen = []
    for length, n in LENGTH_MIX.items():
        chosen += rng.sample(by_len[length], min(n, len(by_len[length])))
    rest = [w for w in candidates if w not in chosen]
    chosen += rng.sample(rest, PER_SIZE - len(chosen))      # top up if a length was short
    rng.shuffle(chosen)
    return chosen


def cycle(options, n, rng):
    """n items covering every option as evenly as possible, in random order."""
    out = []
    while len(out) < n:
        batch = list(options)
        rng.shuffle(batch)
        out += batch
    return out[:n]


def main():
    rng = random.Random(SEED)
    vocab = Vocabulary.load()
    picker = VariationPicker(rng=random.Random(SEED))
    scenarios = []
    for n in SIZES:
        known = vocab.words[:n]
        level = known[-1].level
        targets = pick_targets(vocab.words[n:n + WINDOW], rng)
        topics = cycle(picker.topics, PER_SIZE, rng)
        types = cycle(picker.sentence_types, PER_SIZE, rng)
        times = cycle(picker.time_frames, PER_SIZE, rng)
        used_patterns: set[str] = set()
        for i, t in enumerate(targets):
            allowed = allowed_chars([w.word for w in known], [t.word])
            usable = picker.usable_patterns(level, allowed)
            fresh = [p for p in usable if p.id not in used_patterns] or usable
            pattern = rng.choice(fresh) if fresh else None
            if pattern:
                used_patterns.add(pattern.id)
            subjects = [s for s in picker.subjects if han_chars(s) <= allowed]
            scenarios.append({
                "id": f"n{n}-{i + 1:02d}",
                "known_size": n,
                "level": level,
                "target": {"word": t.word, "pinyin": t.pinyin, "meaning": t.meaning, "level": t.level},
                "spec": {"pattern_id": pattern.id if pattern else None, "topic": topics[i],
                         "sentence_type": types[i], "time_frame": times[i],
                         "subject": rng.choice(subjects) if subjects else None},
            })
    (HERE / "scenarios.json").write_text(json.dumps(scenarios, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"wrote {len(scenarios)} scenarios to {HERE / 'scenarios.json'}")


if __name__ == "__main__":
    main()
