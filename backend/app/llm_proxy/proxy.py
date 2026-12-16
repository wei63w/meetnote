from __future__ import annotations

from typing import Any, Dict, List, Optional

import httpx
from fastapi import HTTPException
from pydantic import BaseModel, Field, HttpUrl


class LlmForwardRequest(BaseModel):
    base_url: HttpUrl
    api_key: Optional[str] = None
    model: str
    messages: List[Dict[str, Any]] = Field(default_factory=list)
    temperature: float = 0.2
    max_tokens: int = 2048


class LlmTestRequest(BaseModel):
    base_url: HttpUrl
    api_key: Optional[str] = None
    model: str


def _join(base_url: str, path: str) -> str:
    return base_url.rstrip("/") + "/" + path.lstrip("/")


async def forward_chat(body: LlmForwardRequest) -> Dict[str, Any]:
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if body.api_key:
        headers["Authorization"] = f"Bearer {body.api_key}"

    payload = {
        "model": body.model,
        "messages": body.messages,
        "temperature": body.temperature,
        "max_tokens": body.max_tokens,
    }
    url = _join(str(body.base_url), "/chat/completions")
    async with httpx.AsyncClient(timeout=120.0) as client:
        response = await client.post(url, headers=headers, json=payload)

    # Never log request/response bodies (may contain transcript + keys).
    if response.status_code >= 400:
        raise HTTPException(
            status_code=502,
            detail=f"Upstream LLM error (HTTP {response.status_code})",
        )
    return response.json()


async def test_llm(body: LlmTestRequest) -> Dict[str, str]:
    headers = {"Accept": "application/json"}
    if body.api_key:
        headers["Authorization"] = f"Bearer {body.api_key}"
    models_url = _join(str(body.base_url), "/models")
    async with httpx.AsyncClient(timeout=20.0) as client:
        response = await client.get(models_url, headers=headers)
        if 200 <= response.status_code < 300:
            return {"status": "ok", "model": body.model}
        # Fallback: tiny chat completion
        chat = await client.post(
            _join(str(body.base_url), "/chat/completions"),
            headers={**headers, "Content-Type": "application/json"},
            json={
                "model": body.model,
                "messages": [{"role": "user", "content": "ping"}],
                "max_tokens": 8,
            },
        )
        if 200 <= chat.status_code < 300:
            return {"status": "ok", "model": body.model}
        raise HTTPException(
            status_code=502,
            detail=f"LLM test failed (HTTP {chat.status_code})",
        )
