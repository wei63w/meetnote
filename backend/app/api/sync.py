from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter

from app.deps import AuthToken, DbSession
from app.schemas.meetings import SyncRequest, SyncResponse
from app.storage import meetings as meeting_store

router = APIRouter(tags=["sync"])


@router.post("/sync", response_model=SyncResponse)
async def sync_meetings(
    body: SyncRequest,
    session: DbSession,
    _: AuthToken,
) -> SyncResponse:
    accepted: list[str] = []
    conflicts = []

    for item in body.push:
        payload, conflict = await meeting_store.upsert_meeting_snapshot(
            session, item, force=False
        )
        if conflict is not None:
            conflicts.append(conflict)
        elif payload is not None:
            accepted.append(payload.id)

    meetings = await meeting_store.list_meetings(
        session,
        include_deleted=True,
        updated_after=body.pull_since,
    )
    return SyncResponse(
        accepted=accepted,
        conflicts=conflicts,
        meetings=meetings,
        server_time=datetime.now(timezone.utc),
    )
