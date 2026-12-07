from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.auth import get_current_owner
from app.config import Settings, get_settings
from app.database import get_db
from app.models import OwnerUser
from app.schemas import SyncRequest, SyncResponse
from app.sync_service import apply_sync

router = APIRouter(tags=["sync"])


@router.post("/sync", response_model=SyncResponse)
def sync_data(
    payload: SyncRequest,
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> SyncResponse:
    return apply_sync(
        db,
        owner.id,
        payload,
        default_limit=settings.sync_pull_limit,
    )
