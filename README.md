# Hanzi Practice

An iPad app for practicing handwritten Chinese. Tap **Generate** to see an English sentence. Write the Chinese by hand on the page, then tap **Submit** to reveal the correct sentence.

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
- **Simulator:** pick an iPad simulator and press Run. It talks to `localhost:8000`.
- **Real iPad:** connect the iPad, select it as the run destination, and press Run. Signing uses team `39GDW5HDU4` (set in `ios/project.yml`).
  - The first time, enable Developer Mode on the iPad (Settings → Privacy & Security). Then tap **Allow** when the app asks about the local network.
  - The app talks to `http://192.168.1.188:8000`. If your Mac's IP changes, edit `ios/HanziPractice/Config/AppConfig.swift`. You can also launch with `-backendURL http://<ip>:8000`.
  - If the macOS firewall is on, allow incoming connections for Python when it asks.
- **No backend:** add the launch argument `-mockAPI` (Scheme → Run → Arguments) to use canned sentences instead.

## Tests
```bash
cd backend && .venv/bin/python -m pytest                       # API + generator, fake LLM
cd ios && xcodebuild test -project HanziPractice.xcodeproj -scheme HanziPractice \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M4)'   # unit + UI smoke test (mock API)
```
Live end-to-end UI test: see `ios/HanziPracticeUITests/LiveBackendUITests.swift`.

## API (v1)
| Method | Path | Response |
|---|---|---|
| GET | `/sentence` | `{"id", "english", "chinese", "target_words": [...], "meta": {...}}` |
| GET / PUT | `/words` | `{"words": ["学校", "喜欢"]}` |
| GET | `/health` | `{"ok": true}` |

Errors return `{"detail": "..."}`, and the app shows that message. An empty word list returns **409**, and an LLM failure returns **503**.

## Where to change what
Each piece sits behind a small interface. Swaps are wired in one place per side: `backend/app/container.py` and `ios/HanziPractice/App/AppContainer.swift`.

| Change | File |
|---|---|
| Prompt wording | `backend/app/prompts/system.md`, `generate.md` (`$words`, `$script`) |
| Model, temperature, Simplified/Traditional, retries | `backend/config.json` |
| Another LLM provider (e.g. hosted Qwen) | new class in `backend/app/llm/` implementing `LLMClient` + `build_llm` in `container.py` |
| Which words get practiced (FSRS, review history) | new `TermSelector` in `backend/app/selector.py` |
| What counts as a valid sentence | `LLMSentenceGenerator._validate` in `backend/app/generator.py` |
| Where the word list is stored | new `WordStore` in `backend/app/store.py` |
| API contract | `backend/app/models.py` ⇄ `ios/HanziPractice/Models/` (keep in sync; put experiments in `meta` first) |
| What Submit does (upload drawing, grading, FSRS) | new `SubmissionHandler` in `ios/HanziPractice/Session/SubmissionHandler.swift`, wire it in `AppContainer` |
| Grade buttons / new practice phases | `PracticeSession.Phase` + `UI/PromptCard.swift` |
| Writing tools (highlighter, colors, eraser mode) | `ios/HanziPractice/Canvas/DrawingTool.swift` |
| New backend calls | `Services/PracticeAPI.swift` (protocol) + `HTTPPracticeAPI.swift` + `MockPracticeAPI.swift` |
| More session settings | `UI/SessionSettingsView.swift` (+ a model like `Session/WordListEditor.swift`) |
| Backend address | `ios/HanziPractice/Config/AppConfig.swift` |
