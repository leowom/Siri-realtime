"""GPT Voice backend.

FastAPI server for the GPT Voice iOS app. It keeps the OpenAI API key on the server, starts
OpenAI Realtime calls for the app's WebRTC offers, and runs the GoHighLevel CRM functions the
model calls during a conversation.
"""

import json
import logging
from functools import lru_cache
from typing import Annotated, Any

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from config import Settings, get_settings
from ghl_service import GHLService
from ghl_tools import execute_tool, get_all_ghl_tools, get_sales_essential_tools

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

VERSION = "1.0.0"
VOICES = ["alloy", "ash", "ballad", "coral", "echo", "sage", "shimmer", "verse", "marin", "cedar"]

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


class SessionRequest(BaseModel):
    """Options for a Realtime session. Every field is optional."""

    user_id: str | None = None
    voice: str | None = None
    instructions: str | None = None
    enable_ghl_tools: bool = True
    essential_tools_only: bool = False


class TokenResponse(BaseModel):
    """An ephemeral OpenAI Realtime client secret and the session it was minted for."""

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


def build_session_config(request: SessionRequest, settings: Settings) -> dict[str, Any]:
    """Build the OpenAI Realtime session config for a request.

    The request's voice and instructions override the server defaults. The GoHighLevel tools
    are attached only when the request enables them and the server has GHL credentials.
    """
    config: dict[str, Any] = {
        "type": "realtime",
        "model": settings.openai_model,
        "instructions": request.instructions or settings.assistant_instructions,
        "audio": {
            "input": {
                "transcription": {"model": settings.transcription_model},
                "turn_detection": {
                    "type": "server_vad",
                    "threshold": settings.vad_threshold,
                    "prefix_padding_ms": settings.vad_prefix_padding_ms,
                    "silence_duration_ms": settings.vad_silence_duration_ms,
                },
            },
            "output": {"voice": request.voice or settings.default_voice},
        },
    }

    if request.enable_ghl_tools and settings.ghl_configured:
        tools = get_sales_essential_tools() if request.essential_tools_only else get_all_ghl_tools()
        config["tools"] = tools
        config["tool_choice"] = "auto"
        logger.info("GHL tools enabled: %d functions available", len(tools))

    return config


async def post_to_openai(path: str, settings: Settings, **kwargs: Any) -> httpx.Response:
    """POST to the OpenAI API with the server's key. A network failure becomes a 503."""
    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            return await client.post(
                f"{settings.openai_base_url}{path}",
                headers={"Authorization": f"Bearer {settings.openai_api_key}"},
                **kwargs,
            )
    except httpx.RequestError as e:
        logger.error("Network error: %s", e)
        raise HTTPException(
            status_code=503, detail=f"Network error connecting to OpenAI: {e}"
        ) from e


# ==================== ENDPOINTS ====================


@app.get("/health", response_model=HealthResponse)
async def health_check() -> HealthResponse:
    """Liveness probe."""
    return HealthResponse(status="healthy", version=VERSION)


@app.post(
    "/api/realtime/session",
    status_code=201,
    response_class=Response,
    responses={201: {"content": {"application/sdp": {}}, "description": "The SDP answer"}},
)
async def create_realtime_session(
    request: Request,
    settings: SettingsDep,
    voice: str | None = None,
    instructions: str | None = None,
) -> Response:
    """Start an OpenAI Realtime call for the app's WebRTC offer.

    The app posts its SDP offer here. The server adds the session config and its API key,
    forwards both to OpenAI, and returns OpenAI's SDP answer, which the app uses to connect
    straight to OpenAI. The API key never leaves the server.
    """
    offer = (await request.body()).decode(errors="replace")
    if not offer.startswith("v="):
        raise HTTPException(status_code=400, detail="Expected an SDP offer as the request body")

    session_config = build_session_config(
        SessionRequest(voice=voice, instructions=instructions), settings
    )
    response = await post_to_openai(
        "/realtime/calls",
        settings,
        files={
            "sdp": (None, offer, "application/sdp"),
            "session": (None, json.dumps(session_config), "application/json"),
        },
    )

    if response.status_code not in (200, 201):
        logger.error("OpenAI API error: %s - %s", response.status_code, response.text)
        raise HTTPException(
            status_code=502, detail=f"OpenAI did not accept the call: {response.text}"
        )

    logger.info("Realtime call started: %s", response.headers.get("Location", "no call ID"))
    return Response(content=response.text, status_code=201, media_type="application/sdp")


@app.post("/api/realtime/token", response_model=TokenResponse)
async def get_realtime_token(request: SessionRequest, settings: SettingsDep) -> TokenResponse:
    """Mint an ephemeral OpenAI Realtime client secret (valid for ten minutes).

    A client can use the secret to connect to OpenAI without the backend relaying its offer.
    The long-lived API key never leaves the server.
    """
    session_config = build_session_config(request, settings)
    logger.info("Requesting token for user: %s", request.user_id or "anonymous")

    response = await post_to_openai(
        "/realtime/client_secrets", settings, json={"session": session_config}
    )

    if response.status_code != 200:
        logger.error("OpenAI API error: %s - %s", response.status_code, response.text)
        raise HTTPException(
            status_code=502, detail=f"Failed to get token from OpenAI: {response.text}"
        )

    data = response.json()
    token = data.get("value")
    expires_at = data.get("expires_at")

    if not token:
        logger.error("Invalid response from OpenAI: %s", data)
        raise HTTPException(status_code=502, detail="Invalid response from OpenAI API")

    logger.info("Token generated successfully, expires at: %s", expires_at)
    return TokenResponse(
        token=token,
        expires_at=expires_at,
        model=settings.openai_model,
        voice=session_config["audio"]["output"]["voice"],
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
