"""Words below the chosen start level count as known for sentences, but are never scheduled."""
from app.models import StudySettings


def set_level(e, level):
    e.store.save_settings(StudySettings(new_per_day=3, start_level=level))


def test_earlier_levels_are_known_but_not_scheduled(env):
    e = env()
    set_level(e, 2)
    assert e.planner.known_words() == ["我", "你", "是", "好", "学生"]   # all of HSK 1, nothing started yet
    item = e.service.next().item
    assert item.target_words == ["老师"]                                # first new word is HSK 2
    e.service.review(item.id, 3)
    assert [c.word for c in e.store.all_cards()] == ["老师"]            # HSK 1 never gets a card
    assert e.planner.known_words()[-1] == "老师"
    assert e.service.today().introduced == 1


def test_sentence_may_use_earlier_level_words(env):
    e = env([{"chinese": "因为我是学生。", "english": "Because I am a student.", "pattern_used": False}])
    set_level(e, 3)
    item = e.service.next().item
    assert item.chinese == "因为我是学生。" and len(e.llm.calls) == 1   # accepted first time
    assert "学生" in e.llm.calls[0][1] and "老师" in e.llm.calls[0][1]  # HSK 1 and 2 listed as known


def test_lowering_the_level_takes_them_away(env):
    e = env()
    set_level(e, 3)
    assert len(e.planner.known_words()) == 7
    set_level(e, 1)
    assert e.planner.known_words() == []


def test_earlier_levels_count_toward_min_known_words(env):
    e = env(min_known_words=5)
    set_level(e, 2)
    item = e.service.next().item
    assert item.meta.get("generator") != "word_only" and len(e.llm.calls) == 1


# --- Word prompts while still on HSK 1 ---------------------------------------------------------------

def test_hsk1_prompts_are_the_word_itself(env):
    e = env(sentences_from_level=2)
    item = e.service.next().item
    assert item.target_words == ["我"] and item.chinese == "我" and item.english == "I; me"
    assert item.meta["generator"] == "word_only" and e.llm.calls == []


def test_first_hsk2_word_and_hsk1_reviews_get_sentences(env):
    e = env(sentences_from_level=2, new_per_day=6)
    for _ in range(5):                                   # introduce all of HSK 1 as word prompts
        item = e.service.next().item
        assert item.meta["generator"] == "word_only"
        e.service.review(item.id, 3)
    assert e.llm.calls == []
    item = e.service.next().item                         # first HSK 2 word: a sentence
    assert item.target_words == ["老师"] and len(e.llm.calls) == 1
    e.service.review(item.id, 3)
    e.clock.advance(days=60)                             # now an HSK 1 review is due: also a sentence
    item = e.service.next().item
    assert item.targets[0].level == 1 and not item.targets[0].is_new
    assert len(e.llm.calls) == 2


def test_starting_above_hsk1_gets_sentences_at_once(env):
    e = env(sentences_from_level=2)
    e.store.save_settings(StudySettings(new_per_day=3, start_level=2))
    e.service.next()
    assert len(e.llm.calls) == 1
