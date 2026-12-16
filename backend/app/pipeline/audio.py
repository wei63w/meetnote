from __future__ import annotations

import asyncio
import logging
import shutil
from pathlib import Path
from typing import Optional

logger = logging.getLogger(__name__)


class AudioDecodeError(RuntimeError):
    """Raised when ffmpeg is missing or transcoding fails."""


def ffmpeg_available() -> bool:
    return shutil.which("ffmpeg") is not None


async def transcode_to_wav16k_mono(
    source: Path,
    dest: Optional[Path] = None,
) -> Path:
    """Transcode audio to 16kHz mono WAV via ffmpeg (FunASR recommended input)."""
    if not source.exists():
        raise FileNotFoundError(f"Audio file not found: {source}")

    if dest is None:
        dest = source.with_name("audio_16k_mono.wav")

    if source.resolve() == dest.resolve() and source.suffix.lower() == ".wav":
        # Already targeting the same wav path; still normalize sample rate/channels.
        pass

    if not ffmpeg_available():
        raise AudioDecodeError(
            "ffmpeg not found. Install it (e.g. `brew install ffmpeg`) "
            "before using MEETNOTE_ASR_ENGINE=funasr"
        )

    dest.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        "ffmpeg",
        "-y",
        "-i",
        str(source),
        "-ac",
        "1",
        "-ar",
        "16000",
        "-c:a",
        "pcm_s16le",
        str(dest),
    ]
    proc = await asyncio.create_subprocess_exec(
        *cmd,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
    )
    _stdout, stderr = await proc.communicate()
    if proc.returncode != 0 or not dest.exists():
        detail = (stderr or b"").decode("utf-8", errors="replace")[-800:]
        logger.error("ffmpeg failed for %s: %s", source, detail)
        raise AudioDecodeError(f"AUDIO_DECODE_FAILED: ffmpeg exit {proc.returncode}")

    return dest
