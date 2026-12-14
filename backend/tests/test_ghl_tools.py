"""Tool definitions and the dispatch from a model's function call to the GHL service."""

import pytest

from ghl_tools import (
    TOOL_HANDLERS,
    execute_tool,
    get_all_ghl_tools,
    get_sales_essential_tools,
)
from tests.conftest import RecordingGHLService

ALL_TOOLS = get_all_ghl_tools()
PLACEHOLDERS = {"string": "x", "number": 1, "array": ["x"]}


def test_tool_names_are_unique():
    names = [tool["name"] for tool in ALL_TOOLS]

    assert len(names) == len(set(names)) == 24


def test_every_tool_has_a_handler_and_every_handler_a_tool():
    assert set(TOOL_HANDLERS) == {tool["name"] for tool in ALL_TOOLS}


def test_essential_tools_are_a_subset_of_all_tools():
    essential = get_sales_essential_tools()

    assert len(essential) == 15
    assert all(tool in ALL_TOOLS for tool in essential)


@pytest.mark.parametrize("tool", ALL_TOOLS, ids=lambda tool: tool["name"])
def test_tool_schema_is_well_formed(tool):
    assert tool["type"] == "function"
    assert tool["description"]
    parameters = tool["parameters"]
    assert parameters["type"] == "object"
    assert set(parameters["required"]) <= set(parameters["properties"])
    for spec in parameters["properties"].values():
        assert spec["type"] in PLACEHOLDERS
        assert spec["description"]


@pytest.mark.anyio
@pytest.mark.parametrize("tool", ALL_TOOLS, ids=lambda tool: tool["name"])
async def test_required_arguments_are_enough_to_run_each_tool(tool):
    """A handler must not read an argument its schema lets the model leave out."""
    properties = tool["parameters"]["properties"]
    args = {name: PLACEHOLDERS[properties[name]["type"]] for name in tool["parameters"]["required"]}
    ghl = RecordingGHLService()

    result = await execute_tool(ghl, tool["name"], args)

    assert result["success"] is True
    assert len(ghl.calls) == 1


@pytest.mark.anyio
@pytest.mark.parametrize(
    ("name", "args", "expected_call"),
    [
        ("search_contacts", {}, ("search_contacts", ("",), {})),
        (
            "get_available_slots",
            {"calendar_id": "cal", "start_date": "2025-01-15"},
            (
                "get_available_slots",
                (),
                {
                    "calendar_id": "cal",
                    "start_date": "2025-01-15",
                    "end_date": None,
                    "timezone": "America/New_York",
                },
            ),
        ),
        (
            "search_opportunities",
            {"query": "Acme"},
            (
                "search_opportunities",
                (),
                {"query": "Acme", "pipeline_id": None, "stage_id": None, "status": "open"},
            ),
        ),
        ("get_tasks", {}, ("get_tasks", (), {"contact_id": None})),
        (
            "add_contact_tag",
            {"contact_id": "c1", "tags": ["vip"]},
            ("add_contact_tag", (), {"contact_id": "c1", "tags": ["vip"]}),
        ),
    ],
)
async def test_handlers_fill_in_the_documented_defaults(name, args, expected_call):
    ghl = RecordingGHLService()

    await execute_tool(ghl, name, args)

    assert ghl.calls == [expected_call]


@pytest.mark.anyio
async def test_unknown_tool_returns_an_error_payload():
    ghl = RecordingGHLService()

    assert await execute_tool(ghl, "launch_rocket", {}) == {
        "error": "Unknown function: launch_rocket"
    }
    assert ghl.calls == []


@pytest.mark.anyio
async def test_missing_required_argument_raises_key_error():
    with pytest.raises(KeyError, match="contact_id"):
        await execute_tool(RecordingGHLService(), "send_sms", {"message": "hi"})
