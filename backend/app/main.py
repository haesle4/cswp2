"""HTTP routes. Thin: every route delegates to PracticeService.

Run (from backend/):  .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
Docs:                 http://localhost:8000/docs
"""
import logging

from fastapi import Depends, FastAPI, HTTPException

from .container import build_service
from .errors import AlreadyGradedError, GenerationError, NotFoundError
from .models import DailyStats, NextResponse, Progress, ProgressExport, ReviewRequest, ReviewResponse, StudySettings
from .service import PracticeService

logging.basicConfig(level=logging.INFO)

app = FastAPI(title="Hanzi Practice backend", version="0.2.0")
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


@app.get("/next", response_model=NextResponse)
def next_item(extra: bool = False, service: PracticeService = Depends(get_service)) -> NextResponse:
    """Next practice sentence, or item=null when today's plan is done (pass extra=true for more)."""
    try:
        return service.next(extra=extra)
    except GenerationError as e:
        raise HTTPException(status_code=503, detail=str(e))


@app.post("/reviews", response_model=ReviewResponse)
def post_review(body: ReviewRequest, service: PracticeService = Depends(get_service)) -> ReviewResponse:
    try:
        return service.review(body.item_id, body.grade)
    except NotFoundError as e:
        raise HTTPException(status_code=404, detail=str(e))
    except AlreadyGradedError as e:
        raise HTTPException(status_code=409, detail=str(e))


@app.get("/today", response_model=DailyStats)
def get_today(service: PracticeService = Depends(get_service)) -> DailyStats:
    return service.today()


@app.get("/progress", response_model=Progress)
def get_progress(service: PracticeService = Depends(get_service)) -> Progress:
    """Per HSK level: words started and words well learned."""
    return service.progress()


@app.get("/settings", response_model=StudySettings)
def get_settings(service: PracticeService = Depends(get_service)) -> StudySettings:
    return service.get_settings()


@app.put("/settings", response_model=StudySettings)
def put_settings(body: StudySettings, service: PracticeService = Depends(get_service)) -> StudySettings:
    return service.save_settings(body)


@app.get("/export", response_model=ProgressExport)
def export_progress(service: PracticeService = Depends(get_service)) -> ProgressExport:
    """All study progress: settings, cards (FSRS state), every review, every generated item."""
    return service.export()
