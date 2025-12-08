"""Configuration settings for the backend server."""

from pydantic_settings import BaseSettings
from functools import lru_cache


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
    assistant_instructions: str = "You are a helpful voice assistant. Be concise and direct."
    default_voice: str = "alloy"

    # VAD Configuration
    vad_threshold: float = 0.5
    vad_prefix_padding_ms: int = 300
    vad_silence_duration_ms: int = 500

    class Config:
        env_file = ".env"
        env_file_encoding = "utf-8"


@lru_cache()
def get_settings() -> Settings:
    """Get cached settings instance."""
    return Settings()
