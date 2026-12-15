"""GoHighLevel tools exposed to the OpenAI Realtime model.

Each tool has two halves:

- a JSON-schema definition, sent to OpenAI in the session config so the model knows the tool
  exists and which arguments it takes;
- a handler in `TOOL_HANDLERS`, which maps the arguments the model chose onto a `GHLService`
  call when the app forwards a function call to `POST /api/ghl/execute`.
"""

from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from ghl_service import GHLService

Tool = dict[str, Any]

DEFAULT_TIMEZONE = "America/New_York"
OPPORTUNITY_STATUSES = ["open", "won", "lost", "abandoned"]


def _function(
    name: str,
    description: str,
    properties: dict[str, Any] | None = None,
    required: list[str] | None = None,
) -> Tool:
    return {
        "type": "function",
        "name": name,
        "description": description,
        "parameters": {
            "type": "object",
            "properties": properties or {},
            "required": required or [],
        },
    }


def _string(description: str) -> dict[str, Any]:
    return {"type": "string", "description": description}


def _number(description: str) -> dict[str, Any]:
    return {"type": "number", "description": description}


def _string_list(description: str) -> dict[str, Any]:
    return {"type": "array", "items": {"type": "string"}, "description": description}


def _status(description: str) -> dict[str, Any]:
    return {"type": "string", "enum": list(OPPORTUNITY_STATUSES), "description": description}


# ==================== CONTACTS ====================

SEARCH_CONTACTS = _function(
    "search_contacts",
    "Search for contacts in the CRM by name, email, or phone number. "
    "Use this to find a customer or lead before taking any action on their account.",
    {"query": _string("Search term - can be a name, email address, or phone number")},
    required=["query"],
)

GET_CONTACT_DETAILS = _function(
    "get_contact_details",
    "Get detailed information about a specific contact including their email, phone, "
    "company, tags, and custom fields.",
    {"contact_id": _string("The unique ID of the contact")},
    required=["contact_id"],
)

CREATE_CONTACT = _function(
    "create_contact",
    "Create a new contact/lead in the CRM. At minimum, a first name is required.",
    {
        "first_name": _string("Contact's first name"),
        "last_name": _string("Contact's last name"),
        "email": _string("Contact's email address"),
        "phone": _string("Contact's phone number (include country code, e.g., +1)"),
        "company": _string("Contact's company name"),
        "tags": _string_list("Tags to apply to the contact (e.g., 'hot-lead', 'referral')"),
    },
    required=["first_name"],
)

UPDATE_CONTACT = _function(
    "update_contact",
    "Update an existing contact's information. "
    "You must have the contact_id from a previous search.",
    {
        "contact_id": _string("The unique ID of the contact to update"),
        "first_name": _string("New first name"),
        "last_name": _string("New last name"),
        "email": _string("New email address"),
        "phone": _string("New phone number"),
        "company": _string("New company name"),
    },
    required=["contact_id"],
)

ADD_CONTACT_TAG = _function(
    "add_contact_tag",
    "Add one or more tags to a contact. Tags are useful for segmentation and automation triggers.",
    {
        "contact_id": _string("The unique ID of the contact"),
        "tags": _string_list("List of tags to add (e.g., ['qualified', 'demo-scheduled'])"),
    },
    required=["contact_id", "tags"],
)

# ==================== CALENDARS ====================

GET_CALENDARS = _function(
    "get_calendars",
    "Get a list of all available calendars. "
    "Use this to find the calendar ID needed for booking appointments.",
)

GET_AVAILABLE_SLOTS = _function(
    "get_available_slots",
    "Check available appointment slots on a calendar for a specific date or date range.",
    {
        "calendar_id": _string("The calendar ID to check availability for"),
        "start_date": _string("Start date in YYYY-MM-DD format (e.g., '2025-01-15')"),
        "end_date": _string(
            "End date in YYYY-MM-DD format. Defaults to start_date if not provided."
        ),
        "timezone": _string(
            "Timezone for the slots (e.g., 'America/New_York', 'America/Los_Angeles'). "
            "Defaults to America/New_York."
        ),
    },
    required=["calendar_id", "start_date"],
)

BOOK_APPOINTMENT = _function(
    "book_appointment",
    "Book an appointment for a contact on a specific calendar. "
    "Requires the calendar_id, contact_id, and appointment times.",
    {
        "calendar_id": _string("The calendar ID to book on"),
        "contact_id": _string("The contact ID to book the appointment for"),
        "start_time": _string("Start time in ISO 8601 format (e.g., '2025-01-15T10:00:00-05:00')"),
        "end_time": _string("End time in ISO 8601 format (e.g., '2025-01-15T11:00:00-05:00')"),
        "title": _string("Title/name of the appointment (e.g., 'Discovery Call', 'Demo Meeting')"),
        "timezone": _string("Timezone (e.g., 'America/New_York'). Defaults to America/New_York."),
        "notes": _string("Optional notes for the appointment"),
    },
    required=["calendar_id", "contact_id", "start_time", "end_time", "title"],
)

GET_APPOINTMENTS = _function(
    "get_appointments",
    "Get upcoming appointments. Can filter by calendar, contact, or date range.",
    {
        "calendar_id": _string("Filter by calendar ID"),
        "contact_id": _string("Filter by contact ID"),
        "start_date": _string("Start date filter in YYYY-MM-DD format"),
        "end_date": _string("End date filter in YYYY-MM-DD format"),
    },
)

RESCHEDULE_APPOINTMENT = _function(
    "reschedule_appointment",
    "Reschedule an existing appointment to a new time.",
    {
        "appointment_id": _string("The appointment ID to reschedule"),
        "new_start_time": _string("New start time in ISO 8601 format"),
        "new_end_time": _string("New end time in ISO 8601 format"),
    },
    required=["appointment_id", "new_start_time", "new_end_time"],
)

CANCEL_APPOINTMENT = _function(
    "cancel_appointment",
    "Cancel an existing appointment.",
    {"appointment_id": _string("The appointment ID to cancel")},
    required=["appointment_id"],
)

# ==================== PIPELINE ====================

GET_PIPELINES = _function(
    "get_pipelines",
    "Get all sales pipelines and their stages. "
    "Use this to find pipeline and stage IDs for creating or updating opportunities.",
)

SEARCH_OPPORTUNITIES = _function(
    "search_opportunities",
    "Search for deals/opportunities in the sales pipeline. "
    "Can filter by status, pipeline, or stage.",
    {
        "query": _string("Search term (opportunity name or contact name)"),
        "pipeline_id": _string("Filter by pipeline ID"),
        "stage_id": _string("Filter by stage ID"),
        "status": _status("Filter by status. Defaults to 'open'."),
    },
)

GET_OPPORTUNITY_DETAILS = _function(
    "get_opportunity_details",
    "Get detailed information about a specific opportunity/deal.",
    {"opportunity_id": _string("The opportunity ID")},
    required=["opportunity_id"],
)

CREATE_OPPORTUNITY = _function(
    "create_opportunity",
    "Create a new opportunity/deal in the sales pipeline.",
    {
        "pipeline_id": _string("The pipeline ID to create the opportunity in"),
        "stage_id": _string("The initial stage ID for the opportunity"),
        "contact_id": _string("The contact ID associated with this opportunity"),
        "name": _string("Name/title for the opportunity (e.g., 'Enterprise Software Deal')"),
        "value": _number("Monetary value of the deal"),
    },
    required=["pipeline_id", "stage_id", "contact_id", "name"],
)

UPDATE_OPPORTUNITY_STAGE = _function(
    "update_opportunity_stage",
    "Move an opportunity to a different stage in the pipeline.",
    {
        "opportunity_id": _string("The opportunity ID to update"),
        "stage_id": _string("The new stage ID to move the opportunity to"),
    },
    required=["opportunity_id", "stage_id"],
)

UPDATE_OPPORTUNITY_STATUS = _function(
    "update_opportunity_status",
    "Update the status of an opportunity (mark as won, lost, etc.).",
    {
        "opportunity_id": _string("The opportunity ID to update"),
        "status": _status("The new status"),
    },
    required=["opportunity_id", "status"],
)

UPDATE_OPPORTUNITY_VALUE = _function(
    "update_opportunity_value",
    "Update the monetary value of an opportunity.",
    {
        "opportunity_id": _string("The opportunity ID to update"),
        "value": _number("The new monetary value"),
    },
    required=["opportunity_id", "value"],
)

# ==================== TASKS ====================

CREATE_TASK = _function(
    "create_task",
    "Create a follow-up task for a contact. "
    "Great for scheduling callbacks, follow-ups, or reminders.",
    {
        "contact_id": _string("The contact ID to create the task for"),
        "title": _string("Task title (e.g., 'Follow up call', 'Send proposal')"),
        "due_date": _string("Due date in ISO 8601 format (e.g., '2025-01-15T14:00:00Z')"),
        "description": _string("Additional details or notes for the task"),
    },
    required=["contact_id", "title", "due_date"],
)

GET_TASKS = _function(
    "get_tasks",
    "Get pending tasks. Can filter by contact.",
    {"contact_id": _string("Filter tasks by contact ID")},
)

COMPLETE_TASK = _function(
    "complete_task",
    "Mark a task as completed.",
    {
        "contact_id": _string("The contact ID the task belongs to"),
        "task_id": _string("The task ID to complete"),
    },
    required=["contact_id", "task_id"],
)

# ==================== MESSAGING ====================

SEND_SMS = _function(
    "send_sms",
    "Send an SMS text message to a contact. The contact must have a phone number on file.",
    {
        "contact_id": _string("The contact ID to send the SMS to"),
        "message": _string("The message content to send"),
    },
    required=["contact_id", "message"],
)

SEND_EMAIL = _function(
    "send_email",
    "Send an email to a contact. The contact must have an email address on file.",
    {
        "contact_id": _string("The contact ID to send the email to"),
        "subject": _string("Email subject line"),
        "body": _string("Email body content"),
    },
    required=["contact_id", "subject", "body"],
)

GET_CONVERSATIONS = _function(
    "get_conversations",
    "Get recent conversations/messages. Can filter by contact.",
    {
        "contact_id": _string(
            "Filter by contact ID to see conversation history with a specific contact"
        )
    },
)


def get_all_ghl_tools() -> list[Tool]:
    """Return every GoHighLevel tool definition, for the OpenAI session config."""
    return [
        # Contacts
        SEARCH_CONTACTS,
        GET_CONTACT_DETAILS,
        CREATE_CONTACT,
        UPDATE_CONTACT,
        ADD_CONTACT_TAG,
        # Calendars
        GET_CALENDARS,
        GET_AVAILABLE_SLOTS,
        BOOK_APPOINTMENT,
        GET_APPOINTMENTS,
        RESCHEDULE_APPOINTMENT,
        CANCEL_APPOINTMENT,
        # Pipeline
        GET_PIPELINES,
        SEARCH_OPPORTUNITIES,
        GET_OPPORTUNITY_DETAILS,
        CREATE_OPPORTUNITY,
        UPDATE_OPPORTUNITY_STAGE,
        UPDATE_OPPORTUNITY_STATUS,
        UPDATE_OPPORTUNITY_VALUE,
        # Tasks
        CREATE_TASK,
        GET_TASKS,
        COMPLETE_TASK,
        # Messaging
        SEND_SMS,
        SEND_EMAIL,
        GET_CONVERSATIONS,
    ]


def get_sales_essential_tools() -> list[Tool]:
    """Return a smaller set of the tools a sales rep uses most, for a simpler session."""
    return [
        SEARCH_CONTACTS,
        GET_CONTACT_DETAILS,
        CREATE_CONTACT,
        ADD_CONTACT_TAG,
        GET_CALENDARS,
        GET_AVAILABLE_SLOTS,
        BOOK_APPOINTMENT,
        GET_APPOINTMENTS,
        GET_PIPELINES,
        SEARCH_OPPORTUNITIES,
        UPDATE_OPPORTUNITY_STAGE,
        UPDATE_OPPORTUNITY_STATUS,
        CREATE_TASK,
        GET_TASKS,
        SEND_SMS,
    ]


# ==================== EXECUTION ====================

ToolArgs = dict[str, Any]
ToolHandler = Callable[["GHLService", ToolArgs], Awaitable[dict[str, Any]]]

TOOL_HANDLERS: dict[str, ToolHandler] = {
    # Contacts
    "search_contacts": lambda ghl, args: ghl.search_contacts(args.get("query", "")),
    "get_contact_details": lambda ghl, args: ghl.get_contact_details(args["contact_id"]),
    "create_contact": lambda ghl, args: ghl.create_contact(
        first_name=args["first_name"],
        last_name=args.get("last_name"),
        email=args.get("email"),
        phone=args.get("phone"),
        company=args.get("company"),
        tags=args.get("tags"),
    ),
    "update_contact": lambda ghl, args: ghl.update_contact(
        contact_id=args["contact_id"],
        first_name=args.get("first_name"),
        last_name=args.get("last_name"),
        email=args.get("email"),
        phone=args.get("phone"),
        company=args.get("company"),
    ),
    "add_contact_tag": lambda ghl, args: ghl.add_contact_tag(
        contact_id=args["contact_id"], tags=args["tags"]
    ),
    # Calendars
    "get_calendars": lambda ghl, args: ghl.get_calendars(),
    "get_available_slots": lambda ghl, args: ghl.get_available_slots(
        calendar_id=args["calendar_id"],
        start_date=args["start_date"],
        end_date=args.get("end_date"),
        timezone=args.get("timezone", DEFAULT_TIMEZONE),
    ),
    "book_appointment": lambda ghl, args: ghl.book_appointment(
        calendar_id=args["calendar_id"],
        contact_id=args["contact_id"],
        start_time=args["start_time"],
        end_time=args["end_time"],
        title=args["title"],
        timezone=args.get("timezone", DEFAULT_TIMEZONE),
        notes=args.get("notes"),
    ),
    "get_appointments": lambda ghl, args: ghl.get_appointments(
        calendar_id=args.get("calendar_id"),
        contact_id=args.get("contact_id"),
        start_date=args.get("start_date"),
        end_date=args.get("end_date"),
    ),
    "reschedule_appointment": lambda ghl, args: ghl.reschedule_appointment(
        appointment_id=args["appointment_id"],
        new_start_time=args["new_start_time"],
        new_end_time=args["new_end_time"],
    ),
    "cancel_appointment": lambda ghl, args: ghl.cancel_appointment(args["appointment_id"]),
    # Pipeline
    "get_pipelines": lambda ghl, args: ghl.get_pipelines(),
    "search_opportunities": lambda ghl, args: ghl.search_opportunities(
        query=args.get("query"),
        pipeline_id=args.get("pipeline_id"),
        stage_id=args.get("stage_id"),
        status=args.get("status", "open"),
    ),
    "get_opportunity_details": lambda ghl, args: ghl.get_opportunity_details(
        args["opportunity_id"]
    ),
    "create_opportunity": lambda ghl, args: ghl.create_opportunity(
        pipeline_id=args["pipeline_id"],
        stage_id=args["stage_id"],
        contact_id=args["contact_id"],
        name=args["name"],
        value=args.get("value"),
    ),
    "update_opportunity_stage": lambda ghl, args: ghl.update_opportunity_stage(
        opportunity_id=args["opportunity_id"], stage_id=args["stage_id"]
    ),
    "update_opportunity_status": lambda ghl, args: ghl.update_opportunity_status(
        opportunity_id=args["opportunity_id"], status=args["status"]
    ),
    "update_opportunity_value": lambda ghl, args: ghl.update_opportunity_value(
        opportunity_id=args["opportunity_id"], value=args["value"]
    ),
    # Tasks
    "create_task": lambda ghl, args: ghl.create_task(
        contact_id=args["contact_id"],
        title=args["title"],
        due_date=args["due_date"],
        description=args.get("description"),
    ),
    "get_tasks": lambda ghl, args: ghl.get_tasks(contact_id=args.get("contact_id")),
    "complete_task": lambda ghl, args: ghl.complete_task(
        contact_id=args["contact_id"], task_id=args["task_id"]
    ),
    # Messaging
    "send_sms": lambda ghl, args: ghl.send_sms(
        contact_id=args["contact_id"], message=args["message"]
    ),
    "send_email": lambda ghl, args: ghl.send_email(
        contact_id=args["contact_id"], subject=args["subject"], body=args["body"]
    ),
    "get_conversations": lambda ghl, args: ghl.get_conversations(contact_id=args.get("contact_id")),
}


async def execute_tool(ghl: GHLService, name: str, args: ToolArgs) -> dict[str, Any]:
    """Run the tool `name` with the arguments the model chose.

    An unknown name returns an error payload for the model to read. A missing required
    argument raises `KeyError`, which the HTTP layer reports as a failed call.
    """
    handler = TOOL_HANDLERS.get(name)
    if handler is None:
        return {"error": f"Unknown function: {name}"}
    return await handler(ghl, args)
