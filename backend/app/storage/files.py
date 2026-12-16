from __future__ import annotations

import uuid
from pathlib import Path
from typing import Optional, Tuple

import aiofiles
from fastapi import UploadFile

from app.config import Settings


async def save_upload(
    upload: UploadFile,
    settings: Settings,
    *,
    job_id: Optional[str] = None,
) -> Tuple[str, Path]:
    """Persist uploaded audio under data/uploads/{job_id}/original{ext}."""
    settings.ensure_dirs()
    job_id = job_id or str(uuid.uuid4())
    job_dir = settings.upload_dir / job_id
    job_dir.mkdir(parents=True, exist_ok=True)

    suffix = Path(upload.filename or "audio.bin").suffix or ".bin"
    dest = job_dir / f"original{suffix}"

    async with aiofiles.open(dest, "wb") as out:
        while True:
            chunk = await upload.read(1024 * 1024)
            if not chunk:
                break
            await out.write(chunk)

    return job_id, dest


def delete_job_files(job_id: str, settings: Settings) -> None:
    job_dir = settings.upload_dir / job_id
    if not job_dir.exists():
        return
    for path in job_dir.rglob("*"):
        if path.is_file():
            path.unlink(missing_ok=True)
    for path in sorted(job_dir.rglob("*"), reverse=True):
        if path.is_dir():
            path.rmdir()
    job_dir.rmdir()
