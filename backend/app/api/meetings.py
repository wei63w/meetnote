from __future__ import annotations

from typing import Optional

from pydantic import BaseModel, Field
from fastapi import APIRouter, File, Form, HTTPException, UploadFile, status
from fastapi.responses import FileResponse

from app.deps import AppSettings, AuthToken, DbSession
from app.jobs import service as job_service
from app.schemas.jobs import JobCreateResponse
from app.schemas.meetings import (
    MeetingListResponse,
    MeetingPatchRequest,
    MeetingPayload,
    SummaryPayload,
)
from app.storage import meetings as meeting_store


class MeetingAnalyzeRequest(BaseModel):
    language: str = Field(default="zh")
    speaker_count_hint: Optional[int] = None

router = APIRouter(prefix="/meetings", tags=["meetings"])


@router.get("", response_model=MeetingListResponse)
async def list_meetings(session: DbSession, _: AuthToken) -> MeetingListResponse:
    items = await meeting_store.list_meetings(session)
    return MeetingListResponse(meetings=items)


@router.post("", response_model=MeetingPayload, status_code=201)
async def create_meeting(
    session: DbSession,
    settings: AppSettings,
    _: AuthToken,
    file: UploadFile = File(...),
    title: Optional[str] = Form(default=None),
    language: str = Form(default="zh"),
) -> MeetingPayload:
    return await meeting_store.create_meeting_from_upload(
        session,
        settings,
        upload=file,
        title=title,
        language=language,
    )


@router.get("/{meeting_id}", response_model=MeetingPayload)
async def get_meeting(
    meeting_id: str,
    session: DbSession,
    _: AuthToken,
) -> MeetingPayload:
    meeting = await meeting_store.get_meeting(session, meeting_id)
    if meeting is None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    return meeting


@router.patch("/{meeting_id}", response_model=MeetingPayload)
async def patch_meeting(
    meeting_id: str,
    body: MeetingPatchRequest,
    session: DbSession,
    _: AuthToken,
) -> MeetingPayload:
    meeting = await meeting_store.patch_meeting(session, meeting_id, body)
    if meeting is None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    return meeting


@router.delete("/{meeting_id}", status_code=204)
async def delete_meeting(
    meeting_id: str,
    session: DbSession,
    _: AuthToken,
) -> None:
    ok = await meeting_store.soft_delete_meeting(session, meeting_id)
    if not ok:
        raise HTTPException(status_code=404, detail="Meeting not found")


@router.put("/{meeting_id}/summary", response_model=MeetingPayload)
async def put_summary(
    meeting_id: str,
    body: SummaryPayload,
    session: DbSession,
    _: AuthToken,
) -> MeetingPayload:
    meeting = await meeting_store.save_summary(session, meeting_id, body)
    if meeting is None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    return meeting


@router.put("/{meeting_id}/audio", response_model=MeetingPayload)
async def put_audio(
    meeting_id: str,
    session: DbSession,
    settings: AppSettings,
    _: AuthToken,
    file: UploadFile = File(...),
) -> MeetingPayload:
    meeting = await meeting_store.save_meeting_audio(
        session, settings, meeting_id, file
    )
    if meeting is None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    return meeting


@router.post(
    "/{meeting_id}/analyze",
    response_model=JobCreateResponse,
    status_code=201,
)
async def analyze_meeting(
    meeting_id: str,
    session: DbSession,
    _: AuthToken,
    body: Optional[MeetingAnalyzeRequest] = None,
) -> JobCreateResponse:
    """Queue ASR for a meeting that already has audio stored on the server."""
    entity = await meeting_store.get_meeting_entity(session, meeting_id)
    if entity is None or entity.deleted_at is not None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    path = meeting_store.resolve_audio_path(entity)
    if path is None:
        raise HTTPException(status_code=404, detail="Audio not found")
    req = body or MeetingAnalyzeRequest()
    entity.status = "processing"
    await session.commit()
    return await job_service.create_job_from_audio_path(
        session,
        audio_path=path,
        language=req.language,
        speaker_count_hint=req.speaker_count_hint,
        meeting_id=meeting_id,
        original_filename=path.name,
    )


@router.get("/{meeting_id}/audio")
async def get_audio(
    meeting_id: str,
    session: DbSession,
    _: AuthToken,
) -> FileResponse:
    entity = await meeting_store.get_meeting_entity(session, meeting_id)
    if entity is None or entity.deleted_at is not None:
        raise HTTPException(status_code=404, detail="Meeting not found")
    path = meeting_store.resolve_audio_path(entity)
    if path is None:
        raise HTTPException(status_code=404, detail="Audio not found")
    media = "audio/mp4" if path.suffix.lower() in {".m4a", ".mp4", ".aac"} else "audio/wav"
    if path.suffix.lower() == ".mp3":
        media = "audio/mpeg"
    return FileResponse(path, media_type=media, filename=path.name)
