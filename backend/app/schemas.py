from datetime import datetime, timezone
from typing import Any
from pydantic import BaseModel, ConfigDict, Field, field_validator


def _ensure_utc(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


class CamelModel(BaseModel):
    model_config = ConfigDict(populate_by_name=True, from_attributes=True)


class RegisterRequest(CamelModel):
    email: str = Field(min_length=3, max_length=150)
    password: str = Field(min_length=6, max_length=128)
    display_name: str | None = Field(default=None, alias="displayName")


class LoginRequest(CamelModel):
    email: str | None = None
    username: str | None = None
    password: str

    def resolved_identifier(self) -> str:
        return (self.email or self.username or "").strip().lower()


class RefreshRequest(CamelModel):
    refresh_token: str = Field(alias="refreshToken")


class TokenResponse(CamelModel):
    access_token: str = Field(alias="accessToken")
    refresh_token: str = Field(alias="refreshToken")
    token_type: str = Field(default="bearer", alias="tokenType")
    username: str
    display_name: str | None = Field(default=None, alias="displayName")


class SyncRecordBase(CamelModel):
    id: str = Field(min_length=1, max_length=36)
    updated_at: datetime = Field(alias="updatedAt")
    deleted_at: datetime | None = Field(default=None, alias="deletedAt")

    @field_validator("updated_at", "deleted_at", mode="after")
    @classmethod
    def normalize_utc(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class RidePointSchema(CamelModel):
    lat: float
    lng: float
    speed: float = 0.0
    accuracy: float | None = None
    timestamp: datetime

    @field_validator("timestamp", mode="after")
    @classmethod
    def normalize_ts(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class RideSyncSchema(SyncRecordBase):
    started_at: datetime = Field(alias="startedAt")
    ended_at: datetime | None = Field(default=None, alias="endedAt")
    status: str = "completed"
    distance_km: float = Field(default=0.0, alias="distanceKm")
    duration_sec: int = Field(default=0, alias="durationSec")
    avg_speed: float = Field(default=0.0, alias="avgSpeed")
    max_speed: float = Field(default=0.0, alias="maxSpeed")
    start_lat: float | None = Field(default=None, alias="startLat")
    start_lng: float | None = Field(default=None, alias="startLng")
    end_lat: float | None = Field(default=None, alias="endLat")
    end_lng: float | None = Field(default=None, alias="endLng")
    ride_mode: str = Field(default="mixed", alias="rideMode")
    points: list[RidePointSchema] = Field(default_factory=list, alias="points")

    @field_validator("started_at", "ended_at", mode="after")
    @classmethod
    def normalize_ride_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ParkingSpotSyncSchema(SyncRecordBase):
    ride_id: str | None = Field(default=None, alias="rideId")
    lat: float
    lng: float
    saved_at: datetime = Field(alias="savedAt")
    is_auto_saved: bool = Field(default=False, alias="isAutoSaved")
    note: str | None = None

    @field_validator("saved_at", mode="after")
    @classmethod
    def normalize_saved_at(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class ChargeSessionSyncSchema(SyncRecordBase):
    started_at: datetime = Field(alias="startedAt")
    ended_at: datetime | None = Field(default=None, alias="endedAt")
    start_percent: int = Field(ge=0, le=100, alias="startPercent")
    end_percent: int = Field(ge=0, le=100, alias="endPercent")
    kwh: float | None = None
    cost_inr: float | None = Field(default=None, alias="costInr")
    odometer_km: float | None = Field(default=None, alias="odometerKm")
    note: str | None = None

    @field_validator("started_at", "ended_at", mode="after")
    @classmethod
    def normalize_charge_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ServiceItemSyncSchema(SyncRecordBase):
    title: str
    type: str = "custom"
    due_date: datetime | None = Field(default=None, alias="dueDate")
    due_km: float | None = Field(default=None, alias="dueKm")
    recurrence_days: int | None = Field(default=None, alias="recurrenceDays")
    recurrence_km: float | None = Field(default=None, alias="recurrenceKm")
    done_at: datetime | None = Field(default=None, alias="doneAt")
    note: str | None = None

    @field_validator("due_date", "done_at", mode="after")
    @classmethod
    def normalize_service_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ServiceLogSyncSchema(SyncRecordBase):
    service_item_id: str | None = Field(default=None, alias="serviceItemId")
    title: str
    completed_at: datetime = Field(alias="completedAt")
    odometer_km: float | None = Field(default=None, alias="odometerKm")
    cost_inr: float | None = Field(default=None, alias="costInr")
    note: str | None = None

    @field_validator("completed_at", mode="after")
    @classmethod
    def normalize_completed_at(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class SettingSyncSchema(SyncRecordBase):
    key: str
    value: str


class ExpenseSyncSchema(SyncRecordBase):
    date: datetime
    category: str = "other"
    amount_inr: float = Field(alias="amountInr")
    odometer_km: float | None = Field(default=None, alias="odometerKm")
    note: str | None = None

    @field_validator("date", mode="after")
    @classmethod
    def normalize_expense_date(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class DocumentSyncSchema(SyncRecordBase):
    title: str
    doc_type: str = Field(default="other", alias="docType")
    file_name: str = Field(alias="fileName")
    mime_type: str = Field(default="application/octet-stream", alias="mimeType")
    file_size: int = Field(default=0, alias="fileSize")
    has_remote_file: bool = Field(default=False, alias="hasRemoteFile")
    expiry_date: datetime | None = Field(default=None, alias="expiryDate")
    note: str | None = None

    @field_validator("expiry_date", mode="after")
    @classmethod
    def normalize_expiry(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class SyncChangesSchema(CamelModel):
    rides: list[RideSyncSchema] = Field(default_factory=list)
    parking_spots: list[ParkingSpotSyncSchema] = Field(default_factory=list, alias="parkingSpots")
    charge_sessions: list[ChargeSessionSyncSchema] = Field(
        default_factory=list, alias="chargeSessions"
    )
    service_items: list[ServiceItemSyncSchema] = Field(default_factory=list, alias="serviceItems")
    service_logs: list[ServiceLogSyncSchema] = Field(default_factory=list, alias="serviceLogs")
    settings: list[SettingSyncSchema] = Field(default_factory=list)
    expenses: list[ExpenseSyncSchema] = Field(default_factory=list)
    documents: list[DocumentSyncSchema] = Field(default_factory=list)


class SyncRequest(CamelModel):
    last_synced_at: datetime | None = Field(default=None, alias="lastSyncedAt")
    changes: SyncChangesSchema = Field(default_factory=SyncChangesSchema)

    @field_validator("last_synced_at", mode="after")
    @classmethod
    def normalize_last_synced(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class SyncResponse(CamelModel):
    server_time: datetime = Field(alias="serverTime")
    changes: SyncChangesSchema


def serialize_ride(ride: Any) -> RideSyncSchema:
    return RideSyncSchema(
        id=ride.id,
        updated_at=ride.updated_at,
        deleted_at=ride.deleted_at,
        started_at=ride.started_at,
        ended_at=ride.ended_at,
        status=ride.status,
        distance_km=ride.distance_km,
        duration_sec=ride.duration_sec,
        avg_speed=ride.avg_speed,
        max_speed=ride.max_speed,
        start_lat=ride.start_lat,
        start_lng=ride.start_lng,
        end_lat=ride.end_lat,
        end_lng=ride.end_lng,
        ride_mode=ride.ride_mode,
        points=[RidePointSchema.model_validate(pt) for pt in (ride.points_json or [])],
    )
