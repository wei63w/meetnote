from __future__ import annotations

import json
import shutil
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import List, Optional

from fastapi import UploadFile
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.config import Settings
from app.models.meeting import (
    StoredMeeting,
    StoredSegment,
    StoredSpeaker,
    StoredSummary,
)
from app.schemas.meetings import (
    MeetingPayload,
    MeetingPatchRequest,
    SegmentPayload,
    SpeakerPayload,
    SummaryPayload,
    SyncConflict,
    SyncPushMeeting,
)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _ensure_aware(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def meeting_audio_dir(settings: Settings, meeting_id: str) -> Path:
    path = settings.data_dir / "meetings" / meeting_id
    path.mkdir(parents=True, exist_ok=True)
    return path


def to_payload(meeting: StoredMeeting) -> MeetingPayload:
    summary = None
    if meeting.summary is not None:
        summary = SummaryPayload(
            overview=meeting.summary.overview,
            topics=json.loads(meeting.summary.topics_json or "[]"),
            decisions=json.loads(meeting.summary.decisions_json or "[]"),
            action_items=json.loads(meeting.summary.action_items_json or "[]"),
            risks=json.loads(meeting.summary.risks_json or "[]"),
            markdown=meeting.summary.markdown,
            model=meeting.summary.model,
            generated_at=meeting.summary.generated_at,
            updated_at=meeting.summary.updated_at,
        )
    return MeetingPayload(
        id=meeting.id,
        title=meeting.title,
        started_at=meeting.started_at,
        duration_ms=meeting.duration_ms,
        status=meeting.status,
        language=meeting.language,
        version=meeting.version,
        updated_at=meeting.updated_at,
        deleted_at=meeting.deleted_at,
        has_audio=bool(meeting.audio_path),
        speakers=[
            SpeakerPayload(
                id=s.id,
                label=s.label,
                display_name=s.display_name,
                color=s.color,
            )
            for s in sorted(meeting.speakers, key=lambda x: x.label)
        ],
        segments=[
            SegmentPayload(
                id=seg.id,
                speaker_id=seg.speaker_id,
                start_ms=seg.start_ms,
                end_ms=seg.end_ms,
                text=seg.text,
            )
            for seg in sorted(meeting.segments, key=lambda x: x.start_ms)
        ],
        summary=summary,
    )


async def _load_meeting(session: AsyncSession, meeting_id: str) -> Optional[StoredMeeting]:
    result = await session.execute(
        select(StoredMeeting)
        .where(StoredMeeting.id == meeting_id)
        .options(
            selectinload(StoredMeeting.speakers),
            selectinload(StoredMeeting.segments),
            selectinload(StoredMeeting.summary),
        )
    )
    return result.scalar_one_or_none()


async def list_meetings(
    session: AsyncSession,
    *,
    include_deleted: bool = False,
    updated_after: Optional[datetime] = None,
) -> List[MeetingPayload]:
    stmt = select(StoredMeeting).options(
        selectinload(StoredMeeting.speakers),
        selectinload(StoredMeeting.segments),
        selectinload(StoredMeeting.summary),
    )
    if not include_deleted:
        stmt = stmt.where(StoredMeeting.deleted_at.is_(None))
    if updated_after is not None:
        stmt = stmt.where(StoredMeeting.updated_at > _ensure_aware(updated_after))
    stmt = stmt.order_by(StoredMeeting.started_at.desc())
    rows = (await session.execute(stmt)).scalars().all()
    return [to_payload(row) for row in rows]


async def get_meeting(session: AsyncSession, meeting_id: str) -> Optional[MeetingPayload]:
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None or meeting.deleted_at is not None:
        return None
    return to_payload(meeting)


def _replace_children(
    meeting: StoredMeeting,
    *,
    speakers: List[SpeakerPayload],
    segments: List[SegmentPayload],
    summary: Optional[SummaryPayload],
) -> None:
    meeting.speakers.clear()
    meeting.segments.clear()
    for speaker in speakers:
        meeting.speakers.append(
            StoredSpeaker(
                id=speaker.id,
                meeting_id=meeting.id,
                label=speaker.label,
                display_name=speaker.display_name,
                color=speaker.color,
            )
        )
    for segment in segments:
        meeting.segments.append(
            StoredSegment(
                id=segment.id,
                meeting_id=meeting.id,
                speaker_id=segment.speaker_id,
                start_ms=segment.start_ms,
                end_ms=segment.end_ms,
                text=segment.text,
            )
        )
    if summary is None:
        meeting.summary = None
    else:
        meeting.summary = StoredSummary(
            meeting_id=meeting.id,
            overview=summary.overview,
            topics_json=json.dumps(summary.topics, ensure_ascii=False),
            decisions_json=json.dumps(summary.decisions, ensure_ascii=False),
            action_items_json=json.dumps(summary.action_items, ensure_ascii=False),
            risks_json=json.dumps(summary.risks, ensure_ascii=False),
            markdown=summary.markdown,
            model=summary.model,
            generated_at=summary.generated_at,
            updated_at=summary.updated_at or _utcnow(),
        )


async def upsert_meeting_snapshot(
    session: AsyncSession,
    payload: SyncPushMeeting,
    *,
    force: bool = False,
) -> tuple[Optional[MeetingPayload], Optional[SyncConflict]]:
    existing = await _load_meeting(session, payload.id)
    client_updated = _ensure_aware(payload.updated_at)

    if existing is not None and not force:
        server_updated = _ensure_aware(existing.updated_at)
        if existing.version > payload.version or (
            existing.version == payload.version and server_updated > client_updated
        ):
            return None, SyncConflict(
                meeting_id=existing.id,
                client_version=payload.version,
                server_version=existing.version,
                server_updated_at=existing.updated_at,
            )

    if existing is None:
        meeting = StoredMeeting(
            id=payload.id,
            title=payload.title,
            started_at=_ensure_aware(payload.started_at),
            duration_ms=payload.duration_ms,
            status=payload.status,
            language=payload.language,
            version=max(payload.version, 1),
            updated_at=client_updated,
            deleted_at=_ensure_aware(payload.deleted_at)
            if payload.deleted_at
            else None,
            audio_path=None,
        )
        session.add(meeting)
    else:
        meeting = existing
        meeting.title = payload.title
        meeting.started_at = _ensure_aware(payload.started_at)
        meeting.duration_ms = payload.duration_ms
        meeting.status = payload.status
        meeting.language = payload.language
        meeting.version = max(payload.version, meeting.version)
        meeting.updated_at = client_updated
        meeting.deleted_at = (
            _ensure_aware(payload.deleted_at) if payload.deleted_at else None
        )

    _replace_children(
        meeting,
        speakers=payload.speakers,
        segments=payload.segments,
        summary=payload.summary,
    )
    await session.commit()
    refreshed = await _load_meeting(session, payload.id)
    assert refreshed is not None
    return to_payload(refreshed), None


async def patch_meeting(
    session: AsyncSession,
    meeting_id: str,
    patch: MeetingPatchRequest,
) -> Optional[MeetingPayload]:
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None or meeting.deleted_at is not None:
        return None
    if patch.title is not None:
        meeting.title = patch.title
    if patch.status is not None:
        meeting.status = patch.status
    if patch.speakers is not None:
        by_id = {s.id: s for s in meeting.speakers}
        for speaker in patch.speakers:
            current = by_id.get(speaker.id)
            if current is None:
                meeting.speakers.append(
                    StoredSpeaker(
                        id=speaker.id,
                        meeting_id=meeting.id,
                        label=speaker.label,
                        display_name=speaker.display_name,
                        color=speaker.color,
                    )
                )
            else:
                current.label = speaker.label
                current.display_name = speaker.display_name
                current.color = speaker.color
    meeting.version += 1
    meeting.updated_at = _utcnow()
    await session.commit()
    refreshed = await _load_meeting(session, meeting_id)
    assert refreshed is not None
    return to_payload(refreshed)


async def save_summary(
    session: AsyncSession,
    meeting_id: str,
    summary: SummaryPayload,
) -> Optional[MeetingPayload]:
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None or meeting.deleted_at is not None:
        return None
    meeting.summary = StoredSummary(
        meeting_id=meeting.id,
        overview=summary.overview,
        topics_json=json.dumps(summary.topics, ensure_ascii=False),
        decisions_json=json.dumps(summary.decisions, ensure_ascii=False),
        action_items_json=json.dumps(summary.action_items, ensure_ascii=False),
        risks_json=json.dumps(summary.risks, ensure_ascii=False),
        markdown=summary.markdown,
        model=summary.model,
        generated_at=summary.generated_at or _utcnow(),
        updated_at=_utcnow(),
    )
    meeting.version += 1
    meeting.updated_at = _utcnow()
    await session.commit()
    refreshed = await _load_meeting(session, meeting_id)
    assert refreshed is not None
    return to_payload(refreshed)


async def soft_delete_meeting(session: AsyncSession, meeting_id: str) -> bool:
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None:
        return False
    meeting.deleted_at = _utcnow()
    meeting.version += 1
    meeting.updated_at = _utcnow()
    await session.commit()
    return True


async def save_meeting_audio(
    session: AsyncSession,
    settings: Settings,
    meeting_id: str,
    upload: UploadFile,
) -> Optional[MeetingPayload]:
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None or meeting.deleted_at is not None:
        return None

    suffix = Path(upload.filename or "audio.bin").suffix or ".bin"
    dest = meeting_audio_dir(settings, meeting_id) / f"audio{suffix}"
    with dest.open("wb") as out:
        while True:
            chunk = await upload.read(1024 * 1024)
            if not chunk:
                break
            out.write(chunk)

    meeting.audio_path = str(dest)
    meeting.version += 1
    meeting.updated_at = _utcnow()
    await session.commit()
    refreshed = await _load_meeting(session, meeting_id)
    assert refreshed is not None
    return to_payload(refreshed)


async def create_meeting_from_upload(
    session: AsyncSession,
    settings: Settings,
    *,
    upload: UploadFile,
    title: Optional[str] = None,
    language: str = "zh",
) -> MeetingPayload:
    meeting_id = str(uuid.uuid4())
    now = _utcnow()
    suffix = Path(upload.filename or "audio.bin").suffix or ".bin"
    dest = meeting_audio_dir(settings, meeting_id) / f"audio{suffix}"
    with dest.open("wb") as out:
        while True:
            chunk = await upload.read(1024 * 1024)
            if not chunk:
                break
            out.write(chunk)

    meeting = StoredMeeting(
        id=meeting_id,
        title=title or (upload.filename or "导入会议"),
        started_at=now,
        duration_ms=0,
        status="draft",
        language=language or "zh",
        audio_path=str(dest),
        version=1,
        updated_at=now,
    )
    session.add(meeting)
    await session.commit()
    refreshed = await _load_meeting(session, meeting_id)
    assert refreshed is not None
    return to_payload(refreshed)


def resolve_audio_path(meeting: StoredMeeting) -> Optional[Path]:
    if not meeting.audio_path:
        return None
    path = Path(meeting.audio_path)
    return path if path.exists() else None


async def get_meeting_entity(
    session: AsyncSession, meeting_id: str
) -> Optional[StoredMeeting]:
    return await _load_meeting(session, meeting_id)


async def apply_analysis_result(
    session: AsyncSession,
    meeting_id: str,
    *,
    speakers: List[SpeakerPayload],
    segments: List[SegmentPayload],
) -> Optional[MeetingPayload]:
    """Persist ASR output onto a stored meeting (web / linked jobs)."""
    meeting = await _load_meeting(session, meeting_id)
    if meeting is None or meeting.deleted_at is not None:
        return None
    existing_summary = to_payload(meeting).summary
    _replace_children(
        meeting,
        speakers=speakers,
        segments=segments,
        summary=existing_summary,
    )
    meeting.status = "ready"
    meeting.version += 1
    meeting.updated_at = _utcnow()
    await session.commit()
    refreshed = await _load_meeting(session, meeting_id)
    assert refreshed is not None
    return to_payload(refreshed)


def delete_meeting_files(settings: Settings, meeting_id: str) -> None:
    path = settings.data_dir / "meetings" / meeting_id
    if path.exists():
        shutil.rmtree(path, ignore_errors=True)
