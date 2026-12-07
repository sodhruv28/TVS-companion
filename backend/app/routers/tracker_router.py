from datetime import timedelta
import hashlib
import hmac
import math
import secrets
import uuid
from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth import get_current_owner
from app.database import get_db
from app.models import (
    OwnerUser,
    TrackerAlert,
    TrackerDevice,
    TrackerPoint,
    utc_now,
)
from app.schemas import (
    TrackerAlertResponse,
    TrackerDeviceCreatedResponse,
    TrackerDeviceCreateRequest,
    TrackerDeviceResponse,
    TrackerGeofenceUpdateRequest,
    TrackerPointResponse,
    TrackerStatusResponse,
    TrackerTelemetryIngestRequest,
)

router = APIRouter(prefix="/tracker", tags=["tracker"])
_ALERT_COOLDOWN = timedelta(minutes=3)


def _hash_tracker_key(raw_key: str) -> str:
    return hashlib.sha256(raw_key.encode("utf-8")).hexdigest()


def _haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371000.0
    d_lat = math.radians(lat2 - lat1)
    d_lon = math.radians(lon2 - lon1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(d_lon / 2) ** 2
    )
    c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return radius * c


def _authenticate_tracker(
    x_tracker_key: str | None = Header(default=None, alias="X-Tracker-Key"),
    db: Session = Depends(get_db),
) -> TrackerDevice:
    if not x_tracker_key or not x_tracker_key.strip():
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing X-Tracker-Key header",
        )
    candidate_hash = _hash_tracker_key(x_tracker_key.strip())
    device = db.scalar(
        select(TrackerDevice).where(TrackerDevice.api_key_hash == candidate_hash)
    )
    if device is None or not hmac.compare_digest(device.api_key_hash, candidate_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid tracker key",
        )
    return device


def _maybe_record_alert(
    db: Session,
    *,
    device: TrackerDevice,
    alert_type: str,
    message: str,
    lat: float,
    lng: float,
    now,
) -> TrackerAlert | None:
    recent = db.scalar(
        select(TrackerAlert)
        .where(
            TrackerAlert.device_id == device.id,
            TrackerAlert.alert_type == alert_type,
        )
        .order_by(TrackerAlert.created_at.desc())
    )
    if recent is not None and (now - recent.created_at) < _ALERT_COOLDOWN:
        return None
    alert = TrackerAlert(
        id=str(uuid.uuid4()),
        device_id=device.id,
        user_id=device.user_id,
        alert_type=alert_type,
        message=message[:500],
        lat=lat,
        lng=lng,
        acknowledged=False,
        created_at=now,
    )
    db.add(alert)
    return alert


@router.post(
    "/devices",
    response_model=TrackerDeviceCreatedResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_tracker_device(
    body: TrackerDeviceCreateRequest,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> TrackerDeviceCreatedResponse:
    raw_key = f"iqtrk_{secrets.token_urlsafe(24)}"
    device = TrackerDevice(
        id=str(uuid.uuid4()),
        user_id=owner.id,
        name=body.name.strip(),
        api_key_hash=_hash_tracker_key(raw_key),
        api_key_prefix=raw_key[:14],
        geofence_radius_m=150.0,
        armed=False,
        theft_alert_enabled=True,
        created_at=utc_now(),
    )
    db.add(device)
    db.commit()
    db.refresh(device)

    resp = TrackerDeviceResponse.model_validate(device)
    return TrackerDeviceCreatedResponse(**resp.model_dump(), api_key=raw_key)


@router.get("/devices", response_model=list[TrackerDeviceResponse])
def list_tracker_devices(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[TrackerDeviceResponse]:
    rows = db.scalars(
        select(TrackerDevice)
        .where(TrackerDevice.user_id == owner.id)
        .order_by(TrackerDevice.created_at.desc())
    ).all()
    return [TrackerDeviceResponse.model_validate(r) for r in rows]


@router.delete("/devices/{device_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_tracker_device(
    device_id: str,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> None:
    device = db.scalar(
        select(TrackerDevice).where(
            TrackerDevice.id == device_id, TrackerDevice.user_id == owner.id
        )
    )
    if device is None:
        raise HTTPException(status_code=404, detail="Tracker device not found")
    db.delete(device)
    db.commit()


@router.post("/geofence", response_model=TrackerDeviceResponse)
def update_geofence(
    body: TrackerGeofenceUpdateRequest,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> TrackerDeviceResponse:
    stmt = select(TrackerDevice).where(TrackerDevice.user_id == owner.id)
    if body.device_id:
        stmt = stmt.where(TrackerDevice.id == body.device_id)
    else:
        stmt = stmt.order_by(TrackerDevice.created_at.desc())
    device = db.scalar(stmt)
    if device is None:
        raise HTTPException(status_code=404, detail="No registered tracker found")

    if body.geofence_lat is not None and body.geofence_lng is not None:
        device.geofence_lat = body.geofence_lat
        device.geofence_lng = body.geofence_lng
    elif body.armed and (device.geofence_lat is None or device.geofence_lng is None):
        latest = db.scalar(
            select(TrackerPoint)
            .where(TrackerPoint.device_id == device.id)
            .order_by(TrackerPoint.recorded_at.desc())
        )
        if latest is not None:
            device.geofence_lat = latest.lat
            device.geofence_lng = latest.lng

    device.armed = body.armed
    device.geofence_radius_m = body.geofence_radius_m
    device.theft_alert_enabled = body.theft_alert_enabled
    db.commit()
    db.refresh(device)
    return TrackerDeviceResponse.model_validate(device)


@router.post("/telemetry")
def ingest_telemetry(
    body: TrackerTelemetryIngestRequest,
    device: TrackerDevice = Depends(_authenticate_tracker),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    now = utc_now()
    recorded_at = min(body.timestamp or now, now + timedelta(seconds=60))

    point = TrackerPoint(
        id=str(uuid.uuid4()),
        device_id=device.id,
        user_id=device.user_id,
        lat=body.lat,
        lng=body.lng,
        speed_kmh=body.speed_kmh,
        motion_detected=body.motion_detected,
        battery_percent=body.battery_percent,
        dte_km=body.dte_km,
        ignition_on=body.ignition_on,
        is_charging=body.is_charging,
        voltage=body.voltage,
        rssi=body.rssi,
        source=body.source,
        recorded_at=recorded_at,
    )
    db.add(point)
    device.last_seen_at = now

    triggered_alerts: list[str] = []
    if device.armed and device.theft_alert_enabled:
        if (
            device.geofence_lat is not None
            and device.geofence_lng is not None
        ):
            dist_m = _haversine_meters(
                device.geofence_lat,
                device.geofence_lng,
                body.lat,
                body.lng,
            )
            if dist_m > device.geofence_radius_m:
                alert = _maybe_record_alert(
                    db,
                    device=device,
                    alert_type="geofence_breach",
                    message=(
                        f"{device.name} exited {int(device.geofence_radius_m)} m "
                        f"safe zone ({int(dist_m)} m away)"
                    ),
                    lat=body.lat,
                    lng=body.lng,
                    now=now,
                )
                if alert is not None:
                    triggered_alerts.append(alert.alert_type)

        if body.motion_detected:
            alert = _maybe_record_alert(
                db,
                device=device,
                alert_type="motion_detected",
                message=f"Movement / vibration detected on armed {device.name}",
                lat=body.lat,
                lng=body.lng,
                now=now,
            )
            if alert is not None:
                triggered_alerts.append(alert.alert_type)

    db.commit()
    return {
        "status": "ok",
        "pointId": point.id,
        "armed": device.armed,
        "alertsTriggered": triggered_alerts,
    }


@router.get("/latest", response_model=TrackerStatusResponse)
def get_tracker_latest(
    device_id: str | None = Query(default=None, alias="deviceId"),
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> TrackerStatusResponse:
    devices = db.scalars(
        select(TrackerDevice)
        .where(TrackerDevice.user_id == owner.id)
        .order_by(TrackerDevice.created_at.desc())
    ).all()
    if not devices:
        return TrackerStatusResponse()

    selected = devices[0]
    if device_id:
        match = [d for d in devices if d.id == device_id]
        if match:
            selected = match[0]

    points = db.scalars(
        select(TrackerPoint)
        .where(TrackerPoint.device_id == selected.id)
        .order_by(TrackerPoint.recorded_at.desc())
        .limit(50)
    ).all()
    alerts = db.scalars(
        select(TrackerAlert)
        .where(TrackerAlert.device_id == selected.id)
        .order_by(TrackerAlert.created_at.desc())
        .limit(20)
    ).all()
    unacked = sum(1 for a in alerts if not a.acknowledged)

    return TrackerStatusResponse(
        device=TrackerDeviceResponse.model_validate(selected),
        devices=[TrackerDeviceResponse.model_validate(d) for d in devices],
        latest_point=TrackerPointResponse.model_validate(points[0]) if points else None,
        recent_points=[TrackerPointResponse.model_validate(p) for p in points],
        alerts=[TrackerAlertResponse.model_validate(a) for a in alerts],
        unacked_alerts_count=unacked,
    )


@router.get("/alerts", response_model=list[TrackerAlertResponse])
def list_tracker_alerts(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[TrackerAlertResponse]:
    alerts = db.scalars(
        select(TrackerAlert)
        .where(TrackerAlert.user_id == owner.id)
        .order_by(TrackerAlert.created_at.desc())
        .limit(50)
    ).all()
    return [TrackerAlertResponse.model_validate(a) for a in alerts]


@router.post("/alerts/{alert_id}/ack", response_model=TrackerAlertResponse)
def acknowledge_alert(
    alert_id: str,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> TrackerAlertResponse:
    alert = db.scalar(
        select(TrackerAlert).where(
            TrackerAlert.id == alert_id, TrackerAlert.user_id == owner.id
        )
    )
    if alert is None:
        raise HTTPException(status_code=404, detail="Tracker alert not found")
    alert.acknowledged = True
    db.commit()
    db.refresh(alert)
    return TrackerAlertResponse.model_validate(alert)
