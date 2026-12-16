from __future__ import annotations

from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, Field


class SpeakerPayload(BaseModel):
    id: str
    label: str
    display_name: Optional[str] = None
    color: Optional[str] = None


class SegmentPayload(BaseModel):
    id: str
    speaker_id: str
    start_ms: int
    end_ms: int
    text: str


class SummaryPayload(BaseModel):
    overview: str = ""
    topics: List[str] = Field(default_factory=list)
    decisions: List[str] = Field(default_factory=list)
    action_items: List[str] = Field(default_factory=list)
    risks: List[str] = Field(default_factory=list)
    markdown: str = ""
    model: Optional[str] = None
    generated_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None


class MeetingPayload(BaseModel):
    id: str
    title: str
    started_at: datetime
    duration_ms: int = 0
    status: str = "draft"
    language: str = "zh"
    version: int = 1
    updated_at: datetime
    deleted_at: Optional[datetime] = None
    has_audio: bool = False
    speakers: List[SpeakerPayload] = Field(default_factory=list)
    segments: List[SegmentPayload] = Field(default_factory=list)
    summary: Optional[SummaryPayload] = None


class MeetingListResponse(BaseModel):
    meetings: List[MeetingPayload]


class MeetingPatchRequest(BaseModel):
    title: Optional[str] = None
    status: Optional[str] = None
    speakers: Optional[List[SpeakerPayload]] = None


class SyncPushMeeting(MeetingPayload):
    """Full meeting snapshot from client (audio uploaded separately)."""


class SyncRequest(BaseModel):
    push: List[SyncPushMeeting] = Field(default_factory=list)
    pull_since: Optional[datetime] = None


class SyncConflict(BaseModel):
    meeting_id: str
    client_version: int
    server_version: int
    server_updated_at: datetime


class SyncResponse(BaseModel):
    accepted: List[str] = Field(default_factory=list)
    conflicts: List[SyncConflict] = Field(default_factory=list)
    meetings: List[MeetingPayload] = Field(default_factory=list)
    server_time: datetime
