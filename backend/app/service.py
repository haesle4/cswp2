"""Application logic, independent of HTTP. Routes in main.py call this."""
from .errors import EmptyWordListError
from .generator import SentenceGenerator
from .models import PracticeItem
from .selector import TermSelector
from .store import WordStore


class PracticeService:
    def __init__(self, store: WordStore, selector: TermSelector, generator: SentenceGenerator):
        self.store = store
        self.selector = selector
        self.generator = generator

    def get_words(self) -> list[str]:
        return self.store.get_words()

    def set_words(self, words: list[str]) -> list[str]:
        return self.store.set_words(words)

    def next_item(self) -> PracticeItem:
        words = self.store.get_words()
        if not words:
            raise EmptyWordListError("The word list is empty. Add some words in the session menu first.")
        targets = self.selector.select(words)
        return self.generator.generate(targets)
