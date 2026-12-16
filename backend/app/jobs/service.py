from __future__ import annotations

import json
import uuid
from pathlib import Path
from typing import Optional

from fastapi import HTTPException, UploadFile, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import Settings
from app.jobs.queue import enqueue
from app.models.job import Job, JobStage, JobStatus
from app.schemas.jobs import (
    JobCreateResponse,
    JobDeleteResponse,
    JobResultResponse,
    JobStatusResponse,
    SegmentOut,
    SpeakerOut,
)
from app.storage.files import delete_job_files, save_upload


async def create_job(
    session: AsyncSession,
    settings: Settings,
    *,
    upload: UploadFile,
    language: str = "zh",
    speaker_count_hint: Optional[int] = None,
    meeting_id: Optional[str] = None,
) -> JobCreateResponse:
    job_id = str(uuid.uuid4())
    _, audio_path = await save_upload(upload, settings, job_id=job_id)

    job = Job(
        id=job_id,
        meeting_id=meeting_id,
        status=JobStatus.queued,
        stage=JobStage.uploading,
        language=language or "zh",
        speaker_count_hint=speaker_count_hint,
        audio_path=str(audio_path),
        original_filename=upload.filename,
        content_type=upload.content_type,
    )
    session.add(job)
    await session.commit()
    await session.refresh(job)

    job.stage = JobStage.queued
    await session.commit()
    await enqueue(job.id)

    return JobCreateResponse(
        job_id=job.id,
        status=job.status.value,
        stage=job.stage.value,
    )


async def create_job_from_audio_path(
    session: AsyncSession,
    *,
    audio_path: Path,
    language: str = "zh",
    speaker_count_hint: Optional[int] = None,
    meeting_id: Optional[str] = None,
    original_filename: Optional[str] = None,
) -> JobCreateResponse:
    """Queue a job that reuses an already-stored audio file (web / analyze)."""
    if not audio_path.exists():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Meeting audio not found",
        )

    job_id = str(uuid.uuid4())
    job = Job(
        id=job_id,
        meeting_id=meeting_id,
        status=JobStatus.queued,
        stage=JobStage.queued,
        language=language or "zh",
        speaker_count_hint=speaker_count_hint,
        audio_path=str(audio_path),
        original_filename=original_filename or audio_path.name,
        content_type=None,
    )
    session.add(job)
    await session.commit()
    await session.refresh(job)
    await enqueue(job.id)

    return JobCreateResponse(
        job_id=job.id,
        status=job.status.value,
        stage=job.stage.value,
    )


async def get_job_status(session: AsyncSession, job_id: str) -> JobStatusResponse:
    job = await _get_or_404(session, job_id)
    return JobStatusResponse(
        job_id=job.id,
        status=job.status.value,
        stage=job.stage.value,
        language=job.language,
        speaker_count_hint=job.speaker_count_hint,
        error_code=job.error_code,
        error_message=job.error_message,
        created_at=job.created_at,
        updated_at=job.updated_at,
    )


async def get_job_result(session: AsyncSession, job_id: str) -> JobResultResponse:
    job = await _get_or_404(session, job_id)
    if job.status != JobStatus.succeeded or not job.result_json:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Job result not ready (status={job.status.value})",
        )

    payload = json.loads(job.result_json)
    return JobResultResponse(
        job_id=job.id,
        status="succeeded",
        speakers=[SpeakerOut(**s) for s in payload.get("speakers", [])],
        segments=[SegmentOut(**s) for s in payload.get("segments", [])],
    )


async def delete_job(
    session: AsyncSession,
    settings: Settings,
    job_id: str,
) -> JobDeleteResponse:
    job = await _get_or_404(session, job_id)
    delete_job_files(job.id, settings)
    if job.audio_path:
        path = Path(job.audio_path)
        if path.exists():
            path.unlink(missing_ok=True)
    await session.delete(job)
    await session.commit()
    return JobDeleteResponse(job_id=job_id, deleted=True)


async def _get_or_404(session: AsyncSession, job_id: str) -> Job:
    job = await session.get(Job, job_id)
    if job is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Job not found",
        )
    return job
