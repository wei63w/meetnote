from __future__ import annotations

from app.pipeline.base import SegmentResult, SpeakerResult


def normalize_speakers(speakers: list[SpeakerResult]) -> list[SpeakerResult]:
    """Ensure SPEAKER_xx labels are zero-padded and stable."""
    normalized: list[SpeakerResult] = []
    for index, speaker in enumerate(speakers):
        label = speaker.label
        if not label.startswith("SPEAKER_"):
            label = f"SPEAKER_{index:02d}"
        else:
            suffix = label.removeprefix("SPEAKER_")
            if suffix.isdigit():
                label = f"SPEAKER_{int(suffix):02d}"
        normalized.append(
            SpeakerResult(
                id=speaker.id,
                label=label,
                display_name=speaker.display_name or label.replace("_", " "),
                color=speaker.color,
            )
        )
    return normalized


def merge_adjacent_segments(
    segments: list[SegmentResult],
    *,
    max_gap_ms: int = 400,
) -> list[SegmentResult]:
    """Merge consecutive segments from the same speaker when the gap is small."""
    if not segments:
        return []

    ordered = sorted(segments, key=lambda s: (s.start_ms, s.end_ms))
    merged: list[SegmentResult] = [ordered[0]]

    for current in ordered[1:]:
        previous = merged[-1]
        same_speaker = previous.speaker_id == current.speaker_id
        close_enough = current.start_ms - previous.end_ms <= max_gap_ms
        if same_speaker and close_enough:
            merged[-1] = SegmentResult(
                id=previous.id,
                speaker_id=previous.speaker_id,
                start_ms=previous.start_ms,
                end_ms=max(previous.end_ms, current.end_ms),
                text=f"{previous.text} {current.text}".strip(),
            )
        else:
            merged.append(current)
    return merged
