from datetime import datetime, timedelta, timezone

from app.models import StudySettings

UTC = timezone.utc


def grade_next(e, grade=3):
    nxt = e.service.next()
    assert nxt.item is not None
    return nxt.item, e.service.review(nxt.item.id, grade)


def test_day_starts_at_4am(env):
    e = env()
    start, end = e.planner.day_bounds(datetime(2027, 1, 5, 3, 59, tzinfo=UTC))
    assert start == datetime(2027, 1, 4, 4, tzinfo=UTC)
    start, end = e.planner.day_bounds(datetime(2027, 1, 5, 4, 0, tzinfo=UTC))
    assert start == datetime(2027, 1, 5, 4, tzinfo=UTC) and end == start + timedelta(days=1)


def test_new_words_in_frequency_order_until_daily_cap(env):
    e = env(new_per_day=3)
    assert e.service.today().total == 3
    words = [grade_next(e)[0].target_words[0] for _ in range(3)]
    assert words == ["我", "你", "是"]
    today = e.service.today()
    assert (today.done, today.total, today.finished) == (3, 3, True)
    assert e.service.next().item is None


def test_extra_practice_picks_least_retrievable(env):
    e = env(new_per_day=2)
    grade_next(e, 1)          # 我: Again → low stability
    grade_next(e, 4)          # 你: Easy
    e.clock.advance(hours=1)
    # 我 is due again later today (S≈0.4d), so the plan isn't finished; it comes back first.
    assert not e.service.today().finished
    e.clock.advance(hours=12)
    item, _ = grade_next(e, 4)
    assert item.target_words == ["我"]
    assert e.service.next().item is None
    extra = e.service.next(extra=True).item
    assert extra is not None and extra.meta["reason"] == "extra"


def test_due_reviews_come_before_new_words(env):
    e = env(new_per_day=1)
    grade_next(e, 3)                              # 我, due in ~3 days
    e.clock.advance(days=4)
    item, _ = grade_next(e, 3)
    assert item.target_words == ["我"] and item.meta["reason"] == "due"
    item2, _ = grade_next(e, 3)
    assert item2.target_words == ["你"] and item2.targets[0].is_new


def test_start_level_skips_lower_levels(env):
    e = env()
    e.store.save_settings(StudySettings(new_per_day=3, start_level=2))
    item = e.service.next().item
    assert item.target_words == ["老师"]
    assert e.service.today().level_reached == 2


def test_again_card_counts_as_remaining_not_done(env):
    e = env(new_per_day=1)
    grade_next(e, 1)
    today = e.service.today()
    assert today.done == 0 and today.due_remaining == 1 and not today.finished


def grade_extra(e, grade=3):
    nxt = e.service.next(extra=True)
    assert nxt.item is not None
    e.service.review(nxt.item.id, grade)
    return nxt.item


def test_extra_practice_adds_a_new_word_after_three_reviews(env):
    e = env(new_per_day=1)
    grade_next(e, 3)                                  # today's one new word: 我
    assert e.service.today().finished
    items = [grade_extra(e) for _ in range(8)]
    assert [i.meta["reason"] for i in items] == ["extra"] * 3 + ["extra_new"] + ["extra"] * 3 + ["extra_new"]
    assert [i.target_words[0] for i in items if i.meta["reason"] == "extra_new"] == ["你", "是"]
    assert all(i.targets[0].is_new for i in items if i.meta["reason"] == "extra_new")


def test_extra_reviews_per_new_is_configurable(env):
    e = env(new_per_day=1)
    e.planner.extra_reviews_per_new = 0               # every extra card is a new word
    grade_next(e, 3)
    assert [grade_extra(e).meta["reason"] for _ in range(2)] == ["extra_new", "extra_new"]


def test_tracker_counts_reviews_and_new_words(env):
    e = env(new_per_day=1)
    grade_next(e, 3)
    for _ in range(8):
        grade_extra(e)
    t = e.service.today()
    assert (t.reviews_today, t.new_today, t.reviews_total, t.words_seen) == (6, 3, 6, 3)
    e.clock.advance(days=1)
    t = e.service.today()
    assert (t.reviews_today, t.new_today, t.reviews_total, t.words_seen) == (0, 0, 6, 3)
