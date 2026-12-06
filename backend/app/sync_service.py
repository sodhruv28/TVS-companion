from collections.abc import Callable
from datetime import datetime
from typing import Any, TypeVar
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import (
    AppSetting,
    ChargeSession,
    Expense,
    ParkingSpot,
    Ride,
    ServiceItem,
    ServiceLog,
    VehicleDocument,
    utc_now,
)
from app.schemas import (
    ChargeSessionSyncSchema,
    DocumentSyncSchema,
    ExpenseSyncSchema,
    ParkingSpotSyncSchema,
    RideSyncSchema,
    ServiceItemSyncSchema,
    ServiceLogSyncSchema,
    SettingSyncSchema,
    SyncChangesSchema,
    SyncRequest,
    SyncResponse,
    serialize_ride,
)

ModelT = TypeVar("ModelT")


def _upsert_lww(
    db: Session,
    model_cls: type[ModelT],
    user_id: int,
    items: list[Any],
    server_now: datetime,
    assign_fields: Callable[[ModelT, Any], None],
    fallback_lookup: Callable[[Session, int, Any], ModelT | None] | None = None,
) -> None:
    for item in items:
        existing = db.scalar(
            select(model_cls).where(model_cls.id == item.id, model_cls.user_id == user_id)
        )
        if existing is None and fallback_lookup is not None:
            existing = fallback_lookup(db, user_id, item)

        if existing is None:
            record = model_cls(
                id=item.id,
                user_id=user_id,
                updated_at=item.updated_at,
                deleted_at=item.deleted_at,
                server_updated_at=server_now,
            )
            assign_fields(record, item)
            db.add(record)
        elif item.updated_at >= existing.updated_at:
            existing.updated_at = item.updated_at
            existing.deleted_at = item.deleted_at
            existing.server_updated_at = server_now
            assign_fields(existing, item)


def _assign_ride(record: Ride, item: RideSyncSchema) -> None:
    record.started_at = item.started_at
    record.ended_at = item.ended_at
    record.status = item.status
    record.distance_km = item.distance_km
    record.duration_sec = item.duration_sec
    record.avg_speed = item.avg_speed
    record.max_speed = item.max_speed
    record.start_lat = item.start_lat
    record.start_lng = item.start_lng
    record.end_lat = item.end_lat
    record.end_lng = item.end_lng
    record.ride_mode = item.ride_mode
    record.points_json = [pt.model_dump(mode="json") for pt in item.points]


def _assign_parking(record: ParkingSpot, item: ParkingSpotSyncSchema) -> None:
    record.ride_id = item.ride_id
    record.lat = item.lat
    record.lng = item.lng
    record.saved_at = item.saved_at
    record.is_auto_saved = item.is_auto_saved
    record.note = item.note


def _assign_charge(record: ChargeSession, item: ChargeSessionSyncSchema) -> None:
    record.started_at = item.started_at
    record.ended_at = item.ended_at
    record.start_percent = item.start_percent
    record.end_percent = item.end_percent
    record.kwh = item.kwh
    record.cost_inr = item.cost_inr
    record.odometer_km = item.odometer_km
    record.note = item.note


def _assign_service_item(record: ServiceItem, item: ServiceItemSyncSchema) -> None:
    record.title = item.title
    record.type = item.type
    record.due_date = item.due_date
    record.due_km = item.due_km
    record.recurrence_days = item.recurrence_days
    record.recurrence_km = item.recurrence_km
    record.done_at = item.done_at
    record.note = item.note


def _assign_service_log(record: ServiceLog, item: ServiceLogSyncSchema) -> None:
    record.service_item_id = item.service_item_id
    record.title = item.title
    record.completed_at = item.completed_at
    record.odometer_km = item.odometer_km
    record.cost_inr = item.cost_inr
    record.note = item.note


def _assign_setting(record: AppSetting, item: SettingSyncSchema) -> None:
    record.key = item.key
    record.value = item.value


def _assign_expense(record: Expense, item: ExpenseSyncSchema) -> None:
    record.date = item.date
    record.category = item.category
    record.amount_inr = item.amount_inr
    record.odometer_km = item.odometer_km
    record.note = item.note


def _assign_document(record: VehicleDocument, item: DocumentSyncSchema) -> None:
    record.title = item.title
    record.doc_type = item.doc_type
    record.file_name = item.file_name
    record.mime_type = item.mime_type
    record.file_size = item.file_size
    if item.has_remote_file:
        record.has_remote_file = True
    record.expiry_date = item.expiry_date
    record.note = item.note


def _find_setting_by_key(
    db: Session, user_id: int, item: SettingSyncSchema
) -> AppSetting | None:
    return db.scalar(
        select(AppSetting).where(
            AppSetting.user_id == user_id,
            AppSetting.key == item.key,
        )
    )


def _pull_since(
    db: Session, model_cls: type[ModelT], user_id: int, since: datetime | None
) -> list[ModelT]:
    stmt = select(model_cls).where(model_cls.user_id == user_id)
    if since is not None:
        stmt = stmt.where(model_cls.server_updated_at > since)
    return list(db.scalars(stmt).all())


def apply_sync(db: Session, user_id: int, payload: SyncRequest) -> SyncResponse:
    server_now = utc_now()
    incoming = payload.changes

    _upsert_lww(db, Ride, user_id, incoming.rides, server_now, _assign_ride)
    _upsert_lww(db, ParkingSpot, user_id, incoming.parking_spots, server_now, _assign_parking)
    _upsert_lww(db, ChargeSession, user_id, incoming.charge_sessions, server_now, _assign_charge)
    _upsert_lww(db, ServiceItem, user_id, incoming.service_items, server_now, _assign_service_item)
    _upsert_lww(db, ServiceLog, user_id, incoming.service_logs, server_now, _assign_service_log)
    _upsert_lww(
        db,
        AppSetting,
        user_id,
        incoming.settings,
        server_now,
        _assign_setting,
        fallback_lookup=_find_setting_by_key,
    )
    _upsert_lww(db, Expense, user_id, incoming.expenses, server_now, _assign_expense)
    _upsert_lww(db, VehicleDocument, user_id, incoming.documents, server_now, _assign_document)

    db.commit()

    since = payload.last_synced_at
    pulled = SyncChangesSchema(
        rides=[serialize_ride(r) for r in _pull_since(db, Ride, user_id, since)],
        parking_spots=[
            ParkingSpotSyncSchema.model_validate(p)
            for p in _pull_since(db, ParkingSpot, user_id, since)
        ],
        charge_sessions=[
            ChargeSessionSyncSchema.model_validate(c)
            for c in _pull_since(db, ChargeSession, user_id, since)
        ],
        service_items=[
            ServiceItemSyncSchema.model_validate(s)
            for s in _pull_since(db, ServiceItem, user_id, since)
        ],
        service_logs=[
            ServiceLogSyncSchema.model_validate(l)
            for l in _pull_since(db, ServiceLog, user_id, since)
        ],
        settings=[
            SettingSyncSchema.model_validate(st)
            for st in _pull_since(db, AppSetting, user_id, since)
        ],
        expenses=[
            ExpenseSyncSchema.model_validate(ex)
            for ex in _pull_since(db, Expense, user_id, since)
        ],
        documents=[
            DocumentSyncSchema.model_validate(doc)
            for doc in _pull_since(db, VehicleDocument, user_id, since)
        ],
    )

    return SyncResponse(server_time=server_now, changes=pulled)
