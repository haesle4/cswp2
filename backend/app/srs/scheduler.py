"""Applies FSRS-5 to cards. Pure: cards in, cards out; nothing is stored here.

Swap point: a different algorithm (FSRS-6, a personalised optimiser) implements the same
`review` / `preview` methods and is wired in container.py.
"""
from dataclasses import dataclass, field
from datetime import datetime, timedelta

from . import fsrs
from .models import Card, ReviewLog


@dataclass
class SchedulerParams:
    desired_retention: float = 0.9
    maximum_interval_days: float = 36500
    w: list[float] = field(default_factory=lambda: list(fsrs.DEFAULT_W))


class Scheduler:
    def __init__(self, params: SchedulerParams | None = None):
        self.p = params or SchedulerParams()

    def _next_state(self, card: Card, grade: int, now: datetime) -> tuple[float, float, float | None, float | None]:
        """Return (stability, difficulty, elapsed_days, retrievability_before)."""
        w = self.p.w
        if card.is_new:
            return fsrs.initial_stability(w, grade), fsrs.initial_difficulty(w, grade), None, None
        elapsed = max((now - card.last_review).total_seconds() / 86400, 0.0)
        r = fsrs.retrievability(elapsed, card.stability)
        d = fsrs.next_difficulty(w, card.difficulty, grade)
        if elapsed < 1:
            s = fsrs.short_term_stability(w, card.stability, grade)
        elif grade == 1:
            s = fsrs.stability_after_lapse(w, card.difficulty, card.stability, r)
        else:
            s = fsrs.stability_after_success(w, card.difficulty, card.stability, r, grade)
        return s, d, elapsed, r

    def interval(self, stability: float) -> float:
        return fsrs.interval_days(stability, self.p.desired_retention, self.p.maximum_interval_days)

    def review(self, card: Card, grade: int, now: datetime, item_id: str = "") -> tuple[Card, ReviewLog]:
        if grade not in (1, 2, 3, 4):
            raise ValueError("grade must be 1..4")
        s, d, elapsed, r = self._next_state(card, grade, now)
        new = card.with_(
            stability=s, difficulty=d, last_review=now,
            due=now + timedelta(days=self.interval(s)),
            reps=card.reps + 1,
            lapses=card.lapses + (1 if grade == 1 and not card.is_new else 0),
            introduced_at=card.introduced_at or now,
        )
        log = ReviewLog(word=card.word, item_id=item_id, grade=grade, reviewed_at=now,
                        elapsed_days=elapsed, retrievability=r,
                        s_before=card.stability, d_before=card.difficulty, s_after=s, d_after=d)
        return new, log

    def preview(self, card: Card, now: datetime) -> dict[int, float]:
        """Interval in days that each grade would give right now."""
        return {g: round(self.interval(self._next_state(card, g, now)[0]), 4) for g in (1, 2, 3, 4)}

    def retrievability(self, card: Card, now: datetime) -> float:
        if card.is_new:
            return 0.0
        elapsed = (now - card.last_review).total_seconds() / 86400
        return fsrs.retrievability(elapsed, card.stability)
