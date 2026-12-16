from __future__ import annotations

import asyncio
import logging
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional

from app.config import Settings, get_settings
from app.pipeline.audio import AudioDecodeError, transcode_to_wav16k_mono
from app.pipeline.base import PipelineResult, SegmentResult, SpeakerResult
from app.pipeline.postprocess import merge_adjacent_segments, normalize_speakers

logger = logging.getLogger(__name__)

_SPEAKER_COLORS = (
    "#4F46E5",
    "#059669",
    "#D97706",
    "#DB2777",
    "#0891B2",
    "#7C3AED",
    "#DC2626",
    "#65A30D",
)


class FunAsrRunner:
    """FunASR Paraformer + VAD + punctuation + CAM++ speaker diarization."""

    name = "funasr"

    def __init__(self, settings: Optional[Settings] = None) -> None:
        self._settings = settings or get_settings()
        self._model: Any = None
        self._load_error: Optional[str] = None
        self._load_lock = asyncio.Lock()

    @property
    def ready(self) -> bool:
        return self._model is not None

    @property
    def load_error(self) -> Optional[str]:
        return self._load_error

    async def ensure_loaded(self) -> None:
        async with self._load_lock:
            if self._model is not None:
                return
            try:
                self._model = await asyncio.to_thread(self._build_model)
                self._load_error = None
                logger.info(
                    "FunASR ready (model=%s device=%s)",
                    self._settings.asr_model,
                    self._settings.device,
                )
            except Exception as exc:  # noqa: BLE001
                self._load_error = str(exc)[:500]
                logger.exception("FunASR model load failed")
                raise RuntimeError(
                    f"MODEL_LOAD_FAILED: {self._load_error}"
                ) from exc

    def _build_model(self) -> Any:
        try:
            from funasr import AutoModel  # type: ignore import-not-found
        except ImportError as exc:
            raise RuntimeError(
                "funasr package is not installed. "
                "Run: pip install -r requirements-funasr.txt"
            ) from exc

        import os

        # Persist downloads under the data volume when possible.
        cache_root = str(self._settings.model_dir.resolve())
        os.environ.setdefault("MODELSCOPE_CACHE", cache_root)
        os.environ.setdefault("HF_HOME", cache_root)

        kwargs: Dict[str, Any] = {
            "model": self._settings.asr_model,
            "vad_model": self._settings.vad_model,
            "punc_model": self._settings.punc_model,
            "spk_model": self._settings.spk_model,
            "device": self._settings.device,
            "hub": self._settings.funasr_hub,
            "disable_update": True,
            "max_num_spks": self._settings.max_num_spks,
            "spk_mode": self._settings.spk_mode,
        }
        if self._settings.asr_model_revision:
            kwargs["model_revision"] = self._settings.asr_model_revision

        logger.info("Loading FunASR AutoModel: %s", kwargs)
        return AutoModel(**kwargs)

    async def run(
        self,
        audio_path: Path,
        *,
        language: str = "zh",
        speaker_count_hint: Optional[int] = None,
    ) -> PipelineResult:
        await self.ensure_loaded()

        wav_path = audio_path.parent / "audio_16k_mono.wav"
        try:
            wav_path = await transcode_to_wav16k_mono(audio_path, wav_path)
        except AudioDecodeError:
            raise
        except Exception as exc:  # noqa: BLE001
            raise AudioDecodeError(f"AUDIO_DECODE_FAILED: {exc}") from exc

        raw = await asyncio.to_thread(
            self._generate,
            wav_path,
            language=language,
            speaker_count_hint=speaker_count_hint,
        )
        return self._to_pipeline_result(raw)

    def _generate(
        self,
        wav_path: Path,
        *,
        language: str,
        speaker_count_hint: Optional[int],
    ) -> List[Dict[str, Any]]:
        assert self._model is not None
        generate_kwargs: Dict[str, Any] = {
            "input": str(wav_path),
            "batch_size_s": self._settings.funasr_batch_size_s,
            "return_spk_res": True,
        }
        # Language hint: FunASR Chinese pipeline ignores English codes mostly;
        # keep for future multi-lingual models.
        if language:
            generate_kwargs["language"] = language
        if speaker_count_hint and speaker_count_hint > 0:
            generate_kwargs["preset_spk_num"] = speaker_count_hint

        try:
            result = self._model.generate(**generate_kwargs)
        except TypeError:
            # Older FunASR builds may reject unknown kwargs.
            generate_kwargs.pop("language", None)
            generate_kwargs.pop("preset_spk_num", None)
            result = self._model.generate(**generate_kwargs)
        except Exception as exc:  # noqa: BLE001
            message = str(exc).lower()
            if "out of memory" in message or "oom" in message:
                raise RuntimeError(f"OUT_OF_MEMORY: {exc}") from exc
            raise RuntimeError(f"PIPELINE_FAILED: {exc}") from exc

        if not isinstance(result, list):
            result = [result]
        return result

    def _to_pipeline_result(self, raw: List[Dict[str, Any]]) -> PipelineResult:
        if not raw:
            return PipelineResult(speakers=[], segments=[])

        item = raw[0] or {}
        sentence_info = item.get("sentence_info") or []

        # Fallback: whole-utterance text without diarization.
        if not sentence_info:
            text = (item.get("text") or "").strip()
            if not text:
                return PipelineResult(speakers=[], segments=[])
            speaker_id = str(uuid.uuid4())
            speakers = normalize_speakers(
                [
                    SpeakerResult(
                        id=speaker_id,
                        label="SPEAKER_00",
                        display_name="说话人 A",
                        color=_SPEAKER_COLORS[0],
                    )
                ]
            )
            segments = [
                SegmentResult(
                    id=str(uuid.uuid4()),
                    speaker_id=speaker_id,
                    start_ms=0,
                    end_ms=0,
                    text=text,
                )
            ]
            return PipelineResult(speakers=speakers, segments=segments)

        speaker_ids: Dict[str, str] = {}
        speakers: List[SpeakerResult] = []
        segments: List[SegmentResult] = []

        for sentence in sentence_info:
            if not isinstance(sentence, dict):
                continue
            text = str(sentence.get("text") or "").strip()
            if not text:
                continue

            spk_raw = sentence.get("spk", 0)
            spk_key = str(spk_raw)
            if spk_key not in speaker_ids:
                index = len(speaker_ids)
                speaker_id = str(uuid.uuid4())
                speaker_ids[spk_key] = speaker_id
                speakers.append(
                    SpeakerResult(
                        id=speaker_id,
                        label=f"SPEAKER_{index:02d}",
                        display_name=f"说话人 {chr(ord('A') + index)}"
                        if index < 26
                        else f"说话人 {index + 1}",
                        color=_SPEAKER_COLORS[index % len(_SPEAKER_COLORS)],
                    )
                )

            start_ms = _to_ms(sentence.get("start", 0))
            end_ms = _to_ms(sentence.get("end", start_ms))
            if end_ms < start_ms:
                end_ms = start_ms

            segments.append(
                SegmentResult(
                    id=str(uuid.uuid4()),
                    speaker_id=speaker_ids[spk_key],
                    start_ms=start_ms,
                    end_ms=end_ms,
                    text=text,
                )
            )

        speakers = normalize_speakers(speakers)
        segments = merge_adjacent_segments(segments)
        return PipelineResult(speakers=speakers, segments=segments)


def _to_ms(value: Any) -> int:
    """Normalize FunASR timestamps to integer milliseconds.

    FunASR sentence_info demos expose start/end already in ms. If a float
    second-style value slips through (e.g. 12.5), convert to ms.
    """
    if value is None:
        return 0
    try:
        number = float(value)
    except (TypeError, ValueError):
        return 0
    if 0 < abs(number) < 36000 and abs(number - int(number)) > 1e-6:
        return int(round(number * 1000))
    return int(round(number))
