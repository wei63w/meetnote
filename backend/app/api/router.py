from __future__ import annotations

from fastapi import APIRouter

from app.api import health, jobs, llm, meetings, sync

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(jobs.router)
api_router.include_router(meetings.router)
api_router.include_router(sync.router)
api_router.include_router(llm.router)
