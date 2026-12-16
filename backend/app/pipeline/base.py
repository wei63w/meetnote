from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import List, Optional, Protocol


@dataclass(frozen=True)
class SpeakerResult:
    id: str
    label: str
    display_name: Optional[str] = None
    color: Optional[str] = None


@dataclass(frozen=True)
class SegmentResult:
    id: str
    speaker_id: str
    start_ms: int
    end_ms: int
    text: str


@dataclass(frozen=True)
class PipelineResult:
    speakers: List[SpeakerResult]
    segments: List[SegmentResult]


class AsrRunner(Protocol):
    """Replaceable ASR + diarization adapter (mock / FunASR / Whisper...)."""

    name: str

    @property
    def ready(self) -> bool: ...

    async def run(
        self,
        audio_path: Path,
        *,
        language: str = "zh",
        speaker_count_hint: Optional[int] = None,
    ) -> PipelineResult: ...
