from __future__ import annotations

from typing import Optional

from pydantic import BaseModel


class HealthResponse(BaseModel):
    status: str
    version: str
    asr_engine: str
    device: str
    model_ready: bool
    detail: Optional[str] = None
