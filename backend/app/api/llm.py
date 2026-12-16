from __future__ import annotations

from typing import Any, Dict

from fastapi import APIRouter

from app.deps import AuthToken
from app.llm_proxy.proxy import LlmForwardRequest, LlmTestRequest, forward_chat, test_llm

router = APIRouter(prefix="/llm", tags=["llm"])


@router.post("/chat")
async def llm_chat(body: LlmForwardRequest, _: AuthToken) -> Dict[str, Any]:
    """Forward OpenAI-compatible chat/completions for web clients (P1)."""
    return await forward_chat(body)


@router.post("/test")
async def llm_test(body: LlmTestRequest, _: AuthToken) -> Dict[str, str]:
    return await test_llm(body)
