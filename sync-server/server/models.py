import math
from datetime import datetime, timezone
from typing import Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

REFERENCE = datetime(2001, 1, 1, tzinfo=timezone.utc).timestamp()
AppName = Literal["notes", "todos"]


def instant(value):
    if isinstance(value, bool):
        raise ValueError("invalid date")
    if isinstance(value, (int, float)):
        if not math.isfinite(value):
            raise ValueError("invalid date")
        try:
            return datetime.fromtimestamp(value + REFERENCE, timezone.utc)
        except (OverflowError, OSError) as exc:
            raise ValueError("invalid date") from exc
    date = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if date.tzinfo is None:
        raise ValueError("date needs a timezone")
    return date.astimezone(timezone.utc)


def iso(value):
    return instant(value).isoformat(timespec="microseconds").replace("+00:00", "Z")


class Model(BaseModel):
    model_config = ConfigDict(extra="forbid")


class NoteEdit(Model):
    content: str
    base_sha256: str | None = None
    pinned: bool | None = None
    rename_from: str | None = None
    force: bool = False


class Pin(Model):
    pinned: bool


class Item(Model):
    id: UUID
    title: str = Field(min_length=1)
    isCompleted: bool
    project: str | None = None
    parentID: UUID | None = None
    reminder: float | str | None = None
    notes: str | None = None
    priority: Literal["none", "low", "medium", "high"] | None = None
    estimatedPomodoros: int | None = None
    completedPomodoros: int | None = None
    focusedMinutes: int | None = None
    updatedAt: str | float | None = None

    @field_validator("reminder")
    @classmethod
    def swift_date(cls, value):
        if value is None:
            return None
        date = instant(value)
        return value if isinstance(value, (float, int)) else date.timestamp() - REFERENCE

    @field_validator("updatedAt")
    @classmethod
    def version(cls, value):
        return None if value is None else iso(value)

    def record(self):
        row = self.model_dump(mode="json", exclude_none=True)
        for field in ("id", "parentID"):
            if field in row:
                row[field] = row[field].upper()
        return row


class BoardEdit(Model):
    projects: list[str]
    items: list[Item]
    projectColors: dict[str, str] | None = None
    base_revision: int | None = Field(default=None, ge=0)
    updated_by: str | None = None
    deleted_ids: list[UUID] = Field(default_factory=list)

    @model_validator(mode="after")
    def validate_board(self):
        names = set(self.projects)
        roots = {item.id: item for item in self.items if item.parentID is None}
        if len(names) != len(self.projects) or "" in names:
            raise ValueError("project names must be nonempty and unique")
        if len({item.id for item in self.items}) != len(self.items):
            raise ValueError("duplicate item UUID")
        for item in self.items:
            if item.project is not None and item.project not in names:
                raise ValueError("unknown project")
            if item.parentID is not None:
                parent = roots.get(item.parentID)
                if parent is None or parent.project != item.project or (parent.isCompleted and not item.isCompleted):
                    raise ValueError("invalid subtask parent, project or completion")
        return self


class Pomodoro(Model):
    activeTaskID: UUID | None = None
    activeTaskTitle: str = ""
    phaseKind: Literal["focus", "shortBreak", "longBreak", "break"] = "focus"
    endsAt: str | float | None = None
    isRunning: bool = False
    todayCount: int = Field(default=0, ge=0)
    todayMinutes: int = Field(default=0, ge=0)
    notifiedForEndsAt: str | float | None = None
    remainingSeconds: int = Field(default=1500, ge=0)
    statsDate: str | None = None

    timeZone: str = "UTC"

    @field_validator("timeZone")
    @classmethod
    def zone(cls, value):
        try:
            ZoneInfo(value)
        except ZoneInfoNotFoundError as exc:
            raise ValueError("unknown time zone") from exc
        return value

    @field_validator("endsAt", "notifiedForEndsAt")
    @classmethod
    def timestamp(cls, value):
        return None if value is None else iso(value)

    @model_validator(mode="after")
    def check_end(self):
        if self.isRunning and not self.endsAt:
            raise ValueError("running session needs endsAt")
        return self

    def record(self):
        result = self.model_dump(mode="json")
        if result["activeTaskID"]:
            result["activeTaskID"] = result["activeTaskID"].upper()
        return result


class Device(Model):
    device_id: str = Field(min_length=1, max_length=160)
    device_name: str = Field(min_length=1, max_length=160)
    platform: str = Field(min_length=1, max_length=80)
    app: AppName


class PushKeys(Model):
    p256dh: str = Field(min_length=1, max_length=256)
    auth: str = Field(min_length=1, max_length=128)


class Endpoint(Model):
    endpoint: str = Field(min_length=1, max_length=4096)


class Subscription(Endpoint):
    keys: PushKeys
    app: AppName
    device_name: str = Field(default="", max_length=160)


class TestPush(Model):
    endpoint: str | None = None
    app: AppName | None = None
