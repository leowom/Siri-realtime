"""GPT Voice backend.

FastAPI server for the GPT Voice iOS app. It keeps the OpenAI API key on the server, mints
short-lived Realtime tokens, and runs the GoHighLevel CRM functions the model calls during a
conversation.
"""

import logging
from functools import lru_cache
from typing import Annotated, Any

import httpx
from fastapi import Depends, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from config import Settings, get_settings
from ghl_service import GHLService
from ghl_tools import execute_tool, get_all_ghl_tools, get_sales_essential_tools

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

VERSION = "1.0.0"
VOICES = ["alloy", "echo", "fable", "onyx", "nova", "shimmer"]

app = FastAPI(
    title="GPT Voice Assistant API",
    description="Backend service for GPT Voice Assistant iOS app",
    version=VERSION,
)


def cors_origins(allowed_origins: str) -> list[str]:
    """Parse the comma-separated `ALLOWED_ORIGINS` setting; `*` allows any origin."""
    return ["*"] if allowed_origins == "*" else allowed_origins.split(",")


# Starlette refuses middleware once the app has started, so register it at import time.
app.add_middleware(
    CORSMiddleware,
    allow_origins=cors_origins(get_settings().allowed_origins),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@lru_cache
def get_ghl_service() -> GHLService:
    """Process-wide GoHighLevel client, created on first use."""
    return GHLService(get_settings())


SettingsDep = Annotated[Settings, Depends(get_settings)]
GHLServiceDep = Annotated[GHLService, Depends(get_ghl_service)]


# ==================== MODELS ====================


class TokenRequest(BaseModel):
    """Body of `POST /api/realtime/token`. Every field is optional."""

    user_id: str | None = None
    voice: str | None = None
    instructions: str | None = None
    enable_ghl_tools: bool = True
    essential_tools_only: bool = False


class TokenResponse(BaseModel):
    """An ephemeral OpenAI Realtime token and the session it was minted for."""

    token: str
    expires_at: int
    model: str
    voice: str


class FunctionCallRequest(BaseModel):
    """A function call from the model, forwarded by the app."""

    function_name: str
    arguments: dict[str, Any]
    call_id: str | None = None


class HealthResponse(BaseModel):
    status: str
    version: str


# ==================== REALTIME SESSION ====================


def build_session_config(request: TokenRequest, settings: Settings) -> dict[str, Any]:
    """Build the OpenAI Realtime session config for a token request.

    The request's voice and instructions override the server defaults. The GoHighLevel tools
    are attached only when the request enables them and the server has GHL credentials.
    """
    config: dict[str, Any] = {
        "model": settings.openai_model,
        "voice": request.voice or settings.default_voice,
        "instructions": request.instructions or settings.assistant_instructions,
        "input_audio_transcription": {"model": "whisper-1"},
        "turn_detection": {
            "type": "server_vad",
            "threshold": settings.vad_threshold,
            "prefix_padding_ms": settings.vad_prefix_padding_ms,
            "silence_duration_ms": settings.vad_silence_duration_ms,
        },
    }

    if request.enable_ghl_tools and settings.ghl_configured:
        tools = get_sales_essential_tools() if request.essential_tools_only else get_all_ghl_tools()
        config["tools"] = tools
        config["tool_choice"] = "auto"
        logger.info("GHL tools enabled: %d functions available", len(tools))

    return config


# ==================== ENDPOINTS ====================


@app.get("/health", response_model=HealthResponse)
async def health_check() -> HealthResponse:
    """Liveness probe."""
    return HealthResponse(status="healthy", version=VERSION)


@app.post("/api/realtime/token", response_model=TokenResponse)
async def get_realtime_token(request: TokenRequest, settings: SettingsDep) -> TokenResponse:
    """Mint an ephemeral OpenAI Realtime token (valid for about a minute).

    A client uses the token to open its WebRTC connection straight to OpenAI, so the
    long-lived API key never leaves the server.
    """
    session_config = build_session_config(request, settings)
    logger.info("Requesting token for user: %s", request.user_id or "anonymous")

    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            response = await client.post(
                settings.openai_realtime_url,
                headers={
                    "Authorization": f"Bearer {settings.openai_api_key}",
                    "Content-Type": "application/json",
                },
                json=session_config,
            )
    except httpx.RequestError as e:
        logger.error("Network error: %s", e)
        raise HTTPException(
            status_code=503, detail=f"Network error connecting to OpenAI: {e}"
        ) from e

    if response.status_code != 200:
        logger.error("OpenAI API error: %s - %s", response.status_code, response.text)
        raise HTTPException(
            status_code=502, detail=f"Failed to get token from OpenAI: {response.text}"
        )

    data = response.json()
    client_secret = data.get("client_secret", {})
    token = client_secret.get("value")
    expires_at = client_secret.get("expires_at")

    if not token:
        logger.error("Invalid response from OpenAI: %s", data)
        raise HTTPException(status_code=502, detail="Invalid response from OpenAI API")

    logger.info("Token generated successfully, expires at: %s", expires_at)
    return TokenResponse(
        token=token,
        expires_at=expires_at,
        model=settings.openai_model,
        voice=session_config["voice"],
    )


@app.get("/api/config")
async def get_config(settings: SettingsDep) -> dict[str, Any]:
    """Voices and defaults a client can offer in its settings screen."""
    return {
        "voices": VOICES,
        "default_voice": settings.default_voice,
        "model": settings.openai_model,
        "vad_settings": {
            "threshold": settings.vad_threshold,
            "prefix_padding_ms": settings.vad_prefix_padding_ms,
            "silence_duration_ms": settings.vad_silence_duration_ms,
        },
        "ghl_enabled": settings.ghl_configured,
        "ghl_tools_count": len(get_all_ghl_tools()),
    }


@app.post("/api/ghl/execute")
async def execute_ghl_function(
    request: FunctionCallRequest, settings: SettingsDep, ghl: GHLServiceDep
) -> dict[str, Any]:
    """Run a GoHighLevel function the model called.

    The app forwards each function call it receives from OpenAI here, then sends the result
    back to the model as the function call output.
    """
    if not settings.ghl_configured:
        raise HTTPException(status_code=503, detail="GoHighLevel is not configured")

    logger.info("Executing GHL function: %s", request.function_name)
    logger.debug("Arguments: %s", request.arguments)

    try:
        result = await execute_tool(ghl, request.function_name, request.arguments)
    except Exception as e:  # any failure goes back to the model as a failed call
        logger.error("Function execution error: %s", e)
        return {"success": False, "call_id": request.call_id, "error": str(e)}

    return {"success": True, "call_id": request.call_id, "result": result}


@app.get("/api/ghl/status")
async def ghl_status(settings: SettingsDep) -> dict[str, Any]:
    """Whether the GoHighLevel integration is configured."""
    configured = settings.ghl_configured
    return {
        "configured": configured,
        "location_id": settings.ghl_location_id if configured else None,
        "available_functions": len(get_all_ghl_tools()) if configured else 0,
    }


if __name__ == "__main__":
    import uvicorn

    settings = get_settings()
    uvicorn.run("main:app", host=settings.host, port=settings.port, reload=True)
