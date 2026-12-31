"""What the experiment compares. Each variant changes one setting from the baseline (today's app)."""
from app.variation.picker import DIMENSIONS

# label -> Ollama model name and options. qwen2.5's default tag is the 7b model.
MODELS = {
    "qwen2.5:7b": {"model": "qwen2.5", "think": None},
    "qwen3:8b": {"model": "qwen3:8b", "think": False},   # no hidden reasoning: same job, same speed class
    # Fits this 18 GB Mac (~15 tokens/s) once memory-heavy apps are closed.
    "qwen2.5:14b": {"model": "qwen2.5:14b", "think": None},
}
DEFAULT_MODELS = ["qwen2.5:7b", "qwen3:8b", "qwen2.5:14b"]

VARIANTS = {
    "baseline": {},
    "unseen_1": {"max_unseen_chars": 1},
    "level_scope": {"vocab_scope": "level"},
    "no_variety": {"disabled": list(DIMENSIONS)},
    **{f"no_{d}": {"disabled": [d]} for d in DIMENSIONS},
    "natural_rate": {"naturalness": "rate"},
    "natural_rewrite": {"naturalness": "rewrite"},
}

# --quick: 2 scenarios at 2 sizes, enough to check every variant end to end.
QUICK_SCENARIOS = ["n150-01", "n150-02", "n1250-01", "n1250-02"]
