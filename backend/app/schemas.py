from datetime import datetime, timezone
from typing import Any, Literal
from pydantic import BaseModel, ConfigDict, Field, field_validator


def _ensure_utc(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


class CamelModel(BaseModel):
    model_config = ConfigDict(
        populate_by_name=True,
        from_attributes=True,
        allow_inf_nan=False,
    )


class RegisterRequest(CamelModel):
    email: str = Field(min_length=5, max_length=150)
    password: str = Field(min_length=8, max_length=128)
    display_name: str | None = Field(default=None, max_length=120, alias="displayName")
    invite_code: str | None = Field(default=None, max_length=128, alias="inviteCode")


class LoginRequest(CamelModel):
    email: str | None = Field(default=None, max_length=150)
    username: str | None = Field(default=None, max_length=150)
    password: str = Field(min_length=1, max_length=128)

    def resolved_identifier(self) -> str:
        return (self.email or self.username or "").strip().lower()


class RefreshRequest(CamelModel):
    refresh_token: str = Field(min_length=10, max_length=2048, alias="refreshToken")


class LogoutRequest(CamelModel):
    refresh_token: str | None = Field(
        default=None, min_length=10, max_length=2048, alias="refreshToken"
    )


class TokenResponse(CamelModel):
    access_token: str = Field(alias="accessToken")
    refresh_token: str = Field(alias="refreshToken")
    token_type: str = Field(default="bearer", alias="tokenType")
    username: str
    display_name: str | None = Field(default=None, alias="displayName")


class SyncRecordBase(CamelModel):
    id: str = Field(min_length=1, max_length=36, pattern=r"^[A-Za-z0-9_-]{1,36}$")
    updated_at: datetime = Field(alias="updatedAt")
    deleted_at: datetime | None = Field(default=None, alias="deletedAt")

    @field_validator("updated_at", "deleted_at", mode="after")
    @classmethod
    def normalize_utc(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class RidePointSchema(CamelModel):
    lat: float = Field(ge=-90.0, le=90.0)
    lng: float = Field(ge=-180.0, le=180.0)
    speed: float = Field(default=0.0, ge=0.0, le=250.0)
    accuracy: float | None = Field(default=None, ge=0.0, le=50000.0)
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
    status: Literal["active", "completed"] = "completed"
    distance_km: float = Field(default=0.0, ge=0.0, le=5000.0, alias="distanceKm")
    duration_sec: int = Field(default=0, ge=0, le=864000, alias="durationSec")
    avg_speed: float = Field(default=0.0, ge=0.0, le=250.0, alias="avgSpeed")
    max_speed: float = Field(default=0.0, ge=0.0, le=250.0, alias="maxSpeed")
    start_lat: float | None = Field(default=None, ge=-90.0, le=90.0, alias="startLat")
    start_lng: float | None = Field(default=None, ge=-180.0, le=180.0, alias="startLng")
    end_lat: float | None = Field(default=None, ge=-90.0, le=90.0, alias="endLat")
    end_lng: float | None = Field(default=None, ge=-180.0, le=180.0, alias="endLng")
    ride_mode: Literal["eco", "power", "mixed"] = Field(default="mixed", alias="rideMode")
    points: list[RidePointSchema] = Field(
        default_factory=list, max_length=25000, alias="points"
    )

    @field_validator("started_at", "ended_at", mode="after")
    @classmethod
    def normalize_ride_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ParkingSpotSyncSchema(SyncRecordBase):
    ride_id: str | None = Field(default=None, max_length=36, alias="rideId")
    lat: float = Field(ge=-90.0, le=90.0)
    lng: float = Field(ge=-180.0, le=180.0)
    saved_at: datetime = Field(alias="savedAt")
    is_auto_saved: bool = Field(default=False, alias="isAutoSaved")
    note: str | None = Field(default=None, max_length=4000)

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
    kwh: float | None = Field(default=None, ge=0.0, le=500.0)
    cost_inr: float | None = Field(default=None, ge=0.0, le=10000000.0, alias="costInr")
    odometer_km: float | None = Field(
        default=None, ge=0.0, le=1000000.0, alias="odometerKm"
    )
    note: str | None = Field(default=None, max_length=4000)

    @field_validator("started_at", "ended_at", mode="after")
    @classmethod
    def normalize_charge_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ServiceItemSyncSchema(SyncRecordBase):
    title: str = Field(min_length=1, max_length=200)
    type: str = Field(default="custom", min_length=1, max_length=50)
    due_date: datetime | None = Field(default=None, alias="dueDate")
    due_km: float | None = Field(default=None, ge=0.0, le=1000000.0, alias="dueKm")
    recurrence_days: int | None = Field(
        default=None, ge=1, le=36500, alias="recurrenceDays"
    )
    recurrence_km: float | None = Field(
        default=None, ge=0.0, le=1000000.0, alias="recurrenceKm"
    )
    done_at: datetime | None = Field(default=None, alias="doneAt")
    note: str | None = Field(default=None, max_length=4000)

    @field_validator("due_date", "done_at", mode="after")
    @classmethod
    def normalize_service_times(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class ServiceLogSyncSchema(SyncRecordBase):
    service_item_id: str | None = Field(
        default=None, max_length=36, alias="serviceItemId"
    )
    title: str = Field(min_length=1, max_length=200)
    completed_at: datetime = Field(alias="completedAt")
    odometer_km: float | None = Field(
        default=None, ge=0.0, le=1000000.0, alias="odometerKm"
    )
    cost_inr: float | None = Field(default=None, ge=0.0, le=10000000.0, alias="costInr")
    note: str | None = Field(default=None, max_length=4000)

    @field_validator("completed_at", mode="after")
    @classmethod
    def normalize_completed_at(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class SettingSyncSchema(SyncRecordBase):
    key: str = Field(min_length=1, max_length=100)
    value: str = Field(max_length=10000)


class ExpenseSyncSchema(SyncRecordBase):
    date: datetime
    category: str = Field(default="other", min_length=1, max_length=50)
    amount_inr: float = Field(ge=0.0, le=10000000.0, alias="amountInr")
    odometer_km: float | None = Field(
        default=None, ge=0.0, le=1000000.0, alias="odometerKm"
    )
    note: str | None = Field(default=None, max_length=4000)

    @field_validator("date", mode="after")
    @classmethod
    def normalize_expense_date(cls, v: datetime) -> datetime:
        res = _ensure_utc(v)
        assert res is not None
        return res


class DocumentSyncSchema(SyncRecordBase):
    title: str = Field(min_length=1, max_length=200)
    doc_type: str = Field(default="other", min_length=1, max_length=50, alias="docType")
    file_name: str = Field(min_length=1, max_length=255, alias="fileName")
    mime_type: str = Field(
        default="application/octet-stream",
        min_length=1,
        max_length=120,
        alias="mimeType",
    )
    file_size: int = Field(default=0, ge=0, le=52428800, alias="fileSize")
    has_remote_file: bool = Field(default=False, alias="hasRemoteFile")
    expiry_date: datetime | None = Field(default=None, alias="expiryDate")
    note: str | None = Field(default=None, max_length=4000)

    @field_validator("expiry_date", mode="after")
    @classmethod
    def normalize_expiry(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class SyncChangesSchema(CamelModel):
    rides: list[RideSyncSchema] = Field(default_factory=list, max_length=500)
    parking_spots: list[ParkingSpotSyncSchema] = Field(
        default_factory=list, max_length=500, alias="parkingSpots"
    )
    charge_sessions: list[ChargeSessionSyncSchema] = Field(
        default_factory=list, max_length=500, alias="chargeSessions"
    )
    service_items: list[ServiceItemSyncSchema] = Field(
        default_factory=list, max_length=500, alias="serviceItems"
    )
    service_logs: list[ServiceLogSyncSchema] = Field(
        default_factory=list, max_length=500, alias="serviceLogs"
    )
    settings: list[SettingSyncSchema] = Field(default_factory=list, max_length=500)
    expenses: list[ExpenseSyncSchema] = Field(default_factory=list, max_length=500)
    documents: list[DocumentSyncSchema] = Field(default_factory=list, max_length=500)


class SyncRequest(CamelModel):
    last_synced_at: datetime | None = Field(default=None, alias="lastSyncedAt")
    limit: int | None = Field(default=None, ge=1, le=500)
    changes: SyncChangesSchema = Field(default_factory=SyncChangesSchema)

    @field_validator("last_synced_at", mode="after")
    @classmethod
    def normalize_last_synced(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class SyncResponse(CamelModel):
    server_time: datetime = Field(alias="serverTime")
    has_more: bool = Field(default=False, alias="hasMore")
    next_cursor: datetime | None = Field(default=None, alias="nextCursor")
    rejected_ids: dict[str, list[str]] = Field(
        default_factory=dict, alias="rejectedIds"
    )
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


class TrackerDeviceCreateRequest(CamelModel):
    name: str = Field(default="iQube Tracker", min_length=1, max_length=100)


class TrackerDeviceResponse(CamelModel):
    id: str
    name: str
    api_key_prefix: str = Field(alias="apiKeyPrefix")
    geofence_lat: float | None = Field(default=None, alias="geofenceLat")
    geofence_lng: float | None = Field(default=None, alias="geofenceLng")
    geofence_radius_m: float = Field(alias="geofenceRadiusM")
    armed: bool
    theft_alert_enabled: bool = Field(alias="theftAlertEnabled")
    last_seen_at: datetime | None = Field(default=None, alias="lastSeenAt")
    created_at: datetime = Field(alias="createdAt")


class TrackerDeviceCreatedResponse(TrackerDeviceResponse):
    api_key: str = Field(alias="apiKey")


class TrackerGeofenceUpdateRequest(CamelModel):
    device_id: str | None = Field(default=None, max_length=36, alias="deviceId")
    armed: bool
    geofence_lat: float | None = Field(
        default=None, ge=-90.0, le=90.0, alias="geofenceLat"
    )
    geofence_lng: float | None = Field(
        default=None, ge=-180.0, le=180.0, alias="geofenceLng"
    )
    geofence_radius_m: float = Field(
        default=150.0, ge=25.0, le=50000.0, alias="geofenceRadiusM"
    )
    theft_alert_enabled: bool = Field(default=True, alias="theftAlertEnabled")


class TrackerTelemetryIngestRequest(CamelModel):
    lat: float = Field(ge=-90.0, le=90.0)
    lng: float = Field(ge=-180.0, le=180.0)
    speed_kmh: float = Field(default=0.0, ge=0.0, le=250.0, alias="speedKmh")
    motion_detected: bool = Field(default=False, alias="motionDetected")
    battery_percent: int | None = Field(
        default=None, ge=0, le=100, alias="batteryPercent"
    )
    dte_km: float | None = Field(default=None, ge=0.0, le=300.0, alias="dteKm")
    ignition_on: bool | None = Field(default=None, alias="ignitionOn")
    is_charging: bool | None = Field(default=None, alias="isCharging")
    voltage: float | None = Field(default=None, ge=0.0, le=100.0)
    rssi: int | None = Field(default=None, ge=-150, le=100)
    source: Literal["gps", "wifi_ble", "gps_sim", "gps_wifi"] = "gps"
    timestamp: datetime | None = None

    @field_validator("timestamp", mode="after")
    @classmethod
    def normalize_ts(cls, v: datetime | None) -> datetime | None:
        return _ensure_utc(v)


class TrackerPointResponse(CamelModel):
    id: str
    device_id: str = Field(alias="deviceId")
    lat: float
    lng: float
    speed_kmh: float = Field(alias="speedKmh")
    motion_detected: bool = Field(alias="motionDetected")
    battery_percent: int | None = Field(default=None, alias="batteryPercent")
    dte_km: float | None = Field(default=None, alias="dteKm")
    ignition_on: bool | None = Field(default=None, alias="ignitionOn")
    is_charging: bool | None = Field(default=None, alias="isCharging")
    voltage: float | None = None
    rssi: int | None = None
    source: str
    recorded_at: datetime = Field(alias="recordedAt")


class TrackerAlertResponse(CamelModel):
    id: str
    device_id: str = Field(alias="deviceId")
    alert_type: str = Field(alias="alertType")
    message: str
    lat: float | None = None
    lng: float | None = None
    acknowledged: bool
    created_at: datetime = Field(alias="createdAt")


class TrackerStatusResponse(CamelModel):
    device: TrackerDeviceResponse | None = None
    devices: list[TrackerDeviceResponse] = Field(default_factory=list)
    latest_point: TrackerPointResponse | None = Field(default=None, alias="latestPoint")
    recent_points: list[TrackerPointResponse] = Field(
        default_factory=list, alias="recentPoints"
    )
    alerts: list[TrackerAlertResponse] = Field(default_factory=list)
    unacked_alerts_count: int = Field(default=0, alias="unackedAlertsCount")
