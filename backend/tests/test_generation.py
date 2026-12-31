import random

from app.generator import LLMSentenceGenerator
from app.llm.base import LLMError
from app.models import PracticeItem
from app.srs.models import VocabWord
from app.variation.picker import VariationPicker

from .conftest import FakeLLM

WORD = VocabWord("喜欢", 2, 7, "xǐhuan", "to like; to be fond of")
KNOWN = ["我", "你", "是", "好", "学生", "老师", "吗"]
ALLOWED = set("".join(KNOWN)) | set("喜欢")


def spec(level=2, allowed=ALLOWED, recent=()):
    return VariationPicker(rng=random.Random(1)).pick(level, allowed, list(recent))


def test_unseen_character_is_rejected_and_named_in_retry():
    llm = FakeLLM([{"chinese": "我喜欢吃饭。", "english": "I like to eat.", "pattern_used": True},
                   {"chinese": "我喜欢老师。", "english": "I like the teacher.", "pattern_used": True}])
    item = LLMSentenceGenerator(llm).generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢老师。"
    assert "吃、饭" in llm.calls[1][1]          # retry prompt names the bad characters


def test_target_word_characters_are_allowed_even_if_unseen():
    allowed = set("我") | set("喜欢")            # what allowed_chars() would build
    llm = FakeLLM([{"chinese": "我喜欢。", "english": "I like it.", "pattern_used": False}])
    assert LLMSentenceGenerator(llm).generate(WORD, spec(allowed=allowed), allowed, KNOWN).chinese == "我喜欢。"


def test_three_retries_then_word_only():
    llm = FakeLLM([{"chinese": "我喜欢吃饭。", "english": "I like to eat.", "pattern_used": False}])
    item = LLMSentenceGenerator(llm, max_retries=3).generate(WORD, spec(), ALLOWED, KNOWN)
    assert len(llm.calls) == 4          # first attempt + 3 retries
    assert item.chinese == "喜欢" and item.english == "to like; to be fond of"
    assert item.meta["generator"] == "word_only"


def test_llm_down_raises_instead_of_falling_back():
    from app.errors import GenerationError
    import pytest
    llm = FakeLLM([LLMError("connection refused")])
    with pytest.raises(GenerationError):
        LLMSentenceGenerator(llm).generate(WORD, spec(), ALLOWED, KNOWN)


def test_last_attempt_drops_pattern():
    llm = FakeLLM([{"chinese": "x", "english": "", "pattern_used": False}])
    LLMSentenceGenerator(llm, max_retries=2).generate(WORD, spec(), ALLOWED, KNOWN)
    assert len(llm.calls) == 3
    assert "Structure example" in llm.calls[0][1] and "Structure example" in llm.calls[1][1]
    assert "none; any simple structure" in llm.calls[2][1]


def test_prompt_lists_allowed_characters_and_recent_sentences():
    s = spec(recent=[PracticeItem(id="1", english="x", chinese="我是学生。", target_words=["学生"])])
    _, user = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, s, ALLOWED, KNOWN)
    assert "KNOWN WORDS (use nothing else):\n我、你、是、好、学生、老师、吗、喜欢" in user
    assert "- 我是学生。" in user
    assert "$" not in user


def test_picker_respects_level_and_known_marker_characters():
    picker = VariationPicker(rng=random.Random(0))
    allowed = set("我你是吗")
    usable = picker.usable_patterns(level=1, allowed=allowed)
    assert usable and all(p.level == 1 for p in usable)
    assert all(set(p.chars) <= allowed for p in usable)
    assert "ma" in {p.id for p in usable} and "zai_place" not in {p.id for p in usable}
    assert "yinwei_suoyi" not in {p.id for p in picker.usable_patterns(4, allowed)}


def test_picker_avoids_recent_patterns_and_topics():
    picker = VariationPicker(rng=random.Random(3))
    allowed = set("我你他是吗呢不很有的了")
    recent = []
    for i in range(6):
        s = picker.pick(1, allowed, recent)
        recent.insert(0, PracticeItem(id=str(i), english="x", chinese="我。", target_words=["我"], meta=s.as_meta()))
    ids = [r.meta["pattern_id"] for r in recent]
    topics = [r.meta["topic"] for r in recent[:5]]
    assert len(set(ids)) == len(ids)
    assert len(set(topics)) == len(topics)


def test_picker_skips_subjects_with_unknown_characters():
    s = VariationPicker(rng=random.Random(0)).pick(1, set("你"), [])
    assert s.subject == "你"


def test_empty_answer_is_retried_like_any_bad_sentence():
    llm = FakeLLM([{"chinese": "", "english": "", "pattern_used": False},
                   {"chinese": "我喜欢老师。", "english": "I like the teacher.", "pattern_used": False}])
    item = LLMSentenceGenerator(llm).generate(WORD, spec(), ALLOWED, KNOWN)
    assert item.chinese == "我喜欢老师。" and len(llm.calls) == 2
    assert "you returned no sentence" in llm.calls[1][1]


def test_large_vocabulary_lists_characters_instead_of_words():
    many = [f"词{i}" for i in range(900)]
    _, user = LLMSentenceGenerator(FakeLLM([{}])).render(WORD, spec(), ALLOWED, many)
    assert "KNOWN CHARACTERS (use nothing else):" in user and "词899" not in user
