from __future__ import annotations

from functools import lru_cache

from app.config import get_settings
from app.pipeline.base import AsrRunner
from app.pipeline.mock_runner import MockAsrRunner


@lru_cache
def get_asr_runner() -> AsrRunner:
    engine = get_settings().asr_engine.lower().strip()
    if engine == "mock":
        return MockAsrRunner()
    if engine == "funasr":
        from app.pipeline.funasr_runner import FunAsrRunner

        return FunAsrRunner()
    raise ValueError(f"Unknown ASR engine: {engine}")


async def warmup_asr_runner() -> None:
    """Load heavy models at startup when FunASR is selected."""
    runner = get_asr_runner()
    ensure = getattr(runner, "ensure_loaded", None)
    if callable(ensure):
        await ensure()
