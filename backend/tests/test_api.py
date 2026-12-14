"""HTTP API tests. OpenAI is mocked with respx; GoHighLevel with a recording stand-in."""

import json

import httpx
import pytest
import respx

from config import DEFAULT_INSTRUCTIONS
from main import TokenRequest, build_session_config, cors_origins
from tests.conftest import make_settings

OPENAI_SESSIONS_URL = "https://api.openai.com/v1/realtime/sessions"
SESSION_OK = {"client_secret": {"value": "ek_test_123", "expires_at": 1_700_000_060}}


def test_server_starts_and_reports_healthy(client):
    """The client fixture runs the app's startup, which used to crash.

    CORS was registered from a startup hook, and Starlette rejects middleware once the app
    has started, so the server exited before serving a request.
    """
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "healthy", "version": "1.0.0"}


@pytest.mark.parametrize(
    ("setting", "expected"),
    [
        ("*", ["*"]),
        ("https://a.example", ["https://a.example"]),
        ("https://a.example,https://b.example", ["https://a.example", "https://b.example"]),
    ],
)
def test_cors_origins(setting, expected):
    assert cors_origins(setting) == expected


# ==================== SESSION CONFIG ====================


def test_session_config_uses_server_defaults():
    config = build_session_config(TokenRequest(), make_settings())

    assert config == {
        "model": "gpt-4o-realtime-preview-2024-12-17",
        "voice": "alloy",
        "instructions": DEFAULT_INSTRUCTIONS,
        "input_audio_transcription": {"model": "whisper-1"},
        "turn_detection": {
            "type": "server_vad",
            "threshold": 0.5,
            "prefix_padding_ms": 300,
            "silence_duration_ms": 500,
        },
    }


def test_session_config_prefers_requested_voice_and_instructions():
    request = TokenRequest(voice="shimmer", instructions="Answer in Italian.")

    config = build_session_config(request, make_settings())

    assert config["voice"] == "shimmer"
    assert config["instructions"] == "Answer in Italian."


def test_session_config_has_no_tools_without_ghl_credentials():
    config = build_session_config(TokenRequest(enable_ghl_tools=True), make_settings())

    assert "tools" not in config
    assert "tool_choice" not in config


def test_session_config_attaches_all_tools_when_ghl_is_configured(ghl_settings):
    config = build_session_config(TokenRequest(), ghl_settings)

    assert len(config["tools"]) == 24
    assert config["tool_choice"] == "auto"


def test_session_config_attaches_essential_tools_on_request(ghl_settings):
    config = build_session_config(TokenRequest(essential_tools_only=True), ghl_settings)

    assert len(config["tools"]) == 15


def test_session_config_respects_disabled_tools(ghl_settings):
    config = build_session_config(TokenRequest(enable_ghl_tools=False), ghl_settings)

    assert "tools" not in config


# ==================== TOKEN ENDPOINT ====================


@respx.mock
def test_token_returns_ephemeral_token(client):
    route = respx.post(OPENAI_SESSIONS_URL).mock(return_value=httpx.Response(200, json=SESSION_OK))

    response = client.post("/api/realtime/token", json={"voice": "echo"})

    assert response.status_code == 200
    assert response.json() == {
        "token": "ek_test_123",
        "expires_at": 1_700_000_060,
        "model": "gpt-4o-realtime-preview-2024-12-17",
        "voice": "echo",
    }
    sent = route.calls.last.request
    assert sent.headers["Authorization"] == "Bearer sk-test"
    body = json.loads(sent.content)
    assert body["voice"] == "echo"
    assert body["turn_detection"]["type"] == "server_vad"


@respx.mock
def test_token_reports_openai_errors_as_bad_gateway(client):
    respx.post(OPENAI_SESSIONS_URL).mock(return_value=httpx.Response(401, text="bad key"))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 502
    assert "bad key" in response.json()["detail"]


@respx.mock
def test_token_rejects_a_response_without_a_secret(client):
    respx.post(OPENAI_SESSIONS_URL).mock(return_value=httpx.Response(200, json={}))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 502
    assert response.json()["detail"] == "Invalid response from OpenAI API"


@respx.mock
def test_token_reports_network_failures_as_unavailable(client):
    respx.post(OPENAI_SESSIONS_URL).mock(side_effect=httpx.ConnectError("connection refused"))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 503
    assert "connection refused" in response.json()["detail"]


# ==================== CONFIG AND STATUS ====================


def test_config_lists_voices_and_defaults(client):
    response = client.get("/api/config")

    assert response.status_code == 200
    data = response.json()
    assert data["voices"] == ["alloy", "echo", "fable", "onyx", "nova", "shimmer"]
    assert data["default_voice"] == "alloy"
    assert data["vad_settings"] == {
        "threshold": 0.5,
        "prefix_padding_ms": 300,
        "silence_duration_ms": 500,
    }
    assert data["ghl_enabled"] is False
    assert data["ghl_tools_count"] == 24


def test_ghl_status_without_credentials(client):
    assert client.get("/api/ghl/status").json() == {
        "configured": False,
        "location_id": None,
        "available_functions": 0,
    }


def test_ghl_status_with_credentials(ghl_client):
    assert ghl_client.get("/api/ghl/status").json() == {
        "configured": True,
        "location_id": "loc-123",
        "available_functions": 24,
    }


# ==================== GHL EXECUTION ====================


def test_execute_requires_ghl_credentials(client, ghl_recorder):
    response = client.post(
        "/api/ghl/execute", json={"function_name": "get_calendars", "arguments": {}}
    )

    assert response.status_code == 503
    assert ghl_recorder.calls == []


def test_execute_runs_the_tool_and_echoes_the_call_id(ghl_client, ghl_recorder):
    response = ghl_client.post(
        "/api/ghl/execute",
        json={
            "function_name": "search_contacts",
            "arguments": {"query": "Ada"},
            "call_id": "call_42",
        },
    )

    assert response.status_code == 200
    assert response.json() == {
        "success": True,
        "call_id": "call_42",
        "result": {"success": True, "method": "search_contacts"},
    }
    assert ghl_recorder.calls == [("search_contacts", ("Ada",), {})]


def test_execute_reports_a_missing_argument_as_a_failed_call(ghl_client, ghl_recorder):
    response = ghl_client.post(
        "/api/ghl/execute",
        json={"function_name": "get_contact_details", "arguments": {}, "call_id": "call_7"},
    )

    assert response.status_code == 200
    assert response.json() == {"success": False, "call_id": "call_7", "error": "'contact_id'"}
    assert ghl_recorder.calls == []


def test_execute_returns_an_error_result_for_unknown_functions(ghl_client):
    response = ghl_client.post(
        "/api/ghl/execute", json={"function_name": "launch_rocket", "arguments": {}}
    )

    assert response.json() == {
        "success": True,
        "call_id": None,
        "result": {"error": "Unknown function: launch_rocket"},
    }
