"""HTTP API tests. OpenAI is mocked with respx; GoHighLevel with a recording stand-in."""

import json
from email import policy
from email.parser import BytesParser

import httpx
import pytest
import respx

from config import DEFAULT_INSTRUCTIONS
from main import SessionRequest, build_session_config, cors_origins
from tests.conftest import make_settings

OPENAI_CALLS_URL = "https://api.openai.com/v1/realtime/calls"
OPENAI_CLIENT_SECRETS_URL = "https://api.openai.com/v1/realtime/client_secrets"
SECRET_OK = {"value": "ek_test_123", "expires_at": 1_700_000_600, "session": {"type": "realtime"}}
OFFER = "v=0\r\no=- 4611731400430051336 2 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\n"
ANSWER = "v=0\r\no=- 7398151735217466387 1 IN IP4 0.0.0.0\r\ns=-\r\nt=0 0\r\n"


def multipart_fields(request: httpx.Request) -> dict[str, tuple[str, str]]:
    """Map each field of a multipart/form-data request to its content type and value."""
    head = f"Content-Type: {request.headers['Content-Type']}\r\n\r\n".encode()
    message = BytesParser(policy=policy.default).parsebytes(head + request.content)
    return {
        part.get_param("name", header="content-disposition"): (
            part.get_content_type(),
            part.get_payload(decode=True).decode(),
        )
        for part in message.iter_parts()
    }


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
    config = build_session_config(SessionRequest(), make_settings())

    assert config == {
        "type": "realtime",
        "model": "gpt-realtime-2.1",
        "instructions": DEFAULT_INSTRUCTIONS,
        "audio": {
            "input": {
                "transcription": {"model": "whisper-1"},
                "turn_detection": {
                    "type": "server_vad",
                    "threshold": 0.5,
                    "prefix_padding_ms": 300,
                    "silence_duration_ms": 500,
                },
            },
            "output": {"voice": "alloy"},
        },
    }


def test_session_config_prefers_requested_voice_and_instructions():
    request = SessionRequest(voice="marin", instructions="Answer in Italian.")

    config = build_session_config(request, make_settings())

    assert config["audio"]["output"]["voice"] == "marin"
    assert config["instructions"] == "Answer in Italian."


def test_session_config_has_no_tools_without_ghl_credentials():
    config = build_session_config(SessionRequest(enable_ghl_tools=True), make_settings())

    assert "tools" not in config
    assert "tool_choice" not in config


def test_session_config_attaches_all_tools_when_ghl_is_configured(ghl_settings):
    config = build_session_config(SessionRequest(), ghl_settings)

    assert len(config["tools"]) == 24
    assert config["tool_choice"] == "auto"


def test_session_config_attaches_essential_tools_on_request(ghl_settings):
    config = build_session_config(SessionRequest(essential_tools_only=True), ghl_settings)

    assert len(config["tools"]) == 15


def test_session_config_respects_disabled_tools(ghl_settings):
    config = build_session_config(SessionRequest(enable_ghl_tools=False), ghl_settings)

    assert "tools" not in config


# ==================== SESSION ENDPOINT ====================


@respx.mock
def test_session_forwards_the_offer_and_returns_the_answer(client):
    route = respx.post(OPENAI_CALLS_URL).mock(return_value=httpx.Response(201, text=ANSWER))

    response = client.post(
        "/api/realtime/session",
        params={"voice": "marin", "instructions": "Answer in Italian."},
        content=OFFER,
        headers={"Content-Type": "application/sdp"},
    )

    assert response.status_code == 201
    assert response.headers["Content-Type"] == "application/sdp"
    assert response.text == ANSWER
    sent = route.calls.last.request
    assert sent.headers["Authorization"] == "Bearer sk-test"
    fields = multipart_fields(sent)
    assert fields["sdp"] == ("application/sdp", OFFER)
    content_type, session = fields["session"]
    assert content_type == "application/json"
    assert json.loads(session) == build_session_config(
        SessionRequest(voice="marin", instructions="Answer in Italian."), make_settings()
    )


@respx.mock
def test_session_gives_the_model_the_crm_tools(ghl_client):
    route = respx.post(OPENAI_CALLS_URL).mock(return_value=httpx.Response(201, text=ANSWER))

    ghl_client.post("/api/realtime/session", content=OFFER)

    session = json.loads(multipart_fields(route.calls.last.request)["session"][1])
    assert len(session["tools"]) == 24
    assert session["tool_choice"] == "auto"


@respx.mock
def test_session_rejects_a_body_that_is_not_an_sdp_offer(client):
    response = client.post("/api/realtime/session", content="hello")

    assert response.status_code == 400


@respx.mock
def test_session_reports_openai_errors_as_bad_gateway(client):
    respx.post(OPENAI_CALLS_URL).mock(return_value=httpx.Response(400, text="unknown voice"))

    response = client.post("/api/realtime/session", content=OFFER)

    assert response.status_code == 502
    assert "unknown voice" in response.json()["detail"]


@respx.mock
def test_session_reports_network_failures_as_unavailable(client):
    respx.post(OPENAI_CALLS_URL).mock(side_effect=httpx.ConnectError("connection refused"))

    response = client.post("/api/realtime/session", content=OFFER)

    assert response.status_code == 503
    assert "connection refused" in response.json()["detail"]


# ==================== TOKEN ENDPOINT ====================


@respx.mock
def test_token_returns_ephemeral_token(client):
    route = respx.post(OPENAI_CLIENT_SECRETS_URL).mock(
        return_value=httpx.Response(200, json=SECRET_OK)
    )

    response = client.post("/api/realtime/token", json={"voice": "echo"})

    assert response.status_code == 200
    assert response.json() == {
        "token": "ek_test_123",
        "expires_at": 1_700_000_600,
        "model": "gpt-realtime-2.1",
        "voice": "echo",
    }
    sent = route.calls.last.request
    assert sent.headers["Authorization"] == "Bearer sk-test"
    session = json.loads(sent.content)["session"]
    assert session["audio"]["output"]["voice"] == "echo"
    assert session["audio"]["input"]["turn_detection"]["type"] == "server_vad"


@respx.mock
def test_token_reports_openai_errors_as_bad_gateway(client):
    respx.post(OPENAI_CLIENT_SECRETS_URL).mock(return_value=httpx.Response(401, text="bad key"))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 502
    assert "bad key" in response.json()["detail"]


@respx.mock
def test_token_rejects_a_response_without_a_secret(client):
    respx.post(OPENAI_CLIENT_SECRETS_URL).mock(return_value=httpx.Response(200, json={}))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 502
    assert response.json()["detail"] == "Invalid response from OpenAI API"


@respx.mock
def test_token_reports_network_failures_as_unavailable(client):
    respx.post(OPENAI_CLIENT_SECRETS_URL).mock(side_effect=httpx.ConnectError("connection refused"))

    response = client.post("/api/realtime/token", json={})

    assert response.status_code == 503
    assert "connection refused" in response.json()["detail"]


# ==================== CONFIG AND STATUS ====================


def test_config_lists_voices_and_defaults(client):
    response = client.get("/api/config")

    assert response.status_code == 200
    data = response.json()
    assert data["voices"] == [
        "alloy",
        "ash",
        "ballad",
        "coral",
        "echo",
        "sage",
        "shimmer",
        "verse",
        "marin",
        "cedar",
    ]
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
