from pathlib import Path
import re
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth import get_current_owner
from app.config import Settings, get_settings
from app.database import get_db
from app.models import (
    AppSetting,
    ChargeSession,
    Expense,
    OwnerUser,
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
    serialize_ride,
)

router = APIRouter(tags=["resources"])
_SAFE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,36}$")
_CHUNK_SIZE = 64 * 1024


def _safe_doc_path(settings: Settings, user_id: int, doc_id: str) -> Path:
    if not _SAFE_ID_RE.match(doc_id):
        raise HTTPException(status_code=400, detail="Invalid document ID")
    base = Path(settings.upload_dir).resolve()
    target = (base / str(user_id) / doc_id).resolve()
    if base not in target.parents:
        raise HTTPException(status_code=400, detail="Invalid upload path")
    target.parent.mkdir(parents=True, exist_ok=True)
    return target


@router.get("/rides", response_model=list[RideSyncSchema])
def list_rides(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[RideSyncSchema]:
    rows = db.scalars(
        select(Ride)
        .where(Ride.user_id == owner.id, Ride.deleted_at.is_(None))
        .order_by(Ride.started_at.desc())
    ).all()
    return [serialize_ride(r) for r in rows]


@router.get("/parking", response_model=list[ParkingSpotSyncSchema])
def list_parking(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[ParkingSpotSyncSchema]:
    rows = db.scalars(
        select(ParkingSpot)
        .where(ParkingSpot.user_id == owner.id, ParkingSpot.deleted_at.is_(None))
        .order_by(ParkingSpot.saved_at.desc())
    ).all()
    return [ParkingSpotSyncSchema.model_validate(r) for r in rows]


@router.get("/charges", response_model=list[ChargeSessionSyncSchema])
def list_charges(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[ChargeSessionSyncSchema]:
    rows = db.scalars(
        select(ChargeSession)
        .where(ChargeSession.user_id == owner.id, ChargeSession.deleted_at.is_(None))
        .order_by(ChargeSession.started_at.desc())
    ).all()
    return [ChargeSessionSyncSchema.model_validate(r) for r in rows]


@router.get("/service", response_model=dict[str, list])
def list_service(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> dict[str, list]:
    items = db.scalars(
        select(ServiceItem).where(
            ServiceItem.user_id == owner.id, ServiceItem.deleted_at.is_(None)
        )
    ).all()
    logs = db.scalars(
        select(ServiceLog)
        .where(ServiceLog.user_id == owner.id, ServiceLog.deleted_at.is_(None))
        .order_by(ServiceLog.completed_at.desc())
    ).all()
    return {
        "items": [ServiceItemSyncSchema.model_validate(i) for i in items],
        "logs": [ServiceLogSyncSchema.model_validate(l) for l in logs],
    }


@router.get("/settings", response_model=list[SettingSyncSchema])
def list_settings(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[SettingSyncSchema]:
    rows = db.scalars(
        select(AppSetting).where(
            AppSetting.user_id == owner.id, AppSetting.deleted_at.is_(None)
        )
    ).all()
    return [SettingSyncSchema.model_validate(r) for r in rows]


@router.get("/expenses", response_model=list[ExpenseSyncSchema])
def list_expenses(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[ExpenseSyncSchema]:
    rows = db.scalars(
        select(Expense)
        .where(Expense.user_id == owner.id, Expense.deleted_at.is_(None))
        .order_by(Expense.date.desc())
    ).all()
    return [ExpenseSyncSchema.model_validate(r) for r in rows]


@router.get("/documents", response_model=list[DocumentSyncSchema])
def list_documents(
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
) -> list[DocumentSyncSchema]:
    rows = db.scalars(
        select(VehicleDocument)
        .where(VehicleDocument.user_id == owner.id, VehicleDocument.deleted_at.is_(None))
        .order_by(VehicleDocument.updated_at.desc())
    ).all()
    return [DocumentSyncSchema.model_validate(r) for r in rows]


@router.post("/documents/{doc_id}/file", response_model=DocumentSyncSchema)
async def upload_document_file(
    doc_id: str,
    file: UploadFile = File(...),
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> DocumentSyncSchema:
    doc = db.scalar(
        select(VehicleDocument).where(
            VehicleDocument.id == doc_id, VehicleDocument.user_id == owner.id
        )
    )
    if doc is None:
        raise HTTPException(status_code=404, detail="Document metadata not found")

    dest = _safe_doc_path(settings, owner.id, doc_id)
    tmp_path = dest.with_suffix(".uploading")
    total_size = 0
    max_bytes = settings.max_upload_bytes
    try:
        with tmp_path.open("wb") as out:
            while chunk := await file.read(_CHUNK_SIZE):
                total_size += len(chunk)
                if total_size > max_bytes:
                    raise HTTPException(
                        status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                        detail=f"File exceeds {max_bytes // (1024 * 1024)} MB upload limit",
                    )
                out.write(chunk)
        tmp_path.replace(dest)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise

    doc.file_size = total_size
    if file.content_type:
        doc.mime_type = file.content_type[:120]
    doc.has_remote_file = True
    doc.server_updated_at = utc_now()
    db.commit()
    db.refresh(doc)
    return DocumentSyncSchema.model_validate(doc)


@router.get("/documents/{doc_id}/file")
def download_document_file(
    doc_id: str,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> FileResponse:
    doc = db.scalar(
        select(VehicleDocument).where(
            VehicleDocument.id == doc_id,
            VehicleDocument.user_id == owner.id,
            VehicleDocument.deleted_at.is_(None),
        )
    )
    if doc is None or not doc.has_remote_file:
        raise HTTPException(status_code=404, detail="Document file not found")

    path = _safe_doc_path(settings, owner.id, doc_id)
    if not path.exists():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Stored file missing on server",
        )
    return FileResponse(
        path=path,
        media_type=doc.mime_type,
        filename=doc.file_name,
    )
