"""Application logic, independent of HTTP. Routes in main.py call this."""
from dataclasses import asdict
from datetime import datetime, timezone
from typing import Callable, Mapping

from .errors import AlreadyGradedError, NotFoundError
from .generator import SentenceGenerator, word_only_item
from .models import (CardState, DailyStats, ExportedItem, NextResponse, PracticeItem, Progress, ProgressExport,
                     ReviewResponse, StudySettings, TargetWord)
from .pinyin import Romanizer
from .srs.known import allowed_chars
from .srs.models import Card
from .srs.planner import DailyPlanner
from .srs.scheduler import Scheduler
from .store import CardStore, ItemStore, ReviewStore, SettingsStore
from .variation.picker import VariationPicker


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class PracticeService:
    def __init__(self, planner: DailyPlanner, scheduler: Scheduler,
                 generator: SentenceGenerator | Mapping[str, SentenceGenerator],
                 picker: VariationPicker, cards: CardStore, reviews: ReviewStore, items: ItemStore,
                 settings: SettingsStore, clock: Callable[[], datetime] = utcnow, recent_window: int = 10,
                 min_known_words: int = 20, sentences_from_level: int = 2,
                 romanizer: Romanizer | None = None, vocab_scope: str = "started", vocab_prompt: str = "strict"):
        self.planner = planner
        self.scheduler = scheduler
        self.generator = generator   # one generator, or one per StudySettings.sentence_source
        self.picker = picker
        self.cards = cards
        self.reviews = reviews
        self.items = items
        self.settings = settings
        self.clock = clock
        self.recent_window = recent_window
        # Until the learner has seen this many words (started, or in a level below the start level),
        # every prompt is the word itself: sentences need a vocabulary to be built from.
        self.min_known_words = min_known_words
        self.sentences_from_level = sentences_from_level   # below this HSK level, every prompt is the word itself
        self.romanizer = romanizer   # None = no pinyin
        self.vocab_scope = vocab_scope   # "started", or "level": any word up to the level reached
        if vocab_prompt not in ("strict", "guideline"):
            raise ValueError(f"Unknown vocab_prompt {vocab_prompt!r}; use strict or guideline")
        # "strict": the prompt lists the vocab_scope words and the sentence may use nothing else.
        # "guideline": the prompt describes the learner's words (levels below the selected one + words
        # started) as a guideline; vocab_scope's characters stay a hard safety net.
        self.vocab_prompt = vocab_prompt

    def today(self) -> DailyStats:
        return self.planner.today(self.clock())

    def next(self, extra: bool = False) -> NextResponse:
        now = self.clock()
        target = self.planner.next_target(extra=extra, now=now)
        today = self.planner.today(now)
        if target is None:
            return NextResponse(item=None, today=today)

        known = self.planner.known_words(self.vocab_scope, now)   # the characters' safety net
        seen = self.planner.known_vocab()                           # words started + levels below the start
        # The learner's level: the highest level started (or skipped), counting a new word about to be introduced.
        level = max(today.level_reached, target.vocab.level if target.is_new else 0)
        if level < self.sentences_from_level:
            item = word_only_item(target.vocab, f"still on HSK {level}; sentences start at HSK {self.sentences_from_level}")
        elif len(seen) < self.min_known_words:
            item = word_only_item(target.vocab, f"fewer than {self.min_known_words} words seen")
        else:
            allowed = allowed_chars(known, [target.vocab.word])
            spec = self.picker.pick(today.level_reached, allowed, self.items.recent_items(self.recent_window))
            words = seen if self.vocab_prompt == "guideline" else known
            item = self._generator().generate(target.vocab, spec, allowed, words)

        if self.romanizer is not None:
            item.pinyin = self.romanizer.romanize(item.chinese)
        v = target.vocab
        item.targets = [TargetWord(word=v.word, pinyin=v.pinyin, meaning=v.meaning, level=v.level, is_new=target.is_new)]
        item.grade_intervals = {str(g): d for g, d in self.scheduler.preview(target.card, now).items()}
        item.meta["reason"] = target.reason
        self.items.save_item(item)
        return NextResponse(item=item, today=today)

    def _generator(self) -> SentenceGenerator:
        """The generator for the learner's chosen sentence source."""
        if isinstance(self.generator, Mapping):
            return self.generator[self.settings.get_settings().sentence_source]
        return self.generator

    def review(self, item_id: str, grade: int) -> ReviewResponse:
        found = self.items.get_item(item_id)
        if found is None:
            raise NotFoundError(f"Unknown practice item {item_id}.")
        item, graded = found
        if graded:
            raise AlreadyGradedError("This sentence was already graded.")
        now = self.clock()
        states = []
        for t in item.targets:
            card = self.cards.get_card(t.word) or Card(word=t.word, level=t.level)
            new, log = self.scheduler.review(card, grade, now, item_id=item_id)
            self.cards.save_card(new)
            self.reviews.add_review(log)
            states.append(CardState(word=new.word, due=new.due, interval_days=round(self.scheduler.interval(new.stability), 4),
                                    stability=round(new.stability, 4), difficulty=round(new.difficulty, 4)))
        self.items.mark_graded(item_id)
        return ReviewResponse(cards=states, today=self.planner.today(now))

    def get_settings(self) -> StudySettings:
        return self.settings.get_settings()

    def save_settings(self, s: StudySettings) -> StudySettings:
        return self.settings.save_settings(s)

    def progress(self) -> Progress:
        return self.planner.progress()

    def export(self) -> ProgressExport:
        """A full snapshot of the learner's progress (the iPad keeps a copy and puts it in backups)."""
        return ProgressExport(
            exported_at=self.clock(),
            settings=self.settings.get_settings(),
            today=self.today(),
            cards=[asdict(c) for c in sorted(self.cards.all_cards(), key=lambda c: c.introduced_at or self.clock())],
            reviews=[asdict(r) for r in self.reviews.all_reviews()],
            items=[ExportedItem(item=i, graded=g) for i, g in self.items.all_items()],
        )
