"""Configuration settings for the backend server."""

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict

DEFAULT_INSTRUCTIONS = """\
You are a helpful sales assistant with access to GoHighLevel CRM. You can:
- Look up and manage contacts
- Book and manage appointments
- Track deals in the sales pipeline
- Create follow-up tasks
- Send SMS and email messages

Be concise and conversational. When performing actions, confirm what you're doing.
For appointments, always confirm the date, time, and contact before booking.
For pipeline updates, summarize the change made."""


class Settings(BaseSettings):
    """Application settings loaded from environment variables and `.env`."""

    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    # OpenAI
    openai_api_key: str
    openai_base_url: str = "https://api.openai.com/v1"
    openai_model: str = "gpt-realtime-2.1"
    transcription_model: str = "whisper-1"

    # Server
    host: str = "0.0.0.0"
    port: int = 8000
    allowed_origins: str = "*"

    # Voice assistant
    assistant_instructions: str = DEFAULT_INSTRUCTIONS
    default_voice: str = "alloy"

    # Server-side voice activity detection
    vad_threshold: float = 0.5
    vad_prefix_padding_ms: int = 300
    vad_silence_duration_ms: int = 500

    # GoHighLevel
    ghl_api_key: str | None = None
    ghl_location_id: str | None = None
    ghl_base_url: str = "https://services.leadconnectorhq.com"
    ghl_api_version: str = "2021-07-28"

    @property
    def ghl_configured(self) -> bool:
        """True when both GoHighLevel credentials are set."""
        return bool(self.ghl_api_key and self.ghl_location_id)


@lru_cache
def get_settings() -> Settings:
    """Return the process-wide settings, loaded once."""
    return Settings()
