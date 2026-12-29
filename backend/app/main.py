"""HTTP routes. Thin: every route delegates to PracticeService.

Run (from backend/):  .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
Docs:                 http://localhost:8000/docs
"""
import logging

from fastapi import Depends, FastAPI, HTTPException

from .container import build_service
from .errors import EmptyWordListError, GenerationError
from .models import PracticeItem, WordList
from .service import PracticeService

logging.basicConfig(level=logging.INFO)

app = FastAPI(title="Hanzi Practice backend", version="0.1.0")
_service: PracticeService | None = None


def get_service() -> PracticeService:
    """Dependency. Tests override this with app.dependency_overrides."""
    global _service
    if _service is None:
        _service = build_service()
    return _service


@app.get("/health")
def health() -> dict:
    return {"ok": True}


@app.get("/sentence", response_model=PracticeItem)
def next_sentence(service: PracticeService = Depends(get_service)) -> PracticeItem:
    try:
        return service.next_item()
    except EmptyWordListError as e:
        raise HTTPException(status_code=409, detail=str(e))
    except GenerationError as e:
        raise HTTPException(status_code=503, detail=str(e))


@app.get("/words", response_model=WordList)
def get_words(service: PracticeService = Depends(get_service)) -> WordList:
    return WordList(words=service.get_words())


@app.put("/words", response_model=WordList)
def put_words(body: WordList, service: PracticeService = Depends(get_service)) -> WordList:
    return WordList(words=service.set_words(body.words))
