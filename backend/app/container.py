"""The single wiring point. Reads config.json and builds every component.

To swap an implementation (new planner, store, LLM provider...), change it here.
Nothing else in the app needs to change.
"""
import json
from pathlib import Path
from typing import Any

from .generator import LLMSentenceGenerator, SentenceGenerator
from .sentence_bank import CorpusFirstGenerator, SentenceBank
from .llm.base import LLMClient
from .llm.ollama import OllamaClient
from .naturalness import build_naturalness
from .pinyin import PinyinRomanizer
from .service import PracticeService
from .srs import fsrs
from .srs.planner import DailyPlanner
from .srs.scheduler import Scheduler, SchedulerParams
from .store import SqliteStore
from .variation.picker import VariationPicker
from .vocab.loader import Vocabulary

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG_PATH = BACKEND_DIR / "config.json"


def load_config(path: Path = DEFAULT_CONFIG_PATH) -> dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def build_llm(cfg: dict) -> LLMClient:
    llm = cfg.get("llm", {})
    provider = llm.get("provider", "ollama")
    if provider == "ollama":
        return OllamaClient(model=llm.get("model", "qwen2.5"),
                            base_url=llm.get("base_url", "http://localhost:11434"),
                            temperature=llm.get("temperature", 0.8),
                            timeout_s=llm.get("timeout_s", 60),
                            num_ctx=llm.get("num_ctx", 8192),
                            think=llm.get("think"))
    raise ValueError(f"Unknown llm.provider {provider!r} in config.json")


def build_generators(cfg: dict) -> dict[str, SentenceGenerator]:
    """One generator per sentence source the learner can pick (StudySettings.sentence_source)."""
    gen = cfg.get("generation", {})
    llm = build_llm(cfg)
    writer = LLMSentenceGenerator(llm, script=gen.get("script", "Simplified"),
                                  max_retries=gen.get("max_retries", 3),
                                  max_unseen_chars=gen.get("max_unseen_chars", 0),
                                  naturalness=build_naturalness(gen.get("naturalness", "off"), llm,
                                                                gen.get("naturalness_min_score", 4)))
    return {"qwen": writer,
            # real Tatoeba sentences first, the LLM when none fits
            "tatoeba": CorpusFirstGenerator(SentenceBank.load(), fallback=writer,
                                            known_words_only=gen.get("tatoeba_known_words_only", False))}


def build_scheduler(cfg: dict) -> Scheduler:
    srs = cfg.get("srs", {})
    return Scheduler(SchedulerParams(desired_retention=srs.get("desired_retention", 0.9),
                                     maximum_interval_days=srs.get("maximum_interval_days", 36500),
                                     w=srs.get("w") or list(fsrs.DEFAULT_W)))


def build_service(cfg: dict | None = None) -> PracticeService:
    cfg = cfg if cfg is not None else load_config()
    store = SqliteStore(BACKEND_DIR / cfg.get("data_dir", "data") / "practice.db")
    vocab = Vocabulary.load(cfg.get("vocab_file", "hsk30_1-4.json"))
    scheduler = build_scheduler(cfg)
    planner = DailyPlanner(vocab, cards=store, reviews=store, settings=store, scheduler=scheduler,
                           day_start_hour=cfg.get("srs", {}).get("day_start_hour", 4),
                           extra_reviews_per_new=cfg.get("srs", {}).get("extra_reviews_per_new", 3))
    return PracticeService(planner=planner, scheduler=scheduler, generator=build_generators(cfg),
                           picker=VariationPicker(dimensions=cfg.get("variation", {}).get("dimensions")), cards=store, reviews=store, items=store, settings=store,
                           recent_window=cfg.get("generation", {}).get("recent_window", 10),
                           min_known_words=cfg.get("generation", {}).get("min_known_words", 20),
                           sentences_from_level=cfg.get("generation", {}).get("sentences_from_level", 2),
                           romanizer=PinyinRomanizer((w.word, w.pinyin) for w in vocab.words),
                           vocab_scope=cfg.get("generation", {}).get("vocab_scope", "started"),
                           vocab_prompt=cfg.get("generation", {}).get("vocab_prompt", "strict"))
