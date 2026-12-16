from __future__ import annotations

from datetime import datetime
from typing import List, Literal, Optional

from pydantic import BaseModel, Field


class SpeakerOut(BaseModel):
    id: str
    label: str
    display_name: Optional[str] = None
    color: Optional[str] = None


class SegmentOut(BaseModel):
    id: str
    speaker_id: str
    start_ms: int
    end_ms: int
    text: str


class JobCreateResponse(BaseModel):
    job_id: str
    status: Literal["queued", "running", "succeeded", "failed"]
    stage: str


class JobStatusResponse(BaseModel):
    job_id: str
    status: Literal["queued", "running", "succeeded", "failed"]
    stage: str
    language: str
    speaker_count_hint: Optional[int] = None
    error_code: Optional[str] = None
    error_message: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class JobResultResponse(BaseModel):
    job_id: str
    status: Literal["succeeded"]
    speakers: List[SpeakerOut]
    segments: List[SegmentOut]


class JobDeleteResponse(BaseModel):
    job_id: str
    deleted: bool = True


class ErrorResponse(BaseModel):
    detail: str
    error_code: Optional[str] = Field(default=None)
