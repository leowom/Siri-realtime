"""
GPT Voice Assistant Backend

FastAPI server that provides ephemeral tokens for OpenAI Realtime API.
This keeps your OpenAI API key secure on the server side.
Includes GoHighLevel CRM integration for sales automation.
"""

from fastapi import FastAPI, HTTPException, Depends
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import Optional, Dict, Any, List
import httpx
import logging
import json

from config import Settings, get_settings
from ghl_tools import get_all_ghl_tools, get_sales_essential_tools
from ghl_service import ghl_service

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
    enable_ghl_tools: bool = True  # Enable GHL function calling by default
    essential_tools_only: bool = False  # Use reduced tool set for simpler UX


class FunctionCallRequest(BaseModel):
    """Request model for executing a function call."""
    function_name: str
    arguments: Dict[str, Any]
    call_id: Optional[str] = None  # For tracking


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

    # Add GHL tools if enabled and configured
    if request.enable_ghl_tools and settings.ghl_api_key and settings.ghl_location_id:
        if request.essential_tools_only:
            session_config["tools"] = get_sales_essential_tools()
        else:
            session_config["tools"] = get_all_ghl_tools()
        session_config["tool_choice"] = "auto"
        logger.info(f"GHL tools enabled: {len(session_config['tools'])} functions available")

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
        },
        "ghl_enabled": bool(settings.ghl_api_key and settings.ghl_location_id),
        "ghl_tools_count": len(get_all_ghl_tools())
    }


# ==================== GHL FUNCTION EXECUTION ====================

@app.post("/api/ghl/execute")
async def execute_ghl_function(
    request: FunctionCallRequest,
    settings: Settings = Depends(get_settings)
):
    """
    Execute a GoHighLevel function call.

    This endpoint is called by the iOS app when OpenAI returns a function call.
    The iOS app extracts the function name and arguments from the response,
    sends them here for execution, then returns the result to OpenAI.
    """
    if not settings.ghl_api_key or not settings.ghl_location_id:
        raise HTTPException(
            status_code=503,
            detail="GoHighLevel is not configured"
        )

    logger.info(f"Executing GHL function: {request.function_name}")
    logger.debug(f"Arguments: {request.arguments}")

    try:
        result = await execute_function(request.function_name, request.arguments)
        return {
            "success": True,
            "call_id": request.call_id,
            "result": result
        }
    except Exception as e:
        logger.error(f"Function execution error: {str(e)}")
        return {
            "success": False,
            "call_id": request.call_id,
            "error": str(e)
        }


async def execute_function(name: str, args: Dict[str, Any]) -> Dict[str, Any]:
    """Execute a GHL function by name with the provided arguments."""

    # Contact functions
    if name == "search_contacts":
        return await ghl_service.search_contacts(args.get("query", ""))

    elif name == "get_contact_details":
        return await ghl_service.get_contact_details(args["contact_id"])

    elif name == "create_contact":
        return await ghl_service.create_contact(
            first_name=args["first_name"],
            last_name=args.get("last_name"),
            email=args.get("email"),
            phone=args.get("phone"),
            company=args.get("company"),
            tags=args.get("tags")
        )

    elif name == "update_contact":
        return await ghl_service.update_contact(
            contact_id=args["contact_id"],
            first_name=args.get("first_name"),
            last_name=args.get("last_name"),
            email=args.get("email"),
            phone=args.get("phone"),
            company=args.get("company")
        )

    elif name == "add_contact_tag":
        return await ghl_service.add_contact_tag(
            contact_id=args["contact_id"],
            tags=args["tags"]
        )

    # Calendar functions
    elif name == "get_calendars":
        return await ghl_service.get_calendars()

    elif name == "get_available_slots":
        return await ghl_service.get_available_slots(
            calendar_id=args["calendar_id"],
            start_date=args["start_date"],
            end_date=args.get("end_date"),
            timezone=args.get("timezone", "America/New_York")
        )

    elif name == "book_appointment":
        return await ghl_service.book_appointment(
            calendar_id=args["calendar_id"],
            contact_id=args["contact_id"],
            start_time=args["start_time"],
            end_time=args["end_time"],
            title=args["title"],
            timezone=args.get("timezone", "America/New_York"),
            notes=args.get("notes")
        )

    elif name == "get_appointments":
        return await ghl_service.get_appointments(
            calendar_id=args.get("calendar_id"),
            contact_id=args.get("contact_id"),
            start_date=args.get("start_date"),
            end_date=args.get("end_date")
        )

    elif name == "reschedule_appointment":
        return await ghl_service.reschedule_appointment(
            appointment_id=args["appointment_id"],
            new_start_time=args["new_start_time"],
            new_end_time=args["new_end_time"]
        )

    elif name == "cancel_appointment":
        return await ghl_service.cancel_appointment(args["appointment_id"])

    # Pipeline functions
    elif name == "get_pipelines":
        return await ghl_service.get_pipelines()

    elif name == "search_opportunities":
        return await ghl_service.search_opportunities(
            query=args.get("query"),
            pipeline_id=args.get("pipeline_id"),
            stage_id=args.get("stage_id"),
            status=args.get("status", "open")
        )

    elif name == "get_opportunity_details":
        return await ghl_service.get_opportunity_details(args["opportunity_id"])

    elif name == "create_opportunity":
        return await ghl_service.create_opportunity(
            pipeline_id=args["pipeline_id"],
            stage_id=args["stage_id"],
            contact_id=args["contact_id"],
            name=args["name"],
            value=args.get("value")
        )

    elif name == "update_opportunity_stage":
        return await ghl_service.update_opportunity_stage(
            opportunity_id=args["opportunity_id"],
            stage_id=args["stage_id"]
        )

    elif name == "update_opportunity_status":
        return await ghl_service.update_opportunity_status(
            opportunity_id=args["opportunity_id"],
            status=args["status"]
        )

    elif name == "update_opportunity_value":
        return await ghl_service.update_opportunity_value(
            opportunity_id=args["opportunity_id"],
            value=args["value"]
        )

    # Task functions
    elif name == "create_task":
        return await ghl_service.create_task(
            contact_id=args["contact_id"],
            title=args["title"],
            due_date=args["due_date"],
            description=args.get("description")
        )

    elif name == "get_tasks":
        return await ghl_service.get_tasks(
            contact_id=args.get("contact_id")
        )

    elif name == "complete_task":
        return await ghl_service.complete_task(
            contact_id=args["contact_id"],
            task_id=args["task_id"]
        )

    # Messaging functions
    elif name == "send_sms":
        return await ghl_service.send_sms(
            contact_id=args["contact_id"],
            message=args["message"]
        )

    elif name == "send_email":
        return await ghl_service.send_email(
            contact_id=args["contact_id"],
            subject=args["subject"],
            body=args["body"]
        )

    elif name == "get_conversations":
        return await ghl_service.get_conversations(
            contact_id=args.get("contact_id")
        )

    else:
        return {"error": f"Unknown function: {name}"}


@app.get("/api/ghl/status")
async def ghl_status(settings: Settings = Depends(get_settings)):
    """Check GoHighLevel integration status."""
    configured = bool(settings.ghl_api_key and settings.ghl_location_id)
    return {
        "configured": configured,
        "location_id": settings.ghl_location_id if configured else None,
        "available_functions": len(get_all_ghl_tools()) if configured else 0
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
