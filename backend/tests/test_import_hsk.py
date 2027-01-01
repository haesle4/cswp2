"""Which dictionary reading the HSK import keeps for a character with several (scripts/import_hsk.py)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))

from import_hsk import best_form  # noqa: E402

from app.vocab.loader import Vocabulary  # noqa: E402


def form(pinyin, *meanings):
    return {"transcriptions": {"pinyin": pinyin}, "meanings": list(meanings)}


def test_keeps_the_usual_reading_not_the_one_with_most_meanings():
    forms = [form("Zhōng", "China", "Chinese", "surname Zhong"),
             form("zhōng", "within; among; in", "middle; center", "(dialect) OK; all right"),
             form("zhòng", "to hit (the mark)", "to be hit by", "to suffer", "to win (a prize)")]
    chosen, meanings = best_form(forms, "中")
    assert chosen["transcriptions"]["pinyin"] == "zhōng" and meanings[1] == "middle; center"


def test_same_reading_twice_takes_the_fuller_entry():
    forms = [form("nián", "grain; harvest (old)"), form("nián", "year", "per year", "CL:个"), form("Nián", "surname Nian")]
    assert best_form(forms, "年")[1] == ["year", "per year"]   # "CL:" glosses are dropped


def test_neutral_tone_in_the_dictionary_matches():
    forms = [form("dōng xī", "east and west"), form("dōng xi", "thing", "stuff", "person")]
    assert best_form(forms, "东西")[0]["transcriptions"]["pinyin"] == "dōng xi"


def test_hand_checked_readings_win():
    forms = [form("cháng", "length", "long"), form("zhǎng", "chief", "head", "elder", "to grow")]
    assert best_form(forms, "长")[0]["transcriptions"]["pinyin"] == "cháng"


def test_the_shipped_word_list_has_the_learner_readings():
    v = Vocabulary.load()
    expected = {"中": "zhōng", "吗": "ma", "没": "méi", "着": "zhe", "雨": "yǔ", "长": "cháng", "胖": "pàng"}
    assert {w: v.get(w).pinyin for w in expected} == expected
    assert v.get("中").meaning.startswith("within; among")
