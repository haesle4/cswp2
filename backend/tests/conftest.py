import random
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from app.generator import LLMSentenceGenerator
from app.main import app, get_service
from app.pinyin import PinyinRomanizer
from app.service import PracticeService
from app.srs.models import VocabWord
from app.srs.planner import DailyPlanner
from app.srs.scheduler import Scheduler
from app.store import MemoryStore
from app.variation.picker import VariationPicker
from app.vocab.loader import Vocabulary

UTC = timezone.utc


class Clock:
    def __init__(self, now: datetime):
        self.now = now

    def __call__(self) -> datetime:
        return self.now

    def advance(self, **kw):
        self.now += timedelta(**kw)


class FakeLLM:
    """Returns scripted outputs in order (repeats the last); records prompts."""
    name = "fake"

    def __init__(self, outputs):
        self.outputs = list(outputs)
        self.calls: list[tuple[str, str]] = []

    def complete_json(self, system, user, schema):
        out = self.outputs[min(len(self.calls), len(self.outputs) - 1)]
        self.calls.append((system, user))
        if isinstance(out, Exception):
            raise out
        if callable(out):
            return out(user)
        return out


def small_vocab() -> Vocabulary:
    return Vocabulary([
        VocabWord("我", 1, 1, "wǒ", "I; me"),
        VocabWord("你", 1, 2, "nǐ", "you"),
        VocabWord("是", 1, 3, "shì", "to be"),
        VocabWord("好", 1, 4, "hǎo", "good; well"),
        VocabWord("学生", 1, 5, "xuésheng", "student"),
        VocabWord("老师", 2, 6, "lǎoshī", "teacher"),
        VocabWord("喜欢", 2, 7, "xǐhuan", "to like"),
        VocabWord("因为", 3, 8, "yīnwèi", "because"),
    ])


class Env:
    def __init__(self, llm_outputs, new_per_day=3, start=datetime(2027, 1, 5, 12, 0, tzinfo=UTC), min_known_words=0,
                 sentences_from_level=1):
        self.clock = Clock(start)
        self.store = MemoryStore()
        self.store.settings = self.store.settings.model_copy(update={"new_per_day": new_per_day})
        self.vocab = small_vocab()
        self.scheduler = Scheduler()
        self.planner = DailyPlanner(self.vocab, self.store, self.store, self.store, self.scheduler,
                                    day_start_hour=4, tz=UTC, clock=self.clock)
        self.llm = FakeLLM(llm_outputs)
        self.service = PracticeService(
            planner=self.planner, scheduler=self.scheduler,
            generator=LLMSentenceGenerator(self.llm, max_retries=3),
            picker=VariationPicker(rng=random.Random(0)),
            cards=self.store, reviews=self.store, items=self.store, settings=self.store, clock=self.clock,
            min_known_words=min_known_words, sentences_from_level=sentences_from_level,
            romanizer=PinyinRomanizer((w.word, w.pinyin) for w in self.vocab.words))
        app.dependency_overrides[get_service] = lambda: self.service
        self.client = TestClient(app)


def echo_word(user: str) -> dict:
    """A well-behaved fake LLM: writes '<word>。' using only the target word."""
    word = user.split("TARGET WORD: ")[1].split(" ")[0]
    return {"chinese": f"{word}。", "english": "Practice the word.", "pattern_used": False}


@pytest.fixture
def env():
    yield lambda outputs=(echo_word,), **kw: Env(list(outputs), **kw)
    app.dependency_overrides.clear()
