"""Persistence: cards (FSRS state), review log, generated items, settings.

Swap point: implement these protocols with another database (or per-user accounts) and
wire it in container.py. `MemoryStore` is the in-memory version used by tests.
"""
import json
import sqlite3
import threading
from datetime import datetime
from pathlib import Path
from typing import Optional, Protocol

from .models import PracticeItem, StudySettings
from .srs.models import Card, ReviewLog


class CardStore(Protocol):
    def all_cards(self) -> list[Card]: ...
    def get_card(self, word: str) -> Optional[Card]: ...
    def save_card(self, card: Card) -> None: ...


class ReviewStore(Protocol):
    def add_review(self, log: ReviewLog) -> None: ...
    def reviews_since(self, since: datetime) -> list[ReviewLog]: ...
    def all_reviews(self) -> list[ReviewLog]: ...                                  # oldest first


class ItemStore(Protocol):
    def save_item(self, item: PracticeItem) -> None: ...
    def get_item(self, item_id: str) -> Optional[tuple[PracticeItem, bool]]: ...   # (item, graded)
    def mark_graded(self, item_id: str) -> None: ...
    def recent_items(self, n: int) -> list[PracticeItem]: ...                     # newest first
    def all_items(self) -> list[tuple[PracticeItem, bool]]: ...                   # oldest first, (item, graded)


class SettingsStore(Protocol):
    def get_settings(self) -> StudySettings: ...
    def save_settings(self, s: StudySettings) -> StudySettings: ...


def _ts(d: Optional[datetime]) -> Optional[str]:
    return d.isoformat() if d else None


def _dt(s: Optional[str]) -> Optional[datetime]:
    return datetime.fromisoformat(s) if s else None


class SqliteStore:
    """All four stores in one SQLite file. Thread-safe for FastAPI's thread pool."""

    SCHEMA = """
    CREATE TABLE IF NOT EXISTS cards (
        word TEXT PRIMARY KEY, level INTEGER NOT NULL, stability REAL, difficulty REAL,
        due TEXT, last_review TEXT, reps INTEGER NOT NULL DEFAULT 0, lapses INTEGER NOT NULL DEFAULT 0,
        introduced_at TEXT);
    CREATE TABLE IF NOT EXISTS reviews (
        id INTEGER PRIMARY KEY AUTOINCREMENT, word TEXT NOT NULL, item_id TEXT, grade INTEGER NOT NULL,
        reviewed_at TEXT NOT NULL, elapsed_days REAL, r REAL, s_before REAL, d_before REAL,
        s_after REAL NOT NULL, d_after REAL NOT NULL);
    CREATE INDEX IF NOT EXISTS reviews_at ON reviews(reviewed_at);
    CREATE TABLE IF NOT EXISTS items (
        id TEXT PRIMARY KEY, json TEXT NOT NULL, created_at TEXT NOT NULL, graded INTEGER NOT NULL DEFAULT 0);
    CREATE INDEX IF NOT EXISTS items_created ON items(created_at);
    CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    """

    def __init__(self, path: Path):
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(str(path), check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.lock = threading.Lock()
        with self.lock, self.db:
            self.db.executescript(self.SCHEMA)

    # cards
    def _card(self, r: sqlite3.Row) -> Card:
        return Card(word=r["word"], level=r["level"], stability=r["stability"], difficulty=r["difficulty"],
                    due=_dt(r["due"]), last_review=_dt(r["last_review"]), reps=r["reps"], lapses=r["lapses"],
                    introduced_at=_dt(r["introduced_at"]))

    def all_cards(self) -> list[Card]:
        with self.lock:
            return [self._card(r) for r in self.db.execute("SELECT * FROM cards")]

    def get_card(self, word: str) -> Optional[Card]:
        with self.lock:
            r = self.db.execute("SELECT * FROM cards WHERE word=?", (word,)).fetchone()
        return self._card(r) if r else None

    def save_card(self, c: Card) -> None:
        with self.lock, self.db:
            self.db.execute(
                "INSERT OR REPLACE INTO cards VALUES (?,?,?,?,?,?,?,?,?)",
                (c.word, c.level, c.stability, c.difficulty, _ts(c.due), _ts(c.last_review),
                 c.reps, c.lapses, _ts(c.introduced_at)))

    # reviews
    def add_review(self, g: ReviewLog) -> None:
        with self.lock, self.db:
            self.db.execute(
                "INSERT INTO reviews (word,item_id,grade,reviewed_at,elapsed_days,r,s_before,d_before,s_after,d_after)"
                " VALUES (?,?,?,?,?,?,?,?,?,?)",
                (g.word, g.item_id, g.grade, _ts(g.reviewed_at), g.elapsed_days, g.retrievability,
                 g.s_before, g.d_before, g.s_after, g.d_after))

    def reviews_since(self, since: datetime) -> list[ReviewLog]:
        with self.lock:
            rows = self.db.execute("SELECT * FROM reviews WHERE reviewed_at >= ? ORDER BY reviewed_at",
                                   (_ts(since),)).fetchall()
        return [self._review(r) for r in rows]

    def all_reviews(self) -> list[ReviewLog]:
        with self.lock:
            rows = self.db.execute("SELECT * FROM reviews ORDER BY id").fetchall()
        return [self._review(r) for r in rows]

    @staticmethod
    def _review(r: sqlite3.Row) -> ReviewLog:
        return ReviewLog(word=r["word"], item_id=r["item_id"], grade=r["grade"], reviewed_at=_dt(r["reviewed_at"]),
                         elapsed_days=r["elapsed_days"], retrievability=r["r"], s_before=r["s_before"],
                         d_before=r["d_before"], s_after=r["s_after"], d_after=r["d_after"])

    # items
    def save_item(self, item: PracticeItem) -> None:
        with self.lock, self.db:
            self.db.execute("INSERT OR REPLACE INTO items (id,json,created_at,graded) VALUES (?,?,?,0)",
                            (item.id, item.model_dump_json(), datetime.utcnow().isoformat()))

    def get_item(self, item_id: str) -> Optional[tuple[PracticeItem, bool]]:
        with self.lock:
            r = self.db.execute("SELECT json, graded FROM items WHERE id=?", (item_id,)).fetchone()
        return (PracticeItem.model_validate_json(r["json"]), bool(r["graded"])) if r else None

    def mark_graded(self, item_id: str) -> None:
        with self.lock, self.db:
            self.db.execute("UPDATE items SET graded=1 WHERE id=?", (item_id,))

    def recent_items(self, n: int) -> list[PracticeItem]:
        with self.lock:
            rows = self.db.execute("SELECT json FROM items ORDER BY created_at DESC, rowid DESC LIMIT ?",
                                   (n,)).fetchall()
        return [PracticeItem.model_validate_json(r["json"]) for r in rows]

    def all_items(self) -> list[tuple[PracticeItem, bool]]:
        with self.lock:
            rows = self.db.execute("SELECT json, graded FROM items ORDER BY created_at, rowid").fetchall()
        return [(PracticeItem.model_validate_json(r["json"]), bool(r["graded"])) for r in rows]

    # settings
    def get_settings(self) -> StudySettings:
        with self.lock:
            rows = self.db.execute("SELECT key, value FROM settings").fetchall()
        return StudySettings(**{r["key"]: json.loads(r["value"]) for r in rows})

    def save_settings(self, s: StudySettings) -> StudySettings:
        with self.lock, self.db:
            for k, v in s.model_dump().items():
                self.db.execute("INSERT OR REPLACE INTO settings VALUES (?,?)", (k, json.dumps(v)))
        return s


class MemoryStore:
    """In-memory implementation of every store protocol, for tests."""

    def __init__(self):
        self.cards: dict[str, Card] = {}
        self.reviews: list[ReviewLog] = []
        self.items: dict[str, list] = {}      # id -> [item, graded]
        self.order: list[str] = []
        self.settings = StudySettings()

    def all_cards(self): return list(self.cards.values())
    def get_card(self, word): return self.cards.get(word)
    def save_card(self, card): self.cards[card.word] = card
    def add_review(self, log): self.reviews.append(log)
    def reviews_since(self, since): return [r for r in self.reviews if r.reviewed_at >= since]
    def all_reviews(self): return list(self.reviews)

    def save_item(self, item):
        self.items[item.id] = [item, False]
        self.order.append(item.id)

    def get_item(self, item_id):
        v = self.items.get(item_id)
        return (v[0], v[1]) if v else None

    def mark_graded(self, item_id): self.items[item_id][1] = True
    def recent_items(self, n): return [self.items[i][0] for i in reversed(self.order[-n:])]
    def all_items(self): return [(self.items[i][0], self.items[i][1]) for i in self.order]
    def get_settings(self): return self.settings

    def save_settings(self, s):
        self.settings = s
        return s
