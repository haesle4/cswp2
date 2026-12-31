from datetime import datetime, timedelta, timezone

import pytest

from app.srs import fsrs
from app.srs.models import Card
from app.srs.scheduler import Scheduler

NOW = datetime(2027, 1, 5, 12, tzinfo=timezone.utc)
W = fsrs.DEFAULT_W


def test_retrievability_is_90_percent_at_stability():
    assert fsrs.retrievability(10, 10) == pytest.approx(0.9)
    assert fsrs.retrievability(0, 10) == 1.0


def test_interval_equals_stability_at_90_percent():
    assert fsrs.interval_days(7.5, 0.9, 36500) == pytest.approx(7.5)


@pytest.mark.parametrize("grade", [1, 2, 3, 4])
def test_new_card_initial_state(grade):
    card, log = Scheduler().review(Card("我", 1), grade, NOW)
    assert card.stability == pytest.approx(W[grade - 1])
    assert 1 <= card.difficulty <= 10
    assert card.due == NOW + timedelta(days=W[grade - 1])
    assert card.reps == 1 and card.lapses == 0
    assert log.s_before is None and log.elapsed_days is None


def test_easier_grades_give_lower_difficulty():
    ds = [Scheduler().review(Card("我", 1), g, NOW)[0].difficulty for g in (1, 2, 3, 4)]
    assert ds == sorted(ds, reverse=True)


def test_good_review_after_interval_grows_stability():
    s = Scheduler()
    c, _ = s.review(Card("我", 1), 3, NOW)
    later = c.due
    c2, log = s.review(c, 3, later)
    assert c2.stability > c.stability
    assert log.retrievability == pytest.approx(0.9, abs=0.01)


def test_again_is_a_lapse_and_never_raises_stability():
    s = Scheduler()
    c, _ = s.review(Card("我", 1), 4, NOW)            # S ≈ 15.7
    c2, _ = s.review(c, 1, NOW + timedelta(days=20))
    assert c2.stability < c.stability
    assert c2.lapses == 1
    assert c2.difficulty > c.difficulty


def test_same_day_review_uses_short_term_formula():
    s = Scheduler()
    c, _ = s.review(Card("我", 1), 3, NOW)
    again, _ = s.review(c, 1, NOW + timedelta(hours=2))
    good, _ = s.review(c, 3, NOW + timedelta(hours=2))
    assert again.stability == pytest.approx(fsrs.short_term_stability(W, c.stability, 1))
    assert again.stability < c.stability < good.stability


def test_difficulty_stays_in_range_after_many_agains():
    s, c, t = Scheduler(), Card("我", 1), NOW
    for _ in range(30):
        c, _ = s.review(c, 1, t)
        t += timedelta(days=2)
    assert 1 <= c.difficulty <= 10


def test_preview_matches_review():
    s = Scheduler()
    c, _ = s.review(Card("我", 1), 3, NOW)
    t = NOW + timedelta(days=4)
    preview = s.preview(c, t)
    for g in (1, 2, 3, 4):
        assert preview[g] == pytest.approx(s.interval(s.review(c, g, t)[0].stability), abs=1e-3)
    assert preview[1] < preview[2] < preview[3] < preview[4]
