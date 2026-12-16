from __future__ import annotations

import asyncio
from typing import Optional

# In-process FIFO queue for MVP (single worker, serial processing).
_job_queue: Optional[asyncio.Queue] = None


def get_queue() -> asyncio.Queue:
    global _job_queue
    if _job_queue is None:
        _job_queue = asyncio.Queue()
    return _job_queue


async def enqueue(job_id: str) -> None:
    await get_queue().put(job_id)
