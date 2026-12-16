from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, File, Form, UploadFile

from app.deps import AppSettings, AuthToken, DbSession
from app.jobs import service as job_service
from app.schemas.jobs import (
    JobCreateResponse,
    JobDeleteResponse,
    JobResultResponse,
    JobStatusResponse,
)

router = APIRouter(prefix="/jobs", tags=["jobs"])


@router.post("", response_model=JobCreateResponse, status_code=201)
async def create_job(
    session: DbSession,
    settings: AppSettings,
    _: AuthToken,
    file: UploadFile = File(..., description="Meeting audio file"),
    language: str = Form(default="zh"),
    speaker_count_hint: Optional[int] = Form(default=None),
    meeting_id: Optional[str] = Form(default=None),
) -> JobCreateResponse:
    return await job_service.create_job(
        session,
        settings,
        upload=file,
        language=language,
        speaker_count_hint=speaker_count_hint,
        meeting_id=meeting_id,
    )


@router.get("/{job_id}", response_model=JobStatusResponse)
async def get_job(
    job_id: str,
    session: DbSession,
    _: AuthToken,
) -> JobStatusResponse:
    return await job_service.get_job_status(session, job_id)


@router.get("/{job_id}/result", response_model=JobResultResponse)
async def get_job_result(
    job_id: str,
    session: DbSession,
    _: AuthToken,
) -> JobResultResponse:
    return await job_service.get_job_result(session, job_id)


@router.delete("/{job_id}", response_model=JobDeleteResponse)
async def delete_job(
    job_id: str,
    session: DbSession,
    settings: AppSettings,
    _: AuthToken,
) -> JobDeleteResponse:
    return await job_service.delete_job(session, settings, job_id)
