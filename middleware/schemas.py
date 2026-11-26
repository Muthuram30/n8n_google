from __future__ import annotations

from enum import Enum
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator


class Operation(str, Enum):
    GMAIL_SEND = "gmail_send"
    GMAIL_REPLY = "gmail_reply"
    CALENDAR_CREATE = "calendar_create"
    CALENDAR_UPDATE = "calendar_update"
    CALENDAR_CANCEL = "calendar_cancel"
    CALENDAR_MEET = "calendar_meet"
    DRIVE_MOVE = "drive_move"
    GMAIL_READ = "gmail_read"
    GMAIL_SUMMARIZE = "gmail_summarize"
    CALENDAR_READ = "calendar_read"
    CALENDAR_AVAILABILITY = "calendar_availability"
    DRIVE_LIST = "drive_list"
    DRIVE_DOWNLOAD = "drive_download"
    DRIVE_UPLOAD = "drive_upload"
    DRIVE_CREATE_FOLDER = "drive_create_folder"
    DRIVE_EDIT = "drive_edit"
    DRIVE_RENAME = "drive_rename"
    DRIVE_DELETE = "drive_delete"
    CLASSROOM_LIST_COURSES = "classroom_list_courses"
    CLASSROOM_COURSE_DETAILS = "classroom_course_details"
    CLASSROOM_COURSEWORK = "classroom_coursework"
    CLASSROOM_DEADLINES = "classroom_deadlines"
    CLASSROOM_ANNOUNCEMENTS = "classroom_announcements"
    CLASSROOM_MATERIALS = "classroom_materials"
    CLASSROOM_MY_SUBMISSIONS = "classroom_my_submissions"
    CLASSROOM_UPCOMING = "classroom_upcoming"
    CLASSROOM_OVERDUE = "classroom_overdue"
    CLASSROOM_ATTACHMENTS = "classroom_attachments"


class RouteParameters(BaseModel):
    model_config = ConfigDict(extra="forbid")

    @model_validator(mode="before")
    @classmethod
    def normalize_calendar_times(cls, value):
        if not isinstance(value, dict):
            return value
        from datetime import datetime, timedelta
        data = dict(value)
        for key, date_key in (("start_time", "date_expression"), ("end_time", "end_date_expression")):
            raw = data.get(key)
            if not isinstance(raw, str) or "T" not in raw:
                continue
            dt = datetime.fromisoformat(raw)
            if dt.tzinfo is not None and dt.utcoffset() != timedelta(hours=5, minutes=30):
                raise ValueError("Calendar ISO times must use Asia/Kolkata offset +05:30")
            date = dt.date().isoformat()
            existing = data.get(date_key)
            if existing and existing != date:
                raise ValueError("Conflicting Calendar date and timestamp; clarify the date")
            data[date_key] = date
            data[key] = dt.strftime("%H:%M")
        return data

    destination_folder_id: str | None = Field(default=None, pattern=r"^[A-Za-z0-9_-]{1,256}$")
    to: str | None = Field(default=None, max_length=254)
    subject: str | None = Field(default=None, max_length=300)
    body: str | None = Field(default=None, max_length=2000)
    message_id: str | None = Field(default=None, pattern=r"^[a-fA-F0-9]{1,128}$")
    sender: str | None = Field(default=None, alias="from", max_length=254)
    keyword: str | None = Field(default=None,max_length=500)
    unread: bool = True
    after: str | None = Field(default=None,pattern=r"^\d{4}-\d{2}-\d{2}$")
    before: str | None = Field(default=None,pattern=r"^\d{4}-\d{2}-\d{2}$")
    limit: int = Field(default=5,ge=1,le=50)
    title: str | None = Field(default=None,max_length=300)
    description: str | None = Field(default=None,max_length=2000)
    location: str | None = Field(default=None,max_length=300)
    date_expression: str | None = Field(default=None,max_length=100)
    end_date_expression: str | None = Field(default=None,max_length=100)
    start_time: str | None = Field(default=None,max_length=20)
    end_time: str | None = Field(default=None,max_length=20)
    duration_minutes: int | None = Field(default=None,ge=1,le=10080)
    timezone: Literal["Asia/Kolkata"] = "Asia/Kolkata"
    calendar_id: Literal["primary"] = "primary"
    calendar_ids: list[str] | None = Field(default=None,max_length=20)
    event_id: str | None = Field(default=None,pattern=r"^[A-Za-z0-9_-]{1,1024}$")
    search_title: str | None = Field(default=None,max_length=300)
    range: str | None = Field(default=None,max_length=100)
    attendees: list[str] = Field(default_factory=list,max_length=20)
    course_id: str | None = Field(default=None, pattern=r"^[A-Za-z0-9_-]{1,128}$")
    file_id: str | None = Field(default=None, pattern=r"^[A-Za-z0-9_-]{1,256}$")
    folder_id: str | None = Field(default=None, pattern=r"^[A-Za-z0-9_-]{1,256}$")
    name: str | None = Field(default=None, min_length=1, max_length=255)
    query: str | None = Field(default=None, max_length=500)
    date_from: str | None = None
    date_to: str | None = None
    binary_field: str | None = Field(default=None, pattern=r"^[A-Za-z][A-Za-z0-9_]{0,63}$")
    mime_type: str | None = Field(default=None, max_length=127)
    content_base64: str | None = Field(default=None, max_length=7_000_000, pattern=r"^[A-Za-z0-9+/=]+$")


class RouteRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    operation: Operation
    parameters: RouteParameters = Field(default_factory=RouteParameters)
    session_id: str = Field(min_length=1, max_length=128, pattern=r"^[A-Za-z0-9_.:-]+$")
    priority: Literal["low", "medium", "high"] = "medium"

    @model_validator(mode="after")
    def validate_operation_parameters(self) -> "RouteRequest":
        p = self.parameters
        import re
        if self.operation == Operation.DRIVE_MOVE and (not p.file_id or not p.destination_folder_id):
            raise ValueError("file_id and destination_folder_id are required")
        if self.operation == Operation.GMAIL_SEND and (not p.to or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", p.to) or not p.subject or not p.body):
            raise ValueError("Valid recipient, subject and body required")
        if self.operation == Operation.GMAIL_REPLY and (not p.message_id or not p.body):
            raise ValueError("Gmail message_id and body required")
        for address in p.attendees:
            if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+",address): raise ValueError("Invalid attendee")
        if self.operation in {Operation.CALENDAR_CREATE,Operation.CALENDAR_MEET} and not p.event_id and not p.search_title:
            if not p.title or not p.date_expression or not p.start_time or not (p.end_time or p.duration_minutes): raise ValueError("Title, date, start and end/duration required")
        if self.operation in {Operation.CALENDAR_CANCEL,Operation.CALENDAR_UPDATE} and not (p.event_id or p.search_title): raise ValueError("Event ID or title required")
        if self.operation in {Operation.DRIVE_DOWNLOAD, Operation.DRIVE_EDIT, Operation.DRIVE_RENAME, Operation.DRIVE_DELETE} and not p.file_id:
            raise ValueError("file_id is required for this Drive operation")
        if self.operation in {Operation.DRIVE_UPLOAD, Operation.DRIVE_CREATE_FOLDER, Operation.DRIVE_RENAME} and not p.name:
            raise ValueError("name is required for this Drive operation")
        if self.operation in {Operation.DRIVE_UPLOAD, Operation.DRIVE_EDIT} and not p.content_base64:
            raise ValueError("content_base64 is required for this Drive operation")
        return self


class RouteResponse(BaseModel):
    operation: Operation
    status: Literal["completed", "confirmation_required", "blocked", "not_configured", "failed"]
    requires_telegram_confirmation: bool
    result: dict[str, Any] | list[Any] | None = None
    prepared_request: dict[str, Any] | None = None
    request_id: str | None = None
    error_code: str | None = None
    http_status: int | None = None
    message: str


WRITE_OPERATIONS = {
    Operation.DRIVE_MOVE, Operation.GMAIL_SEND, Operation.GMAIL_REPLY, Operation.CALENDAR_CREATE, Operation.CALENDAR_UPDATE, Operation.CALENDAR_CANCEL, Operation.CALENDAR_MEET,
    Operation.DRIVE_UPLOAD,
    Operation.DRIVE_CREATE_FOLDER,
    Operation.DRIVE_EDIT,
    Operation.DRIVE_RENAME,
    Operation.DRIVE_DELETE,
}


