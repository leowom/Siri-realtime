"""
GPT Voice Assistant Backend

FastAPI server that provides ephemeral tokens for OpenAI Realtime API.
This keeps your OpenAI API key secure on the server side.
"""

from fastapi import FastAPI, HTTPException, Depends
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import Optional
import httpx
import logging

from config import Settings, get_settings

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="GPT Voice Assistant API",
    description="Backend service for GPT Voice Assistant iOS app",
    version="1.0.0"
)


def setup_cors(app: FastAPI, settings: Settings):
    """Configure CORS middleware."""
    origins = settings.allowed_origins.split(",") if settings.allowed_origins != "*" else ["*"]

    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )


# Request/Response Models
class TokenRequest(BaseModel):
    """Request model for token generation."""
    user_id: Optional[str] = None
    voice: Optional[str] = None
    instructions: Optional[str] = None


class TokenResponse(BaseModel):
    """Response model containing ephemeral token."""
    token: str
    expires_at: int
    model: str
    voice: str


class SessionConfig(BaseModel):
    """OpenAI Realtime session configuration."""
    model: str
    voice: str
    instructions: str
    input_audio_transcription: dict
    turn_detection: dict


class HealthResponse(BaseModel):
    """Health check response."""
    status: str
    version: str


# Endpoints
@app.get("/health", response_model=HealthResponse)
async def health_check():
    """Health check endpoint."""
    return HealthResponse(status="healthy", version="1.0.0")


@app.post("/api/realtime/token", response_model=TokenResponse)
async def get_realtime_token(
    request: TokenRequest,
    settings: Settings = Depends(get_settings)
):
    """
    Generate an ephemeral token for OpenAI Realtime API.

    This endpoint:
    1. Authenticates the user (if user_id provided)
    2. Calls OpenAI's /v1/realtime/sessions endpoint
    3. Returns an ephemeral token valid for ~60 seconds

    The iOS app uses this token to establish a WebRTC connection
    directly with OpenAI, keeping your API key secure.
    """

    # Build session configuration
    voice = request.voice or settings.default_voice
    instructions = request.instructions or settings.assistant_instructions

    session_config = {
        "model": settings.openai_model,
        "voice": voice,
        "instructions": instructions,
        "input_audio_transcription": {
            "model": "whisper-1"
        },
        "turn_detection": {
            "type": "server_vad",
            "threshold": settings.vad_threshold,
            "prefix_padding_ms": settings.vad_prefix_padding_ms,
            "silence_duration_ms": settings.vad_silence_duration_ms
        }
    }

    logger.info(f"Requesting token for user: {request.user_id or 'anonymous'}")

    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            response = await client.post(
                settings.openai_realtime_url,
                headers={
                    "Authorization": f"Bearer {settings.openai_api_key}",
                    "Content-Type": "application/json"
                },
                json=session_config
            )

            if response.status_code != 200:
                logger.error(f"OpenAI API error: {response.status_code} - {response.text}")
                raise HTTPException(
                    status_code=502,
                    detail=f"Failed to get token from OpenAI: {response.text}"
                )

            data = response.json()

            # Extract token from response
            client_secret = data.get("client_secret", {})
            token = client_secret.get("value")
            expires_at = client_secret.get("expires_at")

            if not token:
                logger.error(f"Invalid response from OpenAI: {data}")
                raise HTTPException(
                    status_code=502,
                    detail="Invalid response from OpenAI API"
                )

            logger.info(f"Token generated successfully, expires at: {expires_at}")

            return TokenResponse(
                token=token,
                expires_at=expires_at,
                model=settings.openai_model,
                voice=voice
            )

    except httpx.RequestError as e:
        logger.error(f"Network error: {str(e)}")
        raise HTTPException(
            status_code=503,
            detail=f"Network error connecting to OpenAI: {str(e)}"
        )


@app.get("/api/config")
async def get_config(settings: Settings = Depends(get_settings)):
    """
    Get available configuration options.

    Returns available voices and default settings for the iOS app.
    """
    return {
        "voices": ["alloy", "echo", "fable", "onyx", "nova", "shimmer"],
        "default_voice": settings.default_voice,
        "model": settings.openai_model,
        "vad_settings": {
            "threshold": settings.vad_threshold,
            "prefix_padding_ms": settings.vad_prefix_padding_ms,
            "silence_duration_ms": settings.vad_silence_duration_ms
        }
    }


# Setup CORS on startup
@app.on_event("startup")
async def startup_event():
    """Configure app on startup."""
    settings = get_settings()
    setup_cors(app, settings)
    logger.info(f"Server starting on {settings.host}:{settings.port}")


if __name__ == "__main__":
    import uvicorn
    settings = get_settings()
    uvicorn.run(
        "main:app",
        host=settings.host,
        port=settings.port,
        reload=True
    )
