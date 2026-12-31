from app.pinyin import PinyinRomanizer

DICT = [("喜欢", "xǐ huan"), ("老师", "lǎo shī"), ("哪儿", "nǎ r"), ("时间", "shí jiān"), ("有时", "yǒu shí"),
        ("今天", "jīn tiān"), ("晚上", "wǎn shang"), ("我", "wǒ"), ("得", "dé")]
r = PinyinRomanizer(DICT)


def test_words_are_grouped_with_dictionary_tones():
    assert r.romanize("我喜欢老师。") == "Wǒ xǐhuan lǎoshī."
    assert r.romanize("银行在哪儿？").endswith("zài nǎr?")


def test_backward_matching_splits_you_shijian():
    assert r.segment("今天晚上有时间吗") == ["今天", "晚上", "有", "时间", "吗"]


def test_punctuation_and_capitals():
    assert r.romanize("我吃了饭。你呢？") == "Wǒ chī le fàn. Nǐ ne?"
    assert r.romanize("他说：“你好！”") == "Tā shuō: “Nǐ hǎo!”"
    assert r.romanize("我，你、他") == "Wǒ, nǐ, tā"


def test_single_de_particle_and_single_words():
    assert r.romanize("做得好") == "Zuò de hǎo"
    assert r.romanize("时") == "Shí"
