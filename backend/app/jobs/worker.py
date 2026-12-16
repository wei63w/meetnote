from __future__ import annotations

import asyncio
import json
import logging
from pathlib import Path

from sqlalchemy import select

from app.config import get_settings
from app.jobs.queue import get_queue
from app.models.db import SessionLocal
from app.models.job import Job, JobStage, JobStatus
from app.pipeline.audio import AudioDecodeError
from app.pipeline.factory import get_asr_runner

logger = logging.getLogger(__name__)


async def process_job(job_id: str) -> None:
    settings = get_settings()
    runner = get_asr_runner()

    async with SessionLocal() as session:
        job = await session.get(Job, job_id)
        if job is None:
            logger.warning("Job %s not found, skipping", job_id)
            return

        job.status = JobStatus.running
        job.stage = JobStage.transcribing
        job.error_code = None
        job.error_message = None
        await session.commit()

        audio_path = Path(job.audio_path) if job.audio_path else None
        language = job.language
        speaker_hint = job.speaker_count_hint

    try:
        if audio_path is None or not audio_path.exists():
            raise FileNotFoundError("Uploaded audio file is missing")

        result = await runner.run(
            audio_path,
            language=language,
            speaker_count_hint=speaker_hint,
        )

        payload = {
            "speakers": [
                {
                    "id": s.id,
                    "label": s.label,
                    "display_name": s.display_name,
                    "color": s.color,
                }
                for s in result.speakers
            ],
            "segments": [
                {
                    "id": seg.id,
                    "speaker_id": seg.speaker_id,
                    "start_ms": seg.start_ms,
                    "end_ms": seg.end_ms,
                    "text": seg.text,
                }
                for seg in result.segments
            ],
        }

        async with SessionLocal() as session:
            job = await session.get(Job, job_id)
            if job is None:
                return
            job.stage = JobStage.postprocessing
            await session.commit()

            job.status = JobStatus.succeeded
            job.stage = JobStage.done
            job.result_json = json.dumps(payload, ensure_ascii=False)
            meeting_id = job.meeting_id
            await session.commit()

            if meeting_id:
                from app.schemas.meetings import SegmentPayload, SpeakerPayload
                from app.storage import meetings as meeting_store

                await meeting_store.apply_analysis_result(
                    session,
                    meeting_id,
                    speakers=[
                        SpeakerPayload(**item) for item in payload["speakers"]
                    ],
                    segments=[
                        SegmentPayload(**item) for item in payload["segments"]
                    ],
                )

        logger.info("Job %s succeeded", job_id)
    except Exception as exc:  # noqa: BLE001 — surface any pipeline failure to client
        logger.exception("Job %s failed", job_id)
        message = str(exc)
        error_code = "PIPELINE_FAILED"
        if isinstance(exc, FileNotFoundError):
            error_code = "AUDIO_MISSING"
        elif isinstance(exc, AudioDecodeError) or message.startswith(
            "AUDIO_DECODE_FAILED"
        ):
            error_code = "AUDIO_DECODE_FAILED"
        elif message.startswith("MODEL_LOAD_FAILED"):
            error_code = "MODEL_LOAD_FAILED"
        elif message.startswith("OUT_OF_MEMORY") or "out of memory" in message.lower():
            error_code = "OUT_OF_MEMORY"
        elif isinstance(exc, NotImplementedError):
            error_code = "ENGINE_NOT_READY"

        async with SessionLocal() as session:
            job = await session.get(Job, job_id)
            if job is None:
                return
            job.status = JobStatus.failed
            job.stage = JobStage.failed
            job.error_code = error_code
            # Do not log/store transcript body; message is operational only.
            job.error_message = str(exc)[:500]
            await session.commit()


async def worker_loop(stop_event: asyncio.Event) -> None:
    queue = get_queue()
    logger.info("Job worker started (engine=%s)", get_settings().asr_engine)
    while not stop_event.is_set():
        try:
            job_id = await asyncio.wait_for(queue.get(), timeout=0.5)
        except asyncio.TimeoutError:
            continue
        try:
            await process_job(job_id)
        finally:
            queue.task_done()


async def recover_queued_jobs() -> None:
    """Re-enqueue jobs left in queued/running after process restart."""
    async with SessionLocal() as session:
        result = await session.execute(
            select(Job).where(
                Job.status.in_([JobStatus.queued, JobStatus.running])
            )
        )
        jobs = list(result.scalars().all())
        for job in jobs:
            if job.status == JobStatus.running:
                job.status = JobStatus.queued
                job.stage = JobStage.queued
            await get_queue().put(job.id)
        await session.commit()
        if jobs:
            logger.info("Re-queued %d unfinished job(s)", len(jobs))
