from collections.abc import Callable
from datetime import datetime, timedelta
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
_MAX_FUTURE_SKEW = timedelta(seconds=60)


class _ClockBump:
    def __init__(self, base: datetime) -> None:
        self.base = base
        self.step = 0

    def next(self) -> datetime:
        self.step += 1
        return self.base + timedelta(microseconds=self.step)


def _upsert_lww(
    db: Session,
    model_cls: type[ModelT],
    user_id: int,
    items: list[Any],
    server_now: datetime,
    clock: _ClockBump,
    assign_fields: Callable[[ModelT, Any], None],
    fallback_lookup: Callable[[Session, int, Any], ModelT | None] | None = None,
) -> tuple[list[str], list[ModelT]]:
    rejected_ids: list[str] = []
    server_wins: list[ModelT] = []
    max_allowed_client_ts = server_now + _MAX_FUTURE_SKEW

    for item in items:
        effective_updated_at = min(item.updated_at, max_allowed_client_ts)
        existing = db.scalar(
            select(model_cls).where(model_cls.id == item.id, model_cls.user_id == user_id)
        )
        if existing is None and fallback_lookup is not None:
            existing = fallback_lookup(db, user_id, item)

        if existing is None:
            record = model_cls(
                id=item.id,
                user_id=user_id,
                updated_at=effective_updated_at,
                deleted_at=item.deleted_at,
                server_updated_at=clock.next(),
            )
            assign_fields(record, item)
            db.add(record)
        elif effective_updated_at >= existing.updated_at:
            existing.updated_at = effective_updated_at
            existing.deleted_at = item.deleted_at
            existing.server_updated_at = clock.next()
            assign_fields(existing, item)
        else:
            rejected_ids.append(existing.id)
            server_wins.append(existing)

    return rejected_ids, server_wins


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
    db: Session,
    model_cls: type[ModelT],
    user_id: int,
    since: datetime | None,
    limit: int,
    forced_wins: list[ModelT],
) -> tuple[list[ModelT], bool, datetime | None]:
    stmt = select(model_cls).where(model_cls.user_id == user_id)
    if since is not None:
        stmt = stmt.where(model_cls.server_updated_at > since)
    stmt = stmt.order_by(model_cls.server_updated_at.asc(), model_cls.id.asc()).limit(
        limit + 1
    )
    rows = list(db.scalars(stmt).all())
    truncated = len(rows) > limit
    page = rows[:limit]
    page_cursor = page[-1].server_updated_at if truncated and page else None

    seen_ids = {r.id for r in page}
    for win in forced_wins:
        if win.id not in seen_ids:
            page.append(win)
            seen_ids.add(win.id)

    return page, truncated, page_cursor


def apply_sync(
    db: Session,
    user_id: int,
    payload: SyncRequest,
    *,
    default_limit: int = 200,
) -> SyncResponse:
    server_now = utc_now()
    clock = _ClockBump(server_now)
    incoming = payload.changes
    limit = payload.limit or default_limit

    rejected: dict[str, list[str]] = {}
    rej_rides, win_rides = _upsert_lww(
        db, Ride, user_id, incoming.rides, server_now, clock, _assign_ride
    )
    rej_park, win_park = _upsert_lww(
        db, ParkingSpot, user_id, incoming.parking_spots, server_now, clock, _assign_parking
    )
    rej_chg, win_chg = _upsert_lww(
        db, ChargeSession, user_id, incoming.charge_sessions, server_now, clock, _assign_charge
    )
    rej_si, win_si = _upsert_lww(
        db, ServiceItem, user_id, incoming.service_items, server_now, clock, _assign_service_item
    )
    rej_sl, win_sl = _upsert_lww(
        db, ServiceLog, user_id, incoming.service_logs, server_now, clock, _assign_service_log
    )
    rej_st, win_st = _upsert_lww(
        db,
        AppSetting,
        user_id,
        incoming.settings,
        server_now,
        clock,
        _assign_setting,
        fallback_lookup=_find_setting_by_key,
    )
    rej_ex, win_ex = _upsert_lww(
        db, Expense, user_id, incoming.expenses, server_now, clock, _assign_expense
    )
    rej_doc, win_doc = _upsert_lww(
        db, VehicleDocument, user_id, incoming.documents, server_now, clock, _assign_document
    )

    for k, ids in {
        "rides": rej_rides,
        "parkingSpots": rej_park,
        "chargeSessions": rej_chg,
        "serviceItems": rej_si,
        "serviceLogs": rej_sl,
        "settings": rej_st,
        "expenses": rej_ex,
        "documents": rej_doc,
    }.items():
        if ids:
            rejected[k] = ids

    db.commit()

    since = payload.last_synced_at
    rides, t_rides, c_rides = _pull_since(db, Ride, user_id, since, limit, win_rides)
    park, t_park, c_park = _pull_since(db, ParkingSpot, user_id, since, limit, win_park)
    chg, t_chg, c_chg = _pull_since(db, ChargeSession, user_id, since, limit, win_chg)
    si, t_si, c_si = _pull_since(db, ServiceItem, user_id, since, limit, win_si)
    sl, t_sl, c_sl = _pull_since(db, ServiceLog, user_id, since, limit, win_sl)
    st, t_st, c_st = _pull_since(db, AppSetting, user_id, since, limit, win_st)
    ex, t_ex, c_ex = _pull_since(db, Expense, user_id, since, limit, win_ex)
    doc, t_doc, c_doc = _pull_since(db, VehicleDocument, user_id, since, limit, win_doc)

    has_more = any([t_rides, t_park, t_chg, t_si, t_sl, t_st, t_ex, t_doc])
    page_cursors = [
        c for c in [c_rides, c_park, c_chg, c_si, c_sl, c_st, c_ex, c_doc] if c is not None
    ]
    next_cursor = min(page_cursors) if has_more and page_cursors else clock.base
    response_server_time = next_cursor if has_more else clock.next()

    pulled = SyncChangesSchema(
        rides=[serialize_ride(r) for r in rides],
        parking_spots=[ParkingSpotSyncSchema.model_validate(p) for p in park],
        charge_sessions=[ChargeSessionSyncSchema.model_validate(c) for c in chg],
        service_items=[ServiceItemSyncSchema.model_validate(s) for s in si],
        service_logs=[ServiceLogSyncSchema.model_validate(l) for l in sl],
        settings=[SettingSyncSchema.model_validate(st_row) for st_row in st],
        expenses=[ExpenseSyncSchema.model_validate(ex_row) for ex_row in ex],
        documents=[DocumentSyncSchema.model_validate(d_row) for d_row in doc],
    )

    return SyncResponse(
        server_time=response_server_time,
        has_more=has_more,
        next_cursor=next_cursor if has_more else None,
        rejected_ids=rejected,
        changes=pulled,
    )
