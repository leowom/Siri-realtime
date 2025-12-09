"""Configuration settings for the backend server."""

from pydantic_settings import BaseSettings
from functools import lru_cache
from typing import Optional


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    # OpenAI Configuration
    openai_api_key: str
    openai_realtime_url: str = "https://api.openai.com/v1/realtime/sessions"
    openai_model: str = "gpt-4o-realtime-preview-2024-12-17"

    # Server Configuration
    host: str = "0.0.0.0"
    port: int = 8000
    allowed_origins: str = "*"

    # Voice Assistant Configuration
    assistant_instructions: str = """You are a helpful sales assistant with access to GoHighLevel CRM. You can:
- Look up and manage contacts
- Book and manage appointments
- Track deals in the sales pipeline
- Create follow-up tasks
- Send SMS and email messages

Be concise and conversational. When performing actions, confirm what you're doing.
For appointments, always confirm the date, time, and contact before booking.
For pipeline updates, summarize the change made."""
    default_voice: str = "alloy"

    # VAD Configuration
    vad_threshold: float = 0.5
    vad_prefix_padding_ms: int = 300
    vad_silence_duration_ms: int = 500

    # GoHighLevel Configuration
    ghl_api_key: Optional[str] = None
    ghl_location_id: Optional[str] = None
    ghl_base_url: str = "https://services.leadconnectorhq.com"
    ghl_api_version: str = "2021-07-28"

    class Config:
        env_file = ".env"
        env_file_encoding = "utf-8"


@lru_cache()
def get_settings() -> Settings:
    """Get cached settings instance."""
    return Settings()
