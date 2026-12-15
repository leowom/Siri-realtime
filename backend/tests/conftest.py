"""Shared fixtures.

Settings come from the environment and from `backend/.env`. Environment variables take
precedence over the file, so pinning them here keeps a developer's real keys out of the tests.
Outgoing HTTP is mocked with respx, which also fails any request a test did not expect.
"""

import os

os.environ.update(
    OPENAI_API_KEY="sk-test",
    GHL_API_KEY="",
    GHL_LOCATION_ID="",
    ALLOWED_ORIGINS="*",
)

from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

from config import Settings, get_settings
from main import app, get_ghl_service


def make_settings(**overrides: object) -> Settings:
    """Settings that ignore `.env`, with test credentials and any overrides."""
    values: dict[str, object] = {"openai_api_key": "sk-test"}
    values.update(overrides)
    return Settings(_env_file=None, **values)


class RecordingGHLService:
    """Stands in for `GHLService`: records each call and returns a canned success."""

    def __init__(self) -> None:
        self.calls: list[tuple[str, tuple, dict]] = []

    def __getattr__(self, name: str):
        async def method(*args, **kwargs):
            self.calls.append((name, args, kwargs))
            return {"success": True, "method": name}

        return method


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


@pytest.fixture
def settings() -> Settings:
    return make_settings()


@pytest.fixture
def ghl_settings() -> Settings:
    return make_settings(ghl_api_key="ghl-test-key", ghl_location_id="loc-123")


@pytest.fixture
def ghl_recorder() -> RecordingGHLService:
    return RecordingGHLService()


def _client(settings: Settings, ghl: RecordingGHLService) -> Iterator[TestClient]:
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_ghl_service] = lambda: ghl
    try:
        # Entering the context runs the app's startup, like a real server would.
        with TestClient(app) as client:
            yield client
    finally:
        app.dependency_overrides.clear()


@pytest.fixture
def client(settings: Settings, ghl_recorder: RecordingGHLService) -> Iterator[TestClient]:
    """API client for a server without GoHighLevel credentials."""
    yield from _client(settings, ghl_recorder)


@pytest.fixture
def ghl_client(ghl_settings: Settings, ghl_recorder: RecordingGHLService) -> Iterator[TestClient]:
    """API client for a server with GoHighLevel credentials."""
    yield from _client(ghl_settings, ghl_recorder)
