"""
GoHighLevel API Service

Handles all interactions with the GoHighLevel CRM API.
Provides functions for contacts, calendars, opportunities, tasks, and messaging.
"""

import httpx
import logging
from typing import Optional, Dict, Any, List
from datetime import datetime, timedelta
from config import get_settings

logger = logging.getLogger(__name__)


class GHLService:
    """Service for interacting with GoHighLevel API."""

    def __init__(self):
        self.settings = get_settings()
        self.base_url = self.settings.ghl_base_url
        self.api_key = self.settings.ghl_api_key
        self.location_id = self.settings.ghl_location_id
        self.api_version = self.settings.ghl_api_version

    def _get_headers(self) -> Dict[str, str]:
        """Get standard headers for GHL API requests."""
        return {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
            "Version": self.api_version
        }

    def _check_configured(self) -> bool:
        """Check if GHL is properly configured."""
        if not self.api_key or not self.location_id:
            logger.warning("GHL not configured - missing API key or location ID")
            return False
        return True

    async def _make_request(
        self,
        method: str,
        endpoint: str,
        params: Optional[Dict] = None,
        json_data: Optional[Dict] = None
    ) -> Dict[str, Any]:
        """Make an HTTP request to the GHL API."""
        if not self._check_configured():
            return {"error": "GoHighLevel is not configured. Please set GHL_API_KEY and GHL_LOCATION_ID."}

        url = f"{self.base_url}{endpoint}"

        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                response = await client.request(
                    method=method,
                    url=url,
                    headers=self._get_headers(),
                    params=params,
                    json=json_data
                )

                if response.status_code == 429:
                    return {"error": "Rate limit exceeded. Please try again in a moment."}

                if response.status_code >= 400:
                    logger.error(f"GHL API error: {response.status_code} - {response.text}")
                    return {"error": f"API error: {response.status_code}"}

                return response.json()

        except httpx.RequestError as e:
            logger.error(f"GHL request error: {str(e)}")
            return {"error": f"Network error: {str(e)}"}

    # ==================== CONTACTS ====================

    async def search_contacts(self, query: str, limit: int = 10) -> Dict[str, Any]:
        """
        Search for contacts by name, email, or phone number.

        Args:
            query: Search term (name, email, or phone)
            limit: Maximum number of results (default 10)
        """
        result = await self._make_request(
            "GET",
            "/contacts/",
            params={
                "locationId": self.location_id,
                "query": query,
                "limit": limit
            }
        )

        if "error" in result:
            return result

        contacts = result.get("contacts", [])
        return {
            "success": True,
            "count": len(contacts),
            "contacts": [
                {
                    "id": c.get("id"),
                    "name": f"{c.get('firstName', '')} {c.get('lastName', '')}".strip(),
                    "email": c.get("email"),
                    "phone": c.get("phone"),
                    "tags": c.get("tags", [])
                }
                for c in contacts
            ]
        }

    async def get_contact_details(self, contact_id: str) -> Dict[str, Any]:
        """
        Get detailed information about a specific contact.

        Args:
            contact_id: The contact's ID
        """
        result = await self._make_request("GET", f"/contacts/{contact_id}")

        if "error" in result:
            return result

        contact = result.get("contact", {})
        return {
            "success": True,
            "contact": {
                "id": contact.get("id"),
                "firstName": contact.get("firstName"),
                "lastName": contact.get("lastName"),
                "name": f"{contact.get('firstName', '')} {contact.get('lastName', '')}".strip(),
                "email": contact.get("email"),
                "phone": contact.get("phone"),
                "address": contact.get("address1"),
                "city": contact.get("city"),
                "state": contact.get("state"),
                "company": contact.get("companyName"),
                "tags": contact.get("tags", []),
                "source": contact.get("source"),
                "dateAdded": contact.get("dateAdded"),
                "customFields": contact.get("customFields", [])
            }
        }

    async def create_contact(
        self,
        first_name: str,
        last_name: Optional[str] = None,
        email: Optional[str] = None,
        phone: Optional[str] = None,
        company: Optional[str] = None,
        tags: Optional[List[str]] = None,
        source: Optional[str] = "Voice Assistant"
    ) -> Dict[str, Any]:
        """
        Create a new contact in the CRM.

        Args:
            first_name: Contact's first name
            last_name: Contact's last name
            email: Contact's email address
            phone: Contact's phone number
            company: Company name
            tags: List of tags to apply
            source: Lead source
        """
        data = {
            "firstName": first_name,
            "locationId": self.location_id,
            "source": source
        }

        if last_name:
            data["lastName"] = last_name
        if email:
            data["email"] = email
        if phone:
            data["phone"] = phone
        if company:
            data["companyName"] = company
        if tags:
            data["tags"] = tags

        result = await self._make_request("POST", "/contacts/", json_data=data)

        if "error" in result:
            return result

        contact = result.get("contact", {})
        return {
            "success": True,
            "message": f"Contact {first_name} {last_name or ''} created successfully",
            "contact_id": contact.get("id"),
            "name": f"{contact.get('firstName', '')} {contact.get('lastName', '')}".strip()
        }

    async def update_contact(
        self,
        contact_id: str,
        first_name: Optional[str] = None,
        last_name: Optional[str] = None,
        email: Optional[str] = None,
        phone: Optional[str] = None,
        company: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Update an existing contact's information.

        Args:
            contact_id: The contact's ID
            first_name: New first name
            last_name: New last name
            email: New email address
            phone: New phone number
            company: New company name
        """
        data = {}
        if first_name:
            data["firstName"] = first_name
        if last_name:
            data["lastName"] = last_name
        if email:
            data["email"] = email
        if phone:
            data["phone"] = phone
        if company:
            data["companyName"] = company

        if not data:
            return {"error": "No fields to update"}

        result = await self._make_request("PUT", f"/contacts/{contact_id}", json_data=data)

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Contact updated successfully"
        }

    async def add_contact_tag(self, contact_id: str, tags: List[str]) -> Dict[str, Any]:
        """
        Add tags to a contact.

        Args:
            contact_id: The contact's ID
            tags: List of tags to add
        """
        result = await self._make_request(
            "POST",
            f"/contacts/{contact_id}/tags",
            json_data={"tags": tags}
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Added tags: {', '.join(tags)}"
        }

    async def remove_contact_tag(self, contact_id: str, tag: str) -> Dict[str, Any]:
        """
        Remove a tag from a contact.

        Args:
            contact_id: The contact's ID
            tag: Tag to remove
        """
        result = await self._make_request(
            "DELETE",
            f"/contacts/{contact_id}/tags/{tag}"
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Removed tag: {tag}"
        }

    # ==================== CALENDARS & APPOINTMENTS ====================

    async def get_calendars(self) -> Dict[str, Any]:
        """Get all available calendars."""
        result = await self._make_request(
            "GET",
            "/calendars/",
            params={"locationId": self.location_id}
        )

        if "error" in result:
            return result

        calendars = result.get("calendars", [])
        return {
            "success": True,
            "calendars": [
                {
                    "id": c.get("id"),
                    "name": c.get("name"),
                    "description": c.get("description")
                }
                for c in calendars
            ]
        }

    async def get_available_slots(
        self,
        calendar_id: str,
        start_date: str,
        end_date: Optional[str] = None,
        timezone: str = "America/New_York"
    ) -> Dict[str, Any]:
        """
        Get available appointment slots for a calendar.

        Args:
            calendar_id: Calendar ID
            start_date: Start date (YYYY-MM-DD)
            end_date: End date (YYYY-MM-DD), defaults to start_date
            timezone: Timezone for slots
        """
        if not end_date:
            end_date = start_date

        result = await self._make_request(
            "GET",
            f"/calendars/{calendar_id}/free-slots",
            params={
                "startDate": start_date,
                "endDate": end_date,
                "timezone": timezone
            }
        )

        if "error" in result:
            return result

        slots = result.get("slots", {})
        formatted_slots = []

        for date, times in slots.items():
            for slot in times:
                formatted_slots.append({
                    "date": date,
                    "start": slot.get("start"),
                    "end": slot.get("end")
                })

        return {
            "success": True,
            "available_slots": formatted_slots[:10],  # Limit for voice
            "total_slots": len(formatted_slots)
        }

    async def book_appointment(
        self,
        calendar_id: str,
        contact_id: str,
        start_time: str,
        end_time: str,
        title: str,
        timezone: str = "America/New_York",
        notes: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Book an appointment for a contact.

        Args:
            calendar_id: Calendar ID
            contact_id: Contact ID
            start_time: Start time (ISO 8601)
            end_time: End time (ISO 8601)
            title: Appointment title
            timezone: Timezone
            notes: Optional notes
        """
        data = {
            "calendarId": calendar_id,
            "locationId": self.location_id,
            "contactId": contact_id,
            "startTime": start_time,
            "endTime": end_time,
            "title": title,
            "selectedTimezone": timezone,
            "appointmentStatus": "confirmed"
        }

        if notes:
            data["notes"] = notes

        result = await self._make_request(
            "POST",
            "/calendars/events/appointments",
            json_data=data
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Appointment '{title}' booked successfully",
            "appointment_id": result.get("id"),
            "start_time": start_time
        }

    async def get_appointments(
        self,
        calendar_id: Optional[str] = None,
        contact_id: Optional[str] = None,
        start_date: Optional[str] = None,
        end_date: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Get appointments, optionally filtered by calendar, contact, or date range.

        Args:
            calendar_id: Filter by calendar
            contact_id: Filter by contact
            start_date: Start date filter (YYYY-MM-DD)
            end_date: End date filter (YYYY-MM-DD)
        """
        params = {"locationId": self.location_id}

        if calendar_id:
            params["calendarId"] = calendar_id
        if contact_id:
            params["contactId"] = contact_id
        if start_date:
            params["startDate"] = start_date
        if end_date:
            params["endDate"] = end_date

        result = await self._make_request(
            "GET",
            "/calendars/events",
            params=params
        )

        if "error" in result:
            return result

        events = result.get("events", [])
        return {
            "success": True,
            "count": len(events),
            "appointments": [
                {
                    "id": e.get("id"),
                    "title": e.get("title"),
                    "start_time": e.get("startTime"),
                    "end_time": e.get("endTime"),
                    "status": e.get("appointmentStatus"),
                    "contact_id": e.get("contactId")
                }
                for e in events[:10]  # Limit for voice
            ]
        }

    async def reschedule_appointment(
        self,
        appointment_id: str,
        new_start_time: str,
        new_end_time: str
    ) -> Dict[str, Any]:
        """
        Reschedule an existing appointment.

        Args:
            appointment_id: Appointment ID
            new_start_time: New start time (ISO 8601)
            new_end_time: New end time (ISO 8601)
        """
        result = await self._make_request(
            "PUT",
            f"/calendars/events/appointments/{appointment_id}",
            json_data={
                "startTime": new_start_time,
                "endTime": new_end_time
            }
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Appointment rescheduled successfully",
            "new_start_time": new_start_time
        }

    async def cancel_appointment(self, appointment_id: str) -> Dict[str, Any]:
        """
        Cancel an appointment.

        Args:
            appointment_id: Appointment ID
        """
        result = await self._make_request(
            "DELETE",
            f"/calendars/events/{appointment_id}"
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Appointment cancelled successfully"
        }

    # ==================== OPPORTUNITIES (PIPELINE) ====================

    async def get_pipelines(self) -> Dict[str, Any]:
        """Get all sales pipelines."""
        result = await self._make_request(
            "GET",
            "/opportunities/pipelines",
            params={"locationId": self.location_id}
        )

        if "error" in result:
            return result

        pipelines = result.get("pipelines", [])
        return {
            "success": True,
            "pipelines": [
                {
                    "id": p.get("id"),
                    "name": p.get("name"),
                    "stages": [
                        {"id": s.get("id"), "name": s.get("name")}
                        for s in p.get("stages", [])
                    ]
                }
                for p in pipelines
            ]
        }

    async def search_opportunities(
        self,
        query: Optional[str] = None,
        pipeline_id: Optional[str] = None,
        stage_id: Optional[str] = None,
        status: str = "open",
        limit: int = 10
    ) -> Dict[str, Any]:
        """
        Search opportunities in the sales pipeline.

        Args:
            query: Search term
            pipeline_id: Filter by pipeline
            stage_id: Filter by stage
            status: Filter by status (open, won, lost, abandoned)
            limit: Maximum results
        """
        params = {
            "locationId": self.location_id,
            "status": status,
            "limit": limit
        }

        if query:
            params["q"] = query
        if pipeline_id:
            params["pipelineId"] = pipeline_id
        if stage_id:
            params["pipelineStageId"] = stage_id

        result = await self._make_request(
            "GET",
            "/opportunities/search",
            params=params
        )

        if "error" in result:
            return result

        opportunities = result.get("opportunities", [])
        return {
            "success": True,
            "count": len(opportunities),
            "opportunities": [
                {
                    "id": o.get("id"),
                    "name": o.get("name"),
                    "value": o.get("monetaryValue"),
                    "status": o.get("status"),
                    "stage": o.get("pipelineStageName"),
                    "contact_name": o.get("contactName"),
                    "contact_id": o.get("contactId")
                }
                for o in opportunities
            ]
        }

    async def get_opportunity_details(self, opportunity_id: str) -> Dict[str, Any]:
        """
        Get detailed information about an opportunity.

        Args:
            opportunity_id: Opportunity ID
        """
        result = await self._make_request("GET", f"/opportunities/{opportunity_id}")

        if "error" in result:
            return result

        opp = result.get("opportunity", {})
        return {
            "success": True,
            "opportunity": {
                "id": opp.get("id"),
                "name": opp.get("name"),
                "value": opp.get("monetaryValue"),
                "status": opp.get("status"),
                "pipeline": opp.get("pipelineName"),
                "stage": opp.get("pipelineStageName"),
                "contact_id": opp.get("contactId"),
                "contact_name": opp.get("contactName"),
                "assigned_to": opp.get("assignedTo"),
                "created_at": opp.get("createdAt"),
                "updated_at": opp.get("updatedAt")
            }
        }

    async def create_opportunity(
        self,
        pipeline_id: str,
        stage_id: str,
        contact_id: str,
        name: str,
        value: Optional[float] = None,
        status: str = "open"
    ) -> Dict[str, Any]:
        """
        Create a new opportunity/deal in the pipeline.

        Args:
            pipeline_id: Pipeline ID
            stage_id: Pipeline stage ID
            contact_id: Associated contact ID
            name: Opportunity name
            value: Monetary value
            status: Status (open, won, lost, abandoned)
        """
        data = {
            "pipelineId": pipeline_id,
            "pipelineStageId": stage_id,
            "locationId": self.location_id,
            "contactId": contact_id,
            "name": name,
            "status": status
        }

        if value is not None:
            data["monetaryValue"] = value

        result = await self._make_request("POST", "/opportunities/", json_data=data)

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Opportunity '{name}' created successfully",
            "opportunity_id": result.get("opportunity", {}).get("id")
        }

    async def update_opportunity_stage(
        self,
        opportunity_id: str,
        stage_id: str
    ) -> Dict[str, Any]:
        """
        Move an opportunity to a different pipeline stage.

        Args:
            opportunity_id: Opportunity ID
            stage_id: New stage ID
        """
        result = await self._make_request(
            "PUT",
            f"/opportunities/{opportunity_id}",
            json_data={"pipelineStageId": stage_id}
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Opportunity stage updated successfully"
        }

    async def update_opportunity_status(
        self,
        opportunity_id: str,
        status: str
    ) -> Dict[str, Any]:
        """
        Update opportunity status (open, won, lost, abandoned).

        Args:
            opportunity_id: Opportunity ID
            status: New status
        """
        result = await self._make_request(
            "PUT",
            f"/opportunities/{opportunity_id}",
            json_data={"status": status}
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Opportunity marked as {status}"
        }

    async def update_opportunity_value(
        self,
        opportunity_id: str,
        value: float
    ) -> Dict[str, Any]:
        """
        Update the monetary value of an opportunity.

        Args:
            opportunity_id: Opportunity ID
            value: New monetary value
        """
        result = await self._make_request(
            "PUT",
            f"/opportunities/{opportunity_id}",
            json_data={"monetaryValue": value}
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Opportunity value updated to ${value:,.2f}"
        }

    # ==================== TASKS ====================

    async def create_task(
        self,
        contact_id: str,
        title: str,
        due_date: str,
        description: Optional[str] = None,
        assigned_to: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Create a follow-up task for a contact.

        Args:
            contact_id: Contact ID
            title: Task title
            due_date: Due date (ISO 8601)
            description: Task description
            assigned_to: User ID to assign task to
        """
        data = {
            "title": title,
            "dueDate": due_date,
            "completed": False
        }

        if description:
            data["body"] = description
        if assigned_to:
            data["assignedTo"] = assigned_to

        result = await self._make_request(
            "POST",
            f"/contacts/{contact_id}/tasks",
            json_data=data
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": f"Task '{title}' created successfully",
            "task_id": result.get("task", {}).get("id")
        }

    async def get_tasks(
        self,
        contact_id: Optional[str] = None,
        completed: Optional[bool] = False
    ) -> Dict[str, Any]:
        """
        Get tasks, optionally filtered by contact or completion status.

        Args:
            contact_id: Filter by contact
            completed: Filter by completion status
        """
        if contact_id:
            result = await self._make_request(
                "GET",
                f"/contacts/{contact_id}/tasks"
            )
        else:
            # Get tasks across all contacts
            result = await self._make_request(
                "GET",
                "/contacts/tasks",
                params={"locationId": self.location_id}
            )

        if "error" in result:
            return result

        tasks = result.get("tasks", [])

        # Filter by completion status
        if completed is not None:
            tasks = [t for t in tasks if t.get("completed") == completed]

        return {
            "success": True,
            "count": len(tasks),
            "tasks": [
                {
                    "id": t.get("id"),
                    "title": t.get("title"),
                    "due_date": t.get("dueDate"),
                    "completed": t.get("completed"),
                    "contact_id": t.get("contactId")
                }
                for t in tasks[:10]  # Limit for voice
            ]
        }

    async def complete_task(self, contact_id: str, task_id: str) -> Dict[str, Any]:
        """
        Mark a task as completed.

        Args:
            contact_id: Contact ID
            task_id: Task ID
        """
        result = await self._make_request(
            "PUT",
            f"/contacts/{contact_id}/tasks/{task_id}",
            json_data={"completed": True}
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Task marked as completed"
        }

    async def delete_task(self, contact_id: str, task_id: str) -> Dict[str, Any]:
        """
        Delete a task.

        Args:
            contact_id: Contact ID
            task_id: Task ID
        """
        result = await self._make_request(
            "DELETE",
            f"/contacts/{contact_id}/tasks/{task_id}"
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Task deleted successfully"
        }

    # ==================== CONVERSATIONS (MESSAGING) ====================

    async def send_sms(
        self,
        contact_id: str,
        message: str
    ) -> Dict[str, Any]:
        """
        Send an SMS message to a contact.

        Args:
            contact_id: Contact ID
            message: Message content
        """
        result = await self._make_request(
            "POST",
            "/conversations/messages",
            json_data={
                "type": "SMS",
                "contactId": contact_id,
                "message": message
            }
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "SMS sent successfully",
            "message_id": result.get("messageId")
        }

    async def send_email(
        self,
        contact_id: str,
        subject: str,
        body: str,
        html: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Send an email to a contact.

        Args:
            contact_id: Contact ID
            subject: Email subject
            body: Email body (plain text)
            html: HTML body (optional)
        """
        data = {
            "type": "Email",
            "contactId": contact_id,
            "subject": subject,
            "message": body
        }

        if html:
            data["html"] = html

        result = await self._make_request(
            "POST",
            "/conversations/messages",
            json_data=data
        )

        if "error" in result:
            return result

        return {
            "success": True,
            "message": "Email sent successfully",
            "message_id": result.get("messageId")
        }

    async def get_conversations(
        self,
        contact_id: Optional[str] = None,
        limit: int = 10
    ) -> Dict[str, Any]:
        """
        Get recent conversations.

        Args:
            contact_id: Filter by contact
            limit: Maximum results
        """
        params = {
            "locationId": self.location_id,
            "limit": limit
        }

        if contact_id:
            params["contactId"] = contact_id

        result = await self._make_request(
            "GET",
            "/conversations/",
            params=params
        )

        if "error" in result:
            return result

        conversations = result.get("conversations", [])
        return {
            "success": True,
            "count": len(conversations),
            "conversations": [
                {
                    "id": c.get("id"),
                    "contact_id": c.get("contactId"),
                    "contact_name": c.get("contactName"),
                    "last_message": c.get("lastMessageBody"),
                    "last_message_date": c.get("lastMessageDate"),
                    "unread_count": c.get("unreadCount", 0)
                }
                for c in conversations
            ]
        }

    async def get_conversation_messages(
        self,
        conversation_id: str,
        limit: int = 20
    ) -> Dict[str, Any]:
        """
        Get messages from a specific conversation.

        Args:
            conversation_id: Conversation ID
            limit: Maximum messages to retrieve
        """
        result = await self._make_request(
            "GET",
            f"/conversations/{conversation_id}/messages",
            params={"limit": limit}
        )

        if "error" in result:
            return result

        messages = result.get("messages", [])
        return {
            "success": True,
            "count": len(messages),
            "messages": [
                {
                    "id": m.get("id"),
                    "type": m.get("type"),
                    "direction": m.get("direction"),
                    "body": m.get("body"),
                    "date": m.get("dateAdded")
                }
                for m in messages
            ]
        }


# Singleton instance
ghl_service = GHLService()
