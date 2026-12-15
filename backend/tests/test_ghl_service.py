"""GoHighLevel client: request building, error mapping, and response shaping.

The GoHighLevel API is mocked with respx, so these tests never reach the network.
"""

import json

import httpx
import pytest
import respx

from ghl_service import NOT_CONFIGURED_ERROR, GHLService
from tests.conftest import make_settings

pytestmark = pytest.mark.anyio

BASE = "https://services.leadconnectorhq.com"


@pytest.fixture
def ghl(ghl_settings) -> GHLService:
    return GHLService(ghl_settings)


@pytest.fixture
def ghl_api():
    with respx.mock(base_url=BASE) as mock:
        yield mock


async def test_unconfigured_service_makes_no_request():
    service = GHLService(make_settings())

    with respx.mock:  # any request would fail the test as unmocked
        result = await service.get_calendars()

    assert result == {"error": NOT_CONFIGURED_ERROR}


async def test_requests_carry_auth_and_api_version(ghl, ghl_api):
    route = ghl_api.get("/calendars/").respond(json={"calendars": []})

    await ghl.get_calendars()

    request = route.calls.last.request
    assert request.headers["Authorization"] == "Bearer ghl-test-key"
    assert request.headers["Version"] == "2021-07-28"
    assert request.url.params["locationId"] == "loc-123"


@pytest.mark.parametrize(
    ("response", "expected"),
    [
        (
            httpx.Response(429),
            {"error": "Rate limit exceeded. Please try again in a moment."},
        ),
        (httpx.Response(404, text="not found"), {"error": "API error: 404"}),
        (httpx.Response(500), {"error": "API error: 500"}),
    ],
)
async def test_http_errors_become_error_payloads(ghl, ghl_api, response, expected):
    ghl_api.get("/calendars/").mock(return_value=response)

    assert await ghl.get_calendars() == expected


async def test_network_errors_become_error_payloads(ghl, ghl_api):
    ghl_api.get("/calendars/").mock(side_effect=httpx.ConnectError("no route to host"))

    assert await ghl.get_calendars() == {"error": "Network error: no route to host"}


async def test_search_contacts_shapes_results_for_voice(ghl, ghl_api):
    route = ghl_api.get("/contacts/").respond(
        json={
            "contacts": [
                {
                    "id": "c1",
                    "firstName": "Ada",
                    "lastName": "Lovelace",
                    "email": "ada@example.com",
                    "phone": "+15550100",
                    "tags": ["vip"],
                    "dnd": False,
                },
                {"id": "c2", "firstName": "Grace"},
            ]
        }
    )

    result = await ghl.search_contacts("ada")

    assert result == {
        "success": True,
        "count": 2,
        "contacts": [
            {
                "id": "c1",
                "name": "Ada Lovelace",
                "email": "ada@example.com",
                "phone": "+15550100",
                "tags": ["vip"],
            },
            {"id": "c2", "name": "Grace", "email": None, "phone": None, "tags": []},
        ],
    }
    params = route.calls.last.request.url.params
    assert params["query"] == "ada"
    assert params["limit"] == "10"


async def test_available_slots_are_flattened_and_capped_at_ten(ghl, ghl_api):
    slots = {
        "2025-01-15": [{"start": f"15T{h:02}", "end": f"15T{h + 1:02}"} for h in range(8)],
        "2025-01-16": [{"start": f"16T{h:02}", "end": f"16T{h + 1:02}"} for h in range(8)],
    }
    route = ghl_api.get("/calendars/cal-1/free-slots").respond(json={"slots": slots})

    result = await ghl.get_available_slots("cal-1", "2025-01-15")

    assert result["success"] is True
    assert result["total_slots"] == 16
    assert len(result["available_slots"]) == 10
    assert result["available_slots"][0] == {"date": "2025-01-15", "start": "15T00", "end": "15T01"}
    assert result["available_slots"][9]["date"] == "2025-01-16"
    params = route.calls.last.request.url.params
    assert params["endDate"] == "2025-01-15"  # defaults to the start date
    assert params["timezone"] == "America/New_York"


async def test_get_tasks_keeps_only_pending_tasks_by_default(ghl, ghl_api):
    ghl_api.get("/contacts/c1/tasks").respond(
        json={
            "tasks": [
                {"id": "t1", "title": "Call back", "completed": False, "contactId": "c1"},
                {"id": "t2", "title": "Send deck", "completed": True, "contactId": "c1"},
            ]
        }
    )

    result = await ghl.get_tasks(contact_id="c1")

    assert result["count"] == 1
    assert [task["id"] for task in result["tasks"]] == ["t1"]


async def test_update_contact_without_fields_makes_no_request(ghl):
    with respx.mock:
        assert await ghl.update_contact("c1") == {"error": "No fields to update"}


async def test_create_contact_sends_only_the_given_fields(ghl, ghl_api):
    route = ghl_api.post("/contacts/").respond(
        json={"contact": {"id": "c9", "firstName": "Ada", "lastName": "Lovelace"}}
    )

    result = await ghl.create_contact("Ada", last_name="Lovelace", tags=["lead"])

    assert json.loads(route.calls.last.request.content) == {
        "firstName": "Ada",
        "lastName": "Lovelace",
        "tags": ["lead"],
        "locationId": "loc-123",
        "source": "Voice Assistant",
    }
    assert result["contact_id"] == "c9"
    assert result["name"] == "Ada Lovelace"


async def test_opportunity_value_message_is_formatted_as_currency(ghl, ghl_api):
    ghl_api.put("/opportunities/o1").respond(json={})

    result = await ghl.update_opportunity_value("o1", 12500.5)

    assert result == {"success": True, "message": "Opportunity value updated to $12,500.50"}
