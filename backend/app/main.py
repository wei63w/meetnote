from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager

from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app.api.router import api_router
from app.config import get_settings
from app.jobs.worker import recover_queued_jobs, worker_loop
from app.models.db import init_db
from app.pipeline.factory import get_asr_runner, warmup_asr_runner

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
logger = logging.getLogger("meetnote")


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    settings.ensure_dirs()
    token = settings.resolve_access_token()

    await init_db()

    stop_event = asyncio.Event()
    worker_task = asyncio.create_task(worker_loop(stop_event))
    await recover_queued_jobs()

    logger.info("%s v%s starting", settings.app_name, settings.app_version)
    logger.info("ASR engine=%s device=%s", settings.asr_engine, settings.device)
    logger.info("Access token (Authorization: Bearer <token>): %s", token)

    if (
        settings.asr_engine.lower() == "funasr"
        and settings.warmup_funasr_on_start
    ):
        try:
            await warmup_asr_runner()
        except Exception:  # noqa: BLE001 — keep API up; jobs will surface MODEL_LOAD_FAILED
            logger.exception(
                "FunASR warmup failed; /v1/health will report model_ready=false"
            )
    else:
        # Ensure runner factory is constructed for health checks.
        get_asr_runner()

    app.state.worker_stop = stop_event
    app.state.worker_task = worker_task
    yield

    stop_event.set()
    await worker_task
    logger.info("Shutdown complete")


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        lifespan=lifespan,
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )
    app.include_router(api_router, prefix=settings.api_prefix)

    web_dir = Path(settings.web_dist_dir)
    if not web_dir.is_absolute():
        web_dir = (Path.cwd() / web_dir).resolve()
    if web_dir.is_dir() and (web_dir / "index.html").exists():
        app.mount(
            "/",
            StaticFiles(directory=str(web_dir), html=True),
            name="web",
        )
        logger.info("Serving Flutter Web from %s", web_dir)

    return app


app = create_app()
