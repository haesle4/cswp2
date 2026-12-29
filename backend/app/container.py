"""The single wiring point. Reads config.json and builds every component.

To swap an implementation (new selector, store, LLM provider...), add it here.
Nothing else in the app needs to change.
"""
import json
from pathlib import Path
from typing import Any

from .generator import LLMSentenceGenerator, SentenceGenerator
from .llm.base import LLMClient
from .llm.ollama import OllamaClient
from .selector import RandomSelector, TermSelector
from .service import PracticeService
from .store import JsonWordStore, WordStore

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG_PATH = BACKEND_DIR / "config.json"


def load_config(path: Path = DEFAULT_CONFIG_PATH) -> dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def build_store(cfg: dict) -> WordStore:
    data_dir = BACKEND_DIR / cfg.get("data_dir", "data")
    return JsonWordStore(data_dir / "words.json")


def build_selector(cfg: dict) -> TermSelector:
    kind = cfg.get("selector", "random")
    if kind == "random":
        return RandomSelector(count=1)
    raise ValueError(f"Unknown selector {kind!r} in config.json")


def build_llm(cfg: dict) -> LLMClient:
    llm = cfg.get("llm", {})
    provider = llm.get("provider", "ollama")
    if provider == "ollama":
        return OllamaClient(model=llm.get("model", "qwen2.5"),
                            base_url=llm.get("base_url", "http://localhost:11434"),
                            temperature=llm.get("temperature", 0.8),
                            timeout_s=llm.get("timeout_s", 60))
    raise ValueError(f"Unknown llm.provider {provider!r} in config.json")


def build_generator(cfg: dict) -> SentenceGenerator:
    kind = cfg.get("generator", "llm")
    if kind == "llm":
        gen = cfg.get("generation", {})
        return LLMSentenceGenerator(build_llm(cfg),
                                    script=gen.get("script", "Simplified"),
                                    max_retries=gen.get("max_retries", 3))
    raise ValueError(f"Unknown generator {kind!r} in config.json")


def build_service(cfg: dict | None = None) -> PracticeService:
    cfg = cfg if cfg is not None else load_config()
    return PracticeService(store=build_store(cfg),
                           selector=build_selector(cfg),
                           generator=build_generator(cfg))
