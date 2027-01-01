"""The guideline prompt (levels below the selected one + words started), strict Tatoeba, and "HSK 5+"."""
from app.generator import LLMSentenceGenerator
from app.models import StudySettings
from app.sentence_bank import CorpusFirstGenerator, Entry, SentenceBank
from app.srs.known import KnownWords

from .conftest import FakeLLM


def guideline(e, level):
    e.store.save_settings(StudySettings(new_per_day=3, start_level=level))
    e.service.vocab_prompt = "guideline"
    e.service.vocab_scope = "level"


def test_known_words_lists_assumed_levels_then_started_words():
    k = KnownWords(2, ["我", "你"], ["你", "因为"])
    assert list(k) == ["我", "你", "因为"] and k.practising == ["因为"] and k.assumed_level == 2


def test_prompt_describes_levels_and_started_words_as_a_guideline(env):
    e = env([{"chinese": "因为我是学生。", "english": "Because I am a student.", "pattern_used": False}])
    guideline(e, 3)
    item = e.service.next().item
    assert item.target_words == ["因为"] and item.chinese == "因为我是学生。"
    system, user = e.llm.calls[0]
    assert "WORDS THE LEARNER KNOWS (a guideline: use mostly these):\nevery HSK 1-2 word." in user
    assert "学生" not in user.split("WORDS THE LEARNER KNOWS")[1].split("\n")[1]   # levels named, not listed
    assert "strong guideline, not an absolute rule" in system and "use nothing else" not in user

    e.service.review(item.id, 3)
    e.service.next(extra=True)
    assert "every HSK 1-2 word, plus these words they have started: 因为." in e.llm.calls[-1][1]


def test_characters_above_the_level_are_still_rejected(env):
    e = env([{"chinese": "因为我是老师。", "english": "Because I am a teacher.", "pattern_used": False},
             {"chinese": "我是老师。", "english": "I am a teacher.", "pattern_used": False}])
    guideline(e, 2)   # learner is on HSK 2: 因为 (HSK 3) is beyond the safety net
    item = e.service.next().item
    assert item.target_words == ["老师"] and item.chinese == "我是老师。"
    assert len(e.llm.calls) == 2 and "因" in e.llm.calls[1][1]   # rejected, and told why


def test_strict_prompt_is_unchanged(env):
    e = env()
    e.service.next()
    system, user = e.llm.calls[0]
    assert "KNOWN WORDS (use nothing else):" in user and "Build the sentence ONLY from the KNOWN WORDS" in system


def test_tatoeba_can_require_the_learners_own_words():
    bank = SentenceBank([Entry(1, "我是老师。", "I am a teacher.", ("我", "是", "老师", "。"))])
    writer = LLMSentenceGenerator(FakeLLM([{"chinese": "我是。", "english": "It's me.", "pattern_used": False}]))
    from .test_sentence_bank import spec
    from app.srs.models import VocabWord
    me = VocabWord("我", 1, 1, "wǒ", "I; me")
    allowed = set("我是老师")                       # the safety net allows 老师...
    known = KnownWords(0, [], ["我", "是"])          # ...but the learner hasn't started it
    assert CorpusFirstGenerator(bank, writer).generate(me, spec(), allowed, known).meta["generator"] == "tatoeba"
    strict = CorpusFirstGenerator(bank, writer, known_words_only=True).generate(me, spec(), allowed, known)
    assert strict.meta["generator"] == "llm" and strict.meta["corpus"] == "no matching sentence"


def test_hsk5_plus_knows_everything_and_practises_from_the_start(env):
    e = env()
    guideline(e, 5)
    item = e.service.next().item
    assert item.target_words == ["我"]                                   # writing practice from HSK 1
    assert "every HSK 1-3 word." in e.llm.calls[0][1]                   # the whole (test) list is known
    assert e.service.today().new_remaining == 3
    assert not any(l.skipped for l in e.service.progress().levels)


def test_settings_accept_hsk5_plus_only(env):
    e = env()
    assert e.client.put("/settings", json={"new_per_day": 3, "start_level": 5}).status_code == 200
    assert e.client.put("/settings", json={"new_per_day": 3, "start_level": 6}).status_code == 422


def test_single_words_until_enough_words_are_seen(env):
    e = env(min_known_words=2)
    guideline(e, 1)
    first = e.service.next().item
    assert first.meta["generator"] == "word_only" and first.meta["fallback_reason"] == "fewer than 2 words seen"
    e.service.review(first.id, 3)
    second = e.service.next().item
    assert second.meta["generator"] == "word_only"          # 1 word seen
    e.service.review(second.id, 3)
    assert e.service.next().item.meta["generator"] == "llm"  # 2 seen: sentences start


def test_levels_below_the_start_count_as_seen(env):
    e = env(min_known_words=5)
    guideline(e, 2)   # all five HSK 1 words count as seen
    assert e.service.next().item.meta["generator"] == "llm"
