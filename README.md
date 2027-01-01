# Hanzi Practice

An iPad app for practicing handwritten Chinese. Tap **Generate** to see an English sentence. Write the Chinese by hand on the page, then tap **Submit** to reveal the correct sentence. Grade yourself (Again / Hard / Good / Easy): FSRS schedules the word's next review and the next question appears below the answer. Once today's plan is done, questions keep coming as extra practice: the words you're most likely to forget, with a new word after every 3 reviews (`srs.extra_reviews_per_new` in `config.json`). The counter at the bottom right shows today's plan while it runs, then a tracker: today's reviews and new words, and the all-time totals.

The page is a notebook, laid out like a worksheet: each question is numbered in black, you write under it in blue, the red answer appears just below your writing with its pinyin under it (written word by word, e.g. "Wǒ xǐhuan lǎoshī."), and the next question goes below that. The backend makes the pinyin with [pypinyin](https://github.com/mozillazh/python-pinyin): words are found in the HSK list, which gives dictionary tones (xǐhuan, nǎr), and pypinyin reads the remaining characters (`backend/app/pinyin.py`). If you update an older backend, run `.venv/bin/pip install -r requirements.txt`. A new page starts when the page is full or a new study day begins (4 am). Swipe with **two fingers** (or use ‹ › at the top) to flip back through every page. One finger and the Pencil always write, on any page. The notebook is saved on the iPad (`Documents/Notebook`).

**Your data.** Everything is kept on the iPad: the notebook in `Documents/Notebook`, and after every grade a copy of your study progress from the Mac (settings, FSRS cards, every review, every sentence) in `Documents/Progress/progress.json`. Both are visible in the Files app under *On My iPad › Hanzi Practice*. **Session → Export backup…** makes one JSON file with all of it (handwriting included) for Files, AirDrop or email. It uses fresh progress from the Mac when it answers, otherwise the copy on the iPad. There is no import yet.

Each day's plan is the words FSRS says are due, plus a set number of new **HSK 3.0** words (levels 1–4, 3,181 words, most common first). Sentences only use characters from words you've already started, plus the word being tested. If you set **Start at HSK level** above 1, every word from the earlier levels counts as known too: sentences can use them, but they're never scheduled for review. This follows the current setting, so lowering the level takes those words away again. A sentence that breaks a rule (unknown characters, missing word, wrong language, or no sentence at all) is sent back to Qwen with the reason, up to 3 retries; after that the prompt is the word itself. Until you've seen 100 words (`min_known_words` in `config.json`), every prompt is the word itself (its English meaning), without asking Qwen. Words in the levels below your start level count as seen, so starting at HSK 2 or above gives sentences from the first card. (`sentences_from_level` can also hold sentences back until a given HSK level; it's set to 1, so it's off.)

```
iPad app (SwiftUI + PencilKit)  ──HTTP/JSON──▶  backend/ (FastAPI on your Mac)  ──▶  Ollama (qwen2.5)
```

## Run it

**1. Backend (on the Mac)**
```bash
cd backend
~/.pyenv/versions/3.11.6/bin/python -m venv .venv      # first time only (needs Python 3.10+)
.venv/bin/pip install -r requirements.txt               # first time only
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
```
Ollama must be running with the model pulled (`ollama pull qwen2.5`). API docs: http://localhost:8000/docs

**2. iPad app**
```bash
cd ios
xcodegen generate            # after adding/removing Swift files
open HanziPractice.xcodeproj
```
- **Simulator:** pick an iPad simulator and press Run. It talks to `127.0.0.1:8000`.
- **Real iPad:** connect the iPad, select it as the run destination, and press Run. Signing uses team `39GDW5HDU4` (set in `ios/project.yml`).
  - The first time, enable Developer Mode on the iPad (Settings → Privacy & Security). Then tap **Allow** when the app asks about the local network.
  - The app finds the Mac by name: `http://Keanes-MacBook-Pro-2.local:8000`, which keeps working when the Mac's IP changes. The iPad and Mac must be on the same Wi-Fi. To use another address, type it in **Session → Mac address** and tap Check (saved on the iPad; e.g. `192.168.4.24` or `other-mac.local`). The default lives in `ios/HanziPractice/Config/AppConfig.swift`.
  - If the macOS firewall is on, allow incoming connections for Python when it asks.
- **No backend:** add the launch argument `-mockAPI` (Scheme → Run → Arguments) to use canned sentences instead.

## Tests
```bash
cd backend && .venv/bin/python -m pytest                       # API + generator, fake LLM
cd ios && xcodebuild test -project HanziPractice.xcodeproj -scheme HanziPractice \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M4)'   # unit + UI smoke test (mock API)
```
Live end-to-end UI test: see `ios/HanziPracticeUITests/LiveBackendUITests.swift`.

## API
| Method | Path | Body → Response |
|---|---|---|
| GET | `/next?extra=false` | → `{item, today}`. `item` is null when today's plan is finished; `extra=true` carries on with extra practice instead (the app always asks this way, so practice never stops at the daily goal) |
| POST | `/reviews` | `{item_id, grade: 1-4}` → `{cards: [{word, due, interval_days, stability, difficulty}], today}` |
| GET | `/today` | → `{done, total, due_remaining, new_remaining, new_per_day, level_reached, introduced, vocab_total, finished}` |
| GET / PUT | `/settings` | `{new_per_day, start_level}` |
| GET | `/export` | → `{format, version, exported_at, settings, today, cards, reviews, items}`: all study progress, for backups |
| GET | `/health` | `{"ok": true}` |

`item` = `{id, english, chinese, target_words, targets: [{word, pinyin, meaning, level, is_new}], grade_intervals: {"1": days, ...}, meta}`.
Errors return `{"detail": "..."}`, and the app shows that message: unknown item **404**, already graded **409**, LLM unreachable **503**.
Data lives in `backend/data/practice.db` (SQLite: cards, review log, generated items, settings). Delete it to start over.

## Where to change what
Each piece sits behind a small interface. Swaps are wired in one place per side: `backend/app/container.py` and `ios/HanziPractice/App/AppContainer.swift`.

| Change | File |
|---|---|
| Prompt wording | `backend/app/prompts/system.md`, `generate.md` (`$word`, `$known`, `$pattern_line`, ...) |
| Grammar patterns, topics, sentence types, subjects | `backend/app/variation/grammar_patterns.json`, `dimensions.json` (data only) |
| How variety is chosen | `backend/app/variation/picker.py` |
| Model, retries (`max_retries` = retries after the first try), context size, min known words before sentences | `backend/config.json` |
| FSRS weights, desired retention, day rollover hour | `backend/config.json` → `srs` |
| FSRS formulas / scheduling | `backend/app/srs/fsrs.py`, `scheduler.py` |
| Which word comes next, daily counts | `backend/app/srs/planner.py` |
| Seen-characters rule | `backend/app/srs/known.py` + `LLMSentenceGenerator.validate` in `generator.py` |
| Word list (HSK data) | `backend/scripts/import_hsk.py` → `backend/app/vocab/hsk30_1-4.json` |
| Another LLM provider (e.g. hosted Qwen) | new class in `backend/app/llm/` implementing `LLMClient` + `build_llm` in `container.py` |
| Storage | `backend/app/store.py` (protocols + `SqliteStore`) |
| API contract | `backend/app/models.py` ⇄ `ios/HanziPractice/Models/` (keep in sync; put experiments in `meta` first) |
| What Submit does (upload drawing, grading, FSRS) | new `SubmissionHandler` in `ios/HanziPractice/Session/SubmissionHandler.swift`, wire it in `AppContainer` |
| New practice phases | `PracticeSession.Phase` / `Activity` + `UI/AssignmentPage.swift` |
| Spacing on a page, when a page is full | `PageLayout` in `Notebook/NotebookPage.swift`; `Notebook.nextSlot` in `Notebook/Notebook.swift` |
| How a page looks | `UI/AssignmentPage.swift` |
| Where the notebook is saved (iCloud, server...) | new `NotebookStore` in `Notebook/NotebookStore.swift`, wire it in `AppContainer` |
| Page turning (gesture, animation) | `Notebook/PageSwipe.swift`, `Notebook/PageNavigator.swift`, `UI/NotebookView.swift` |
| Writing tools (highlighter, colors, eraser mode) | `ios/HanziPractice/Canvas/DrawingTool.swift` |
| New backend calls | `Services/PracticeAPI.swift` (protocol) + `HTTPPracticeAPI.swift` + `MockPracticeAPI.swift` |
| Grade buttons | `UI/GradeButtons.swift`, shown by `UI/BottomActionBar.swift` |
| Loading spinner / error / blank next page | `UI/AssignmentPage.swift` (`PendingLine`, `BlankPage`) |
| Today counter | `UI/BottomActionBar.swift` (`TodayProgressView`) |
| More session settings | `UI/SessionSettingsView.swift` + `Session/StudySettingsEditor.swift` |
| Backend address | `ios/HanziPractice/Config/AppConfig.swift` |
| Backup contents, progress copy | `ios/HanziPractice/Backup/DataBackup.swift`; backend side `PracticeService.export` (`GET /export`) |

## Credits
HSK 3.0 word lists from [complete-hsk-vocabulary](https://github.com/drkameleon/complete-hsk-vocabulary) (MIT); definitions from CC-CEDICT. See `backend/app/vocab/LICENSE-hsk-vocabulary.txt`.
