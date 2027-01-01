"""Switchable generation settings: unseen characters, HSK-level vocabulary, variety requests, naturalness step.
Defaults in code = the original behaviour; config.json picks the ones in use."""
import json
import random

import httpx

from app.generator import LLMSentenceGenerator
from app.llm.ollama import OllamaClient
from app.models import StudySettings
from app.naturalness import RateAndRetry, Rewrite, build_naturalness
from app.srs.models import VocabWord
from app.variation.picker import DIMENSIONS, VariationPicker

from .conftest import FakeLLM

WORD = VocabWord("喜欢", 2, 7, "xǐhuan", "to like")
KNOWN = ["我", "你", "是", "好", "学生", "老师", "吗"]
ALLOWED = set("".join(KNOWN)) | set("喜欢")


def spec(**kw):
    return VariationPicker(rng=random.Random(1), **kw).pick(2, ALLOWED, [])


def out(chinese, english="I like it."):
    return {"chinese": chinese, "english": english, "pattern_used": False}


# --- unseen characters -------------------------------------------------------------------------------

def test_one_unseen_character_allowed_two_rejected():
    gen = LLMSentenceGenerator(FakeLLM([out("我喜欢吃。"), out("我喜欢吃饭。")]), max_unseen_chars=1)
    item = gen.generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢吃。" and item.meta["unseen_chars"] == ["吃"]
    llm = FakeLLM([out("我喜欢吃饭。"), out("我喜欢老师。")])
    item = LLMSentenceGenerator(llm, max_unseen_chars=1).generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢老师。" and "at most 1" in llm.calls[1][1]


def test_unseen_allowance_is_in_the_prompt_only_when_on():
    _, strict = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, spec(), ALLOWED, KNOWN)
    system, relaxed = LLMSentenceGenerator(FakeLLM([{}]), max_unseen_chars=1).render(WORD, spec(), ALLOWED, KNOWN)
    assert "not listed above" not in strict and "not listed above" in relaxed
    assert "at most 1 other character," in system and "$" not in system + relaxed


# --- variety dimensions ------------------------------------------------------------------------------

def test_default_prompt_keeps_every_variety_line():
    _, user = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, spec(), ALLOWED, KNOWN)
    for label in ("Grammar pattern:", "Topic (if possible):", "Sentence type:", "Time frame:", "Subject:"):
        assert label in user


def test_disabled_dimension_is_left_out():
    _, user = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, spec().without("topic"), ALLOWED, KNOWN)
    assert "Topic" not in user and "Sentence type:" in user
    s = spec(dimensions=["pattern"])
    assert s.disabled == frozenset(DIMENSIONS) - {"pattern"} and s.as_meta()["topic"] is None


def test_no_variety_drops_the_whole_block():
    _, user = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, spec(dimensions=[]), ALLOWED, KNOWN)
    assert "REQUESTED VARIETY" not in user and "$" not in user


# --- naturalness step --------------------------------------------------------------------------------

def test_rate_and_retry_sends_low_scores_back_with_the_reason():
    gen_llm = FakeLLM([out("我喜欢是学生。"), out("我喜欢老师。")])
    rater = FakeLLM([{"score": 2, "problem": "喜欢是 is ungrammatical"}, {"score": 5, "problem": ""}])
    item = LLMSentenceGenerator(gen_llm, naturalness=RateAndRetry(rater)).generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢老师。" and item.meta["naturalness_score"] == 5 and item.meta["attempts"] == 2
    assert "喜欢是 is ungrammatical" in gen_llm.calls[1][1]


def test_rate_and_retry_falls_back_to_word_only_after_all_attempts():
    rater = FakeLLM([{"score": 1, "problem": "nonsense"}])
    item = LLMSentenceGenerator(FakeLLM([out("我喜欢老师。")]), max_retries=1,
                                naturalness=RateAndRetry(rater)).generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.meta["generator"] == "word_only"


def test_rewrite_is_used_when_it_keeps_the_rules():
    rewriter = FakeLLM([{"chinese": "我喜欢你。", "english": "I like you.", "changed": True}])
    item = LLMSentenceGenerator(FakeLLM([out("我喜欢是你。")]), naturalness=Rewrite(rewriter)).generate(
        WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢你。" and item.english == "I like you."
    assert item.meta["rewritten_from"] == "我喜欢是你。"
    assert "KNOWN WORDS" in rewriter.calls[0][1] and "喜欢" in rewriter.calls[0][1]


def test_rewrite_that_breaks_a_rule_keeps_the_original():
    rewriter = FakeLLM([{"chinese": "我很喜欢吃饭。", "english": "I like eating.", "changed": True}])
    item = LLMSentenceGenerator(FakeLLM([out("我喜欢你。")]), naturalness=Rewrite(rewriter)).generate(
        WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢你。" and "吃" in item.meta["rewrite_rejected"]


def test_build_naturalness():
    assert build_naturalness("off", FakeLLM([{}])) is None
    assert build_naturalness("rate", FakeLLM([{}])).name == "rate"
    assert build_naturalness("rewrite", FakeLLM([{}])).name == "rewrite"


# --- vocabulary scope --------------------------------------------------------------------------------

def test_level_scope_allows_every_word_up_to_the_level_reached(env):
    e = env()
    e.store.save_settings(StudySettings(new_per_day=3, start_level=2))
    assert "喜欢" not in e.planner.known_words("started")     # HSK 2 word, not started
    assert "喜欢" in e.planner.known_words("level")           # level reached is 2
    assert "因为" not in e.planner.known_words("level")       # HSK 3


# --- Ollama think option -----------------------------------------------------------------------------

def test_think_option_reaches_ollama(monkeypatch):
    sent = []

    def fake_post(url, json=None, timeout=None):
        sent.append(json)
        return httpx.Response(200, json={"message": {"content": '{"ok": true}'}}, request=httpx.Request("POST", url))

    monkeypatch.setattr(httpx, "post", fake_post)
    OllamaClient("qwen3:8b", think=False).complete_json("s", "u", {})
    OllamaClient("qwen2.5").complete_json("s", "u", {})
    assert sent[0]["think"] is False and "think" not in sent[1]
