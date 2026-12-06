from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth import (
    create_access_token,
    create_refresh_token,
    decode_token,
    get_current_owner,
    hash_password,
    verify_password,
)
from app.config import Settings, get_settings
from app.database import get_db
from app.models import OwnerUser
from app.schemas import LoginRequest, RefreshRequest, RegisterRequest, TokenResponse

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(
    body: RegisterRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> TokenResponse:
    identifier = body.email.strip().lower()
    if "@" not in identifier or len(identifier) < 5:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Please enter a valid email address",
        )
    existing = db.scalar(select(OwnerUser).where(OwnerUser.username == identifier))
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists",
        )

    user = OwnerUser(
        username=identifier,
        display_name=(body.display_name or identifier.split("@")[0]).strip(),
        password_hash=hash_password(body.password),
    )
    db.add(user)
    db.commit()
    db.refresh(user)

    return TokenResponse(
        access_token=create_access_token(user.username, settings),
        refresh_token=create_refresh_token(user.username, settings),
        username=user.username,
        display_name=user.display_name,
    )


@router.post("/login", response_model=TokenResponse)
def login(
    body: LoginRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> TokenResponse:
    identifier = body.resolved_identifier()
    user = db.scalar(select(OwnerUser).where(OwnerUser.username == identifier))
    if user is None or not verify_password(body.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password",
        )
    return TokenResponse(
        access_token=create_access_token(user.username, settings),
        refresh_token=create_refresh_token(user.username, settings),
        username=user.username,
        display_name=user.display_name,
    )


@router.post("/refresh", response_model=TokenResponse)
def refresh_token(
    body: RefreshRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> TokenResponse:
    username = decode_token(body.refresh_token, "refresh", settings)
    user = db.scalar(select(OwnerUser).where(OwnerUser.username == username))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Account not found",
        )
    return TokenResponse(
        access_token=create_access_token(user.username, settings),
        refresh_token=create_refresh_token(user.username, settings),
        username=user.username,
        display_name=user.display_name,
    )


@router.get("/me")
def me(owner: OwnerUser = Depends(get_current_owner)) -> dict[str, str | None]:
    return {"username": owner.username, "displayName": owner.display_name}
