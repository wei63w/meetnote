from __future__ import annotations

import asyncio
import uuid
from pathlib import Path

from typing import Optional

from app.config import get_settings
from app.pipeline.base import PipelineResult, SegmentResult, SpeakerResult
from app.pipeline.postprocess import merge_adjacent_segments, normalize_speakers


class MockAsrRunner:
    """Fixed sample dialogue so clients can integrate without FunASR/GPU."""

    name = "mock"

    @property
    def ready(self) -> bool:
        return True

    async def run(
        self,
        audio_path: Path,
        *,
        language: str = "zh",
        speaker_count_hint: Optional[int] = None,
    ) -> PipelineResult:
        delay = get_settings().mock_job_delay_seconds
        if delay > 0:
            await asyncio.sleep(delay)

        # audio_path is unused for mock; presence is still validated by caller.
        _ = audio_path, language, speaker_count_hint

        speakers = [
            SpeakerResult(
                id=str(uuid.uuid4()),
                label="SPEAKER_00",
                display_name="说话人 A",
                color="#4F46E5",
            ),
            SpeakerResult(
                id=str(uuid.uuid4()),
                label="SPEAKER_01",
                display_name="说话人 B",
                color="#059669",
            ),
        ]
        a, b = speakers[0].id, speakers[1].id
        segments = [
            SegmentResult(
                id=str(uuid.uuid4()),
                speaker_id=a,
                start_ms=0,
                end_ms=4200,
                text="大家好，我们开始今天的周会。先过一下本周进度。",
            ),
            SegmentResult(
                id=str(uuid.uuid4()),
                speaker_id=b,
                start_ms=4300,
                end_ms=9100,
                text="录音和分析链路我这边已经打通了，前端可以先用 Mock 结果联调。",
            ),
            SegmentResult(
                id=str(uuid.uuid4()),
                speaker_id=a,
                start_ms=9200,
                end_ms=13500,
                text="很好。那 FunASR 真推理放在接口稳定之后再接，先保证端到端可演示。",
            ),
            SegmentResult(
                id=str(uuid.uuid4()),
                speaker_id=b,
                start_ms=13600,
                end_ms=17800,
                text="同意。待办：补齐健康检查、任务轮询和结果删除接口的客户端对接。",
            ),
            SegmentResult(
                id=str(uuid.uuid4()),
                speaker_id=a,
                start_ms=17900,
                end_ms=21000,
                text="好，那今天先到这里，散会。",
            ),
        ]

        speakers = normalize_speakers(speakers)
        segments = merge_adjacent_segments(segments)
        return PipelineResult(speakers=speakers, segments=segments)
