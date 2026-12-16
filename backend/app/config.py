from __future__ import annotations

import secrets
from functools import lru_cache
from pathlib import Path
from typing import List

from pydantic import AliasChoices, Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="MEETNOTE_",
        extra="ignore",
        populate_by_name=True,
    )

    app_name: str = "MeetNote Backend"
    app_version: str = "0.2.0"
    api_prefix: str = "/v1"

    # Access token: generated on first boot if empty, then persisted under data_dir.
    access_token: str = ""

    # sqlite+aiosqlite for local; postgresql+asyncpg for Docker Compose.
    database_url: str = Field(
        default="sqlite+aiosqlite:///./data/meetnote.db",
        validation_alias=AliasChoices("DATABASE_URL", "MEETNOTE_DATABASE_URL"),
    )

    data_dir: Path = Path("./data")
    upload_dir: Path = Path("./data/uploads")
    token_file: Path = Path("./data/access_token")

    # Pipeline
    asr_engine: str = "mock"  # mock | funasr
    device: str = "cpu"  # cpu | cuda | cuda:0 | mps
    mock_job_delay_seconds: float = 1.5
    job_retention_after_result: bool = False  # False = client should DELETE after fetch

    # FunASR models (downloaded on first use into model cache)
    asr_model: str = "paraformer-zh"
    asr_model_revision: str = ""
    vad_model: str = "fsmn-vad"
    punc_model: str = "ct-punc"
    spk_model: str = "cam++"
    funasr_hub: str = "ms"  # ms (ModelScope) | hf (HuggingFace)
    spk_mode: str = "punc_segment"
    max_num_spks: int = 8
    funasr_batch_size_s: int = 60
    model_dir: Path = Path("./data/models")
    warmup_funasr_on_start: bool = True

    cors_origins: List[str] = ["*"]

    # Flutter Web build output (optional). Served at / when directory exists.
    web_dist_dir: Path = Path("../apps/meetnote_app/build/web")

    def ensure_dirs(self) -> None:
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.upload_dir.mkdir(parents=True, exist_ok=True)
        self.model_dir.mkdir(parents=True, exist_ok=True)

    def resolve_access_token(self) -> str:
        """Prefer env token; else load or create persisted token under data_dir."""
        if self.access_token.strip():
            return self.access_token.strip()

        self.ensure_dirs()
        if self.token_file.exists():
            stored = self.token_file.read_text(encoding="utf-8").strip()
            if stored:
                return stored

        token = secrets.token_urlsafe(32)
        self.token_file.write_text(token + "\n", encoding="utf-8")
        return token


@lru_cache
def get_settings() -> Settings:
    return Settings()
