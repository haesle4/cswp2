"""Today's study plan: due reviews + a daily quota of new words, and what to practice next.

Swap point: a different policy (interleaving, review caps, per-level goals) implements the
same `today` / `next_target` methods and is wired in container.py.
"""
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone, tzinfo
from typing import Callable, Optional

from ..models import DailyStats, LevelProgress, Progress
from ..store import CardStore, ReviewStore, SettingsStore
from ..vocab.loader import Vocabulary
from .known import KnownWords
from .models import Card, VocabWord
from .scheduler import Scheduler


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


@dataclass(frozen=True)
class Target:
    vocab: VocabWord
    card: Card           # a blank Card for a new word
    is_new: bool
    reason: str          # "due", "new", "due_today", "extra", "extra_new"


class DailyPlanner:
    def __init__(self, vocab: Vocabulary, cards: CardStore, reviews: ReviewStore,
                 settings: SettingsStore, scheduler: Scheduler, day_start_hour: int = 4,
                 tz: Optional[tzinfo] = None, clock: Callable[[], datetime] = utcnow,
                 extra_reviews_per_new: int = 3):
        self.vocab = vocab
        self.cards = cards
        self.reviews = reviews
        self.settings = settings
        self.scheduler = scheduler
        self.day_start_hour = day_start_hour
        self.tz = tz            # None = the Mac's local time zone
        self.clock = clock
        self.extra_reviews_per_new = extra_reviews_per_new   # extra practice: a new word after this many reviews

    def day_bounds(self, now: datetime) -> tuple[datetime, datetime]:
        """[start, end) of the study day containing `now`. Days roll over at day_start_hour."""
        local = now.astimezone(self.tz)
        start = local.replace(hour=self.day_start_hour, minute=0, second=0, microsecond=0)
        if local < start:
            start -= timedelta(days=1)
        return start, start + timedelta(days=1)

    def _snapshot(self, now: datetime):
        cards = self.cards.all_cards()
        start, end = self.day_bounds(now)
        settings = self.settings.get_settings()
        reviewed_today = {r.word for r in self.reviews.reviews_since(start)}
        due_today = [c for c in cards if not c.is_new and c.due < end]
        introduced_today = sum(1 for c in cards if c.introduced_at and c.introduced_at >= start)
        started = {c.word for c in cards}
        available_new = self.vocab.count_new(started, settings.start_level)
        new_remaining = max(0, min(settings.new_per_day - introduced_today, available_new))
        return cards, settings, reviewed_today, due_today, new_remaining, started

    def today(self, now: Optional[datetime] = None) -> DailyStats:
        now = now or self.clock()
        cards, settings, reviewed_today, due_today, new_remaining, _ = self._snapshot(now)
        due_words = {c.word for c in due_today}
        done = len(reviewed_today - due_words)
        level_reached = max([c.level for c in cards] + [settings.start_level])
        start, _ = self.day_bounds(now)
        logs = self.reviews.all_reviews()
        first = sum(1 for g in logs if g.s_before is None)
        first_today = sum(1 for g in logs if g.s_before is None and g.reviewed_at >= start)
        graded_today = sum(1 for g in logs if g.reviewed_at >= start)
        return DailyStats(
            done=done, total=done + len(due_words) + new_remaining,
            due_remaining=len(due_words), new_remaining=new_remaining,
            new_per_day=settings.new_per_day, level_reached=level_reached,
            introduced=len(cards), vocab_total=len(self.vocab),
            finished=not due_words and new_remaining == 0,
            reviews_today=graded_today - first_today, new_today=first_today,
            reviews_total=len(logs) - first, words_seen=first,
        )

    def progress(self, learned_days: int = 21) -> Progress:
        """Per HSK level: words started, and words well learned (next review >= learned_days away)."""
        start_level = self.settings.get_settings().start_level
        cards = {c.word: c for c in self.cards.all_cards()}
        levels = []
        for level in sorted({w.level for w in self.vocab.words}):
            words = [w.word for w in self.vocab.words if w.level == level]
            mine = [cards[w] for w in words if w in cards]
            learned = sum(1 for c in mine if not c.is_new and self.scheduler.interval(c.stability) >= learned_days)
            levels.append(LevelProgress(level=level, total=len(words), started=len(mine), learned=learned,
                                        skipped=level < self.vocab.practice_from(start_level)))
        return Progress(levels=levels, learned_days=learned_days)

    def next_target(self, extra: bool = False, now: Optional[datetime] = None) -> Optional[Target]:
        now = now or self.clock()
        cards, settings, _, due_today, new_remaining, started = self._snapshot(now)
        r = lambda c: self.scheduler.retrievability(c, now)

        due_now = sorted((c for c in due_today if c.due <= now), key=r)
        if due_now:
            return self._target(due_now[0], "due")
        if new_remaining > 0:
            v = self.vocab.next_new(started, settings.start_level)
            if v:
                return Target(vocab=v, card=Card(word=v.word, level=v.level), is_new=True, reason="new")
        if due_today:
            return self._target(min(due_today, key=lambda c: c.due), "due_today")
        if not extra:
            return None
        if not cards or self._reviews_since_new(now) >= self.extra_reviews_per_new:
            v = self.vocab.next_new(started, settings.start_level)
            if v:
                return Target(vocab=v, card=Card(word=v.word, level=v.level), is_new=True, reason="extra_new")
        if cards:
            return self._target(min(cards, key=r), "extra")
        return None

    def _reviews_since_new(self, now: datetime) -> int:
        """Reviews graded today since the last word tested for the first time (all of today's if none)."""
        start, _ = self.day_bounds(now)
        count = 0
        for g in reversed(self.reviews.reviews_since(start)):
            if g.s_before is None:
                break
            count += 1
        return count

    def _target(self, card: Card, reason: str) -> Target:
        v = self.vocab.get(card.word) or VocabWord(word=card.word, level=card.level, freq=0)
        return Target(vocab=v, card=card, is_new=False, reason=reason)

    def known_words(self, scope: str = "started", now: Optional[datetime] = None) -> list[str]:
        """Words a sentence may use: every word below the start level (taken as already known, never
        scheduled) plus the words actually started, in study order. Follows the current start level.
        scope="level" also allows every word at or below the highest level reached."""
        below = self.settings.get_settings().start_level
        if scope == "level":
            below = max(below, self.today(now).level_reached + 1)
        elif scope != "started":
            raise ValueError(f"Unknown vocab scope {scope!r}; use started or level")
        assumed = [w.word for w in self.vocab.words_below(below)]
        return list(dict.fromkeys(assumed + self.started_words()))

    def known_vocab(self) -> KnownWords:
        """The learner's words for the prompt guideline: every word of the levels below the selected
        one (taken as known; all of them for "HSK 5+"), plus every word started since."""
        start = self.settings.get_settings().start_level
        return KnownWords(assumed_level=min(start - 1, self.vocab.max_level),
                          assumed=[w.word for w in self.vocab.words_below(start)],
                          practising=self.started_words())

    def started_words(self) -> list[str]:
        """Started words in study order (most common first)."""
        words = {c.word for c in self.cards.all_cards()}
        ordered = [w.word for w in self.vocab.words if w.word in words]
        return ordered + sorted(words - set(ordered))
