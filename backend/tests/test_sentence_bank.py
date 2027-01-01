"""Real Tatoeba sentences first, the LLM when none fits."""
import random
from dataclasses import replace

import pytest

from app.container import build_generators
from app.generator import LLMSentenceGenerator
from app.sentence_bank import CorpusFirstGenerator, Entry, SentenceBank, contains_word
from app.srs.models import VocabWord
from app.variation.picker import VariationPicker

from .conftest import FakeLLM

ALLOWED = set("我你他不明白说的话有一点儿事白色车很好学生")


def bank(*rows):
    return SentenceBank([Entry(i, zh, en, tuple(words)) for i, (zh, en, words) in enumerate(rows)])


BANK = bank(
    ("我不明白他说的话。", "I don't understand what he says.", ["我", "不", "明白", "他", "说", "的", "话", "。"]),
    ("我有一点儿事。", "I have something on.", ["我", "有", "一点儿", "事", "。"]),
    ("他的车是白色的。", "His car is white.", ["他", "的", "车", "是", "白色", "的", "。"]),
    ("我的车很白。", "My car is very white.", ["我", "的", "车", "很", "白", "。"]),
    ("你好。", "Hello.", ["你好", "。"]),
)


def word(w):
    return VocabWord(w, 2, 1, "", "meaning")


def spec(recent=()):
    return replace(VariationPicker(rng=random.Random(1)).pick(2, ALLOWED, []), recent=tuple(recent))


@pytest.mark.parametrize("words,target,expected", [
    (["我", "不", "明白", "。"], "白", False),             # inside another word
    (["他", "成为", "了", "老师"], "为了", False),          # spans the middle of a word
    (["他", "打", "出租车", "以", "及时", "到"], "以及", False),
    (["我", "有", "一点儿", "事"], "有一点儿", True),        # spans whole words
    (["我", "的", "车", "很", "白"], "白", True),
    (["白", "车", "很", "白"], "白", True),                  # a later occurrence counts
])
def test_contains_word(words, target, expected):
    assert contains_word(words, target) is expected


def test_find_needs_whole_word_and_known_characters():
    assert [e.zh for e in BANK.find("白", ALLOWED)] == ["我的车很白。"]
    assert [e.zh for e in BANK.find("有一点儿", ALLOWED)] == ["我有一点儿事。"]
    assert BANK.find("白", ALLOWED - {"车"}) == []


def test_corpus_sentence_is_used_with_its_human_translation():
    llm = FakeLLM([])
    gen = CorpusFirstGenerator(BANK, LLMSentenceGenerator(llm))
    item = gen.generate(word("白"), spec(), ALLOWED, [])
    assert (item.chinese, item.english) == ("我的车很白。", "My car is very white.")
    assert item.meta["generator"] == "tatoeba" and item.meta["source_id"] == 3 and "CC BY" in item.meta["license"]
    assert llm.calls == []


def test_falls_back_to_the_llm_when_nothing_fits_or_only_recent_ones_do():
    out = {"chinese": "我很白。", "english": "I am very white.", "pattern_used": False}
    gen = CorpusFirstGenerator(BANK, LLMSentenceGenerator(FakeLLM([out])))
    item = gen.generate(word("白"), spec(recent=["我的车很白。"]), ALLOWED, [])
    assert item.chinese == "我很白。" and item.meta["corpus"] == "no matching sentence"


def test_prefers_sentences_in_the_length_range():
    b = bank(("我好。", "I'm fine.", ["我", "好", "。"]), ("我很好学生好。", "x", ["我", "很", "好", "学生", "好", "。"]))
    gen = CorpusFirstGenerator(b, LLMSentenceGenerator(FakeLLM([])), min_len=4)
    assert gen.pick(word("好"), spec(), ALLOWED).zh == "我很好学生好。"


def test_real_corpus_loads_and_matches():
    real = SentenceBank.load()
    assert len(real.entries) > 10000
    hits = real.find("认为", set("我认为没人能做到你他她是好的不对这样很"))
    assert hits and all(contains_word(e.words, "认为") for e in hits)


def test_container_builds_one_generator_per_source():
    gens = build_generators({"llm": {"model": "x"}, "generation": {}})
    assert isinstance(gens["qwen"], LLMSentenceGenerator)
    assert isinstance(gens["tatoeba"], CorpusFirstGenerator) and gens["tatoeba"].fallback is gens["qwen"]


def test_sentence_source_setting_picks_the_generator(env):
    e = env()
    writer = e.service.generator
    e.service.generator = {"qwen": writer,
                           "tatoeba": CorpusFirstGenerator(bank(("我。", "Me.", ["我", "。"])), fallback=writer)}
    assert e.client.get("/next").json()["item"]["meta"]["generator"] == "tatoeba"   # the default
    settings = {"new_per_day": 3, "start_level": 1, "sentence_source": "qwen"}
    assert e.client.put("/settings", json=settings).json() == settings
    assert e.client.get("/next").json()["item"]["meta"]["generator"] == "llm"
    assert e.client.put("/settings", json={**settings, "sentence_source": "books"}).status_code == 422


def test_prefers_sentences_whose_translation_mentions_the_meaning():
    from app.sentence_bank import meaning_in_translation
    assert meaning_in_translation("as well as; too; and", "I like it too.")
    assert not meaning_in_translation("as well as; too; and", "He took a taxi to get there in time.")
    b = bank(("我的车很白。", "My car is very clean.", ["我", "的", "车", "很", "白", "。"]),
             ("他的车很白。", "His car is very white.", ["他", "的", "车", "很", "白", "。"]))
    gen = CorpusFirstGenerator(b, LLMSentenceGenerator(FakeLLM([])))
    w = VocabWord("白", 2, 1, "bái", "white; snowy")
    assert all(gen.pick(w, spec(), ALLOWED).en == "His car is very white." for _ in range(10))
