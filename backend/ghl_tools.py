"""
GoHighLevel Function Tool Definitions

Defines the function tools for OpenAI Realtime API function calling.
These tools enable voice-driven CRM interactions.
"""

from typing import List, Dict, Any

# ==================== CONTACT TOOLS ====================

SEARCH_CONTACTS = {
    "type": "function",
    "name": "search_contacts",
    "description": "Search for contacts in the CRM by name, email, or phone number. Use this to find a customer or lead before taking any action on their account.",
    "parameters": {
        "type": "object",
        "properties": {
            "query": {
                "type": "string",
                "description": "Search term - can be a name, email address, or phone number"
            }
        },
        "required": ["query"]
    }
}

GET_CONTACT_DETAILS = {
    "type": "function",
    "name": "get_contact_details",
    "description": "Get detailed information about a specific contact including their email, phone, company, tags, and custom fields.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The unique ID of the contact"
            }
        },
        "required": ["contact_id"]
    }
}

CREATE_CONTACT = {
    "type": "function",
    "name": "create_contact",
    "description": "Create a new contact/lead in the CRM. At minimum, a first name is required.",
    "parameters": {
        "type": "object",
        "properties": {
            "first_name": {
                "type": "string",
                "description": "Contact's first name"
            },
            "last_name": {
                "type": "string",
                "description": "Contact's last name"
            },
            "email": {
                "type": "string",
                "description": "Contact's email address"
            },
            "phone": {
                "type": "string",
                "description": "Contact's phone number (include country code, e.g., +1)"
            },
            "company": {
                "type": "string",
                "description": "Contact's company name"
            },
            "tags": {
                "type": "array",
                "items": {"type": "string"},
                "description": "Tags to apply to the contact (e.g., 'hot-lead', 'referral')"
            }
        },
        "required": ["first_name"]
    }
}

UPDATE_CONTACT = {
    "type": "function",
    "name": "update_contact",
    "description": "Update an existing contact's information. You must have the contact_id from a previous search.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The unique ID of the contact to update"
            },
            "first_name": {
                "type": "string",
                "description": "New first name"
            },
            "last_name": {
                "type": "string",
                "description": "New last name"
            },
            "email": {
                "type": "string",
                "description": "New email address"
            },
            "phone": {
                "type": "string",
                "description": "New phone number"
            },
            "company": {
                "type": "string",
                "description": "New company name"
            }
        },
        "required": ["contact_id"]
    }
}

ADD_CONTACT_TAG = {
    "type": "function",
    "name": "add_contact_tag",
    "description": "Add one or more tags to a contact. Tags are useful for segmentation and automation triggers.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The unique ID of the contact"
            },
            "tags": {
                "type": "array",
                "items": {"type": "string"},
                "description": "List of tags to add (e.g., ['qualified', 'demo-scheduled'])"
            }
        },
        "required": ["contact_id", "tags"]
    }
}

# ==================== CALENDAR TOOLS ====================

GET_CALENDARS = {
    "type": "function",
    "name": "get_calendars",
    "description": "Get a list of all available calendars. Use this to find the calendar ID needed for booking appointments.",
    "parameters": {
        "type": "object",
        "properties": {},
        "required": []
    }
}

GET_AVAILABLE_SLOTS = {
    "type": "function",
    "name": "get_available_slots",
    "description": "Check available appointment slots on a calendar for a specific date or date range.",
    "parameters": {
        "type": "object",
        "properties": {
            "calendar_id": {
                "type": "string",
                "description": "The calendar ID to check availability for"
            },
            "start_date": {
                "type": "string",
                "description": "Start date in YYYY-MM-DD format (e.g., '2025-01-15')"
            },
            "end_date": {
                "type": "string",
                "description": "End date in YYYY-MM-DD format. Defaults to start_date if not provided."
            },
            "timezone": {
                "type": "string",
                "description": "Timezone for the slots (e.g., 'America/New_York', 'America/Los_Angeles'). Defaults to America/New_York."
            }
        },
        "required": ["calendar_id", "start_date"]
    }
}

BOOK_APPOINTMENT = {
    "type": "function",
    "name": "book_appointment",
    "description": "Book an appointment for a contact on a specific calendar. Requires the calendar_id, contact_id, and appointment times.",
    "parameters": {
        "type": "object",
        "properties": {
            "calendar_id": {
                "type": "string",
                "description": "The calendar ID to book on"
            },
            "contact_id": {
                "type": "string",
                "description": "The contact ID to book the appointment for"
            },
            "start_time": {
                "type": "string",
                "description": "Start time in ISO 8601 format (e.g., '2025-01-15T10:00:00-05:00')"
            },
            "end_time": {
                "type": "string",
                "description": "End time in ISO 8601 format (e.g., '2025-01-15T11:00:00-05:00')"
            },
            "title": {
                "type": "string",
                "description": "Title/name of the appointment (e.g., 'Discovery Call', 'Demo Meeting')"
            },
            "timezone": {
                "type": "string",
                "description": "Timezone (e.g., 'America/New_York'). Defaults to America/New_York."
            },
            "notes": {
                "type": "string",
                "description": "Optional notes for the appointment"
            }
        },
        "required": ["calendar_id", "contact_id", "start_time", "end_time", "title"]
    }
}

GET_APPOINTMENTS = {
    "type": "function",
    "name": "get_appointments",
    "description": "Get upcoming appointments. Can filter by calendar, contact, or date range.",
    "parameters": {
        "type": "object",
        "properties": {
            "calendar_id": {
                "type": "string",
                "description": "Filter by calendar ID"
            },
            "contact_id": {
                "type": "string",
                "description": "Filter by contact ID"
            },
            "start_date": {
                "type": "string",
                "description": "Start date filter in YYYY-MM-DD format"
            },
            "end_date": {
                "type": "string",
                "description": "End date filter in YYYY-MM-DD format"
            }
        },
        "required": []
    }
}

RESCHEDULE_APPOINTMENT = {
    "type": "function",
    "name": "reschedule_appointment",
    "description": "Reschedule an existing appointment to a new time.",
    "parameters": {
        "type": "object",
        "properties": {
            "appointment_id": {
                "type": "string",
                "description": "The appointment ID to reschedule"
            },
            "new_start_time": {
                "type": "string",
                "description": "New start time in ISO 8601 format"
            },
            "new_end_time": {
                "type": "string",
                "description": "New end time in ISO 8601 format"
            }
        },
        "required": ["appointment_id", "new_start_time", "new_end_time"]
    }
}

CANCEL_APPOINTMENT = {
    "type": "function",
    "name": "cancel_appointment",
    "description": "Cancel an existing appointment.",
    "parameters": {
        "type": "object",
        "properties": {
            "appointment_id": {
                "type": "string",
                "description": "The appointment ID to cancel"
            }
        },
        "required": ["appointment_id"]
    }
}

# ==================== PIPELINE/OPPORTUNITY TOOLS ====================

GET_PIPELINES = {
    "type": "function",
    "name": "get_pipelines",
    "description": "Get all sales pipelines and their stages. Use this to find pipeline and stage IDs for creating or updating opportunities.",
    "parameters": {
        "type": "object",
        "properties": {},
        "required": []
    }
}

SEARCH_OPPORTUNITIES = {
    "type": "function",
    "name": "search_opportunities",
    "description": "Search for deals/opportunities in the sales pipeline. Can filter by status, pipeline, or stage.",
    "parameters": {
        "type": "object",
        "properties": {
            "query": {
                "type": "string",
                "description": "Search term (opportunity name or contact name)"
            },
            "pipeline_id": {
                "type": "string",
                "description": "Filter by pipeline ID"
            },
            "stage_id": {
                "type": "string",
                "description": "Filter by stage ID"
            },
            "status": {
                "type": "string",
                "enum": ["open", "won", "lost", "abandoned"],
                "description": "Filter by status. Defaults to 'open'."
            }
        },
        "required": []
    }
}

GET_OPPORTUNITY_DETAILS = {
    "type": "function",
    "name": "get_opportunity_details",
    "description": "Get detailed information about a specific opportunity/deal.",
    "parameters": {
        "type": "object",
        "properties": {
            "opportunity_id": {
                "type": "string",
                "description": "The opportunity ID"
            }
        },
        "required": ["opportunity_id"]
    }
}

CREATE_OPPORTUNITY = {
    "type": "function",
    "name": "create_opportunity",
    "description": "Create a new opportunity/deal in the sales pipeline.",
    "parameters": {
        "type": "object",
        "properties": {
            "pipeline_id": {
                "type": "string",
                "description": "The pipeline ID to create the opportunity in"
            },
            "stage_id": {
                "type": "string",
                "description": "The initial stage ID for the opportunity"
            },
            "contact_id": {
                "type": "string",
                "description": "The contact ID associated with this opportunity"
            },
            "name": {
                "type": "string",
                "description": "Name/title for the opportunity (e.g., 'Enterprise Software Deal')"
            },
            "value": {
                "type": "number",
                "description": "Monetary value of the deal"
            }
        },
        "required": ["pipeline_id", "stage_id", "contact_id", "name"]
    }
}

UPDATE_OPPORTUNITY_STAGE = {
    "type": "function",
    "name": "update_opportunity_stage",
    "description": "Move an opportunity to a different stage in the pipeline.",
    "parameters": {
        "type": "object",
        "properties": {
            "opportunity_id": {
                "type": "string",
                "description": "The opportunity ID to update"
            },
            "stage_id": {
                "type": "string",
                "description": "The new stage ID to move the opportunity to"
            }
        },
        "required": ["opportunity_id", "stage_id"]
    }
}

UPDATE_OPPORTUNITY_STATUS = {
    "type": "function",
    "name": "update_opportunity_status",
    "description": "Update the status of an opportunity (mark as won, lost, etc.).",
    "parameters": {
        "type": "object",
        "properties": {
            "opportunity_id": {
                "type": "string",
                "description": "The opportunity ID to update"
            },
            "status": {
                "type": "string",
                "enum": ["open", "won", "lost", "abandoned"],
                "description": "The new status"
            }
        },
        "required": ["opportunity_id", "status"]
    }
}

UPDATE_OPPORTUNITY_VALUE = {
    "type": "function",
    "name": "update_opportunity_value",
    "description": "Update the monetary value of an opportunity.",
    "parameters": {
        "type": "object",
        "properties": {
            "opportunity_id": {
                "type": "string",
                "description": "The opportunity ID to update"
            },
            "value": {
                "type": "number",
                "description": "The new monetary value"
            }
        },
        "required": ["opportunity_id", "value"]
    }
}

# ==================== TASK TOOLS ====================

CREATE_TASK = {
    "type": "function",
    "name": "create_task",
    "description": "Create a follow-up task for a contact. Great for scheduling callbacks, follow-ups, or reminders.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The contact ID to create the task for"
            },
            "title": {
                "type": "string",
                "description": "Task title (e.g., 'Follow up call', 'Send proposal')"
            },
            "due_date": {
                "type": "string",
                "description": "Due date in ISO 8601 format (e.g., '2025-01-15T14:00:00Z')"
            },
            "description": {
                "type": "string",
                "description": "Additional details or notes for the task"
            }
        },
        "required": ["contact_id", "title", "due_date"]
    }
}

GET_TASKS = {
    "type": "function",
    "name": "get_tasks",
    "description": "Get pending tasks. Can filter by contact.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "Filter tasks by contact ID"
            }
        },
        "required": []
    }
}

COMPLETE_TASK = {
    "type": "function",
    "name": "complete_task",
    "description": "Mark a task as completed.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The contact ID the task belongs to"
            },
            "task_id": {
                "type": "string",
                "description": "The task ID to complete"
            }
        },
        "required": ["contact_id", "task_id"]
    }
}

# ==================== MESSAGING TOOLS ====================

SEND_SMS = {
    "type": "function",
    "name": "send_sms",
    "description": "Send an SMS text message to a contact. The contact must have a phone number on file.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The contact ID to send the SMS to"
            },
            "message": {
                "type": "string",
                "description": "The message content to send"
            }
        },
        "required": ["contact_id", "message"]
    }
}

SEND_EMAIL = {
    "type": "function",
    "name": "send_email",
    "description": "Send an email to a contact. The contact must have an email address on file.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "The contact ID to send the email to"
            },
            "subject": {
                "type": "string",
                "description": "Email subject line"
            },
            "body": {
                "type": "string",
                "description": "Email body content"
            }
        },
        "required": ["contact_id", "subject", "body"]
    }
}

GET_CONVERSATIONS = {
    "type": "function",
    "name": "get_conversations",
    "description": "Get recent conversations/messages. Can filter by contact.",
    "parameters": {
        "type": "object",
        "properties": {
            "contact_id": {
                "type": "string",
                "description": "Filter by contact ID to see conversation history with a specific contact"
            }
        },
        "required": []
    }
}


def get_all_ghl_tools() -> List[Dict[str, Any]]:
    """Returns all GHL function tools for the OpenAI Realtime API."""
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


def get_sales_essential_tools() -> List[Dict[str, Any]]:
    """
    Returns a curated set of the most essential tools for sales reps.
    Use this for a streamlined experience with fewer options.
    """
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
