from __future__ import annotations

from fastapi import APIRouter

from app.config import get_settings
from app.pipeline.factory import get_asr_runner
from app.schemas.health import HealthResponse

router = APIRouter(tags=["health"])


@router.get("/health", response_model=HealthResponse)
async def health() -> HealthResponse:
    settings = get_settings()
    runner = get_asr_runner()
    detail = getattr(runner, "load_error", None)
    return HealthResponse(
        status="ok" if runner.ready or runner.name == "mock" else "degraded",
        version=settings.app_version,
        asr_engine=runner.name,
        device=settings.device,
        model_ready=runner.ready,
        detail=detail,
    )
