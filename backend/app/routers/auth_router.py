from collections import defaultdict, deque
import hmac
import threading
import time
from fastapi import APIRouter, Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth import (
    bearer_scheme,
    create_access_token,
    create_refresh_token,
    decode_token_claims,
    get_current_owner,
    hash_password,
    is_token_revoked,
    revoke_token_jti,
    verify_password,
)
from app.config import Settings, get_settings
from app.database import get_db
from app.models import OwnerUser
from app.schemas import (
    LoginRequest,
    LogoutRequest,
    RefreshRequest,
    RegisterRequest,
    TokenResponse,
)

router = APIRouter(prefix="/auth", tags=["auth"])

_rate_lock = threading.Lock()
_failed_attempts: dict[str, deque[float]] = defaultdict(deque)


def reset_rate_limiter() -> None:
    with _rate_lock:
        _failed_attempts.clear()


def _rate_key(request: Request, identifier: str) -> str:
    host = request.client.host if request.client else "unknown"
    return f"{host}:{identifier}"


def _enforce_rate_limit(key: str, settings: Settings) -> None:
    now = time.monotonic()
    window = float(settings.login_rate_limit_window_seconds)
    with _rate_lock:
        bucket = _failed_attempts[key]
        while bucket and now - bucket[0] > window:
            bucket.popleft()
        if len(bucket) >= settings.login_rate_limit_attempts:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Too many failed login attempts. Please try again later.",
            )


def _record_failed_attempt(key: str, settings: Settings) -> None:
    now = time.monotonic()
    window = float(settings.login_rate_limit_window_seconds)
    with _rate_lock:
        bucket = _failed_attempts[key]
        while bucket and now - bucket[0] > window:
            bucket.popleft()
        bucket.append(now)


def _clear_failed_attempts(key: str) -> None:
    with _rate_lock:
        _failed_attempts.pop(key, None)


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(
    body: RegisterRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> TokenResponse:
    if not settings.allow_registration:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Registration is disabled on this personal server",
        )
    if settings.registration_invite_code:
        if not hmac.compare_digest(
            (body.invite_code or "").strip(), settings.registration_invite_code
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Invalid registration invite code",
            )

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
    request: Request,
    body: LoginRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> TokenResponse:
    identifier = body.resolved_identifier()
    key = _rate_key(request, identifier)
    _enforce_rate_limit(key, settings)

    user = db.scalar(select(OwnerUser).where(OwnerUser.username == identifier))
    if user is None or not verify_password(body.password, user.password_hash):
        _record_failed_attempt(key, settings)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password",
        )

    _clear_failed_attempts(key)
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
    claims = decode_token_claims(body.refresh_token, "refresh", settings)
    if is_token_revoked(db, claims.jti):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has been revoked",
        )
    user = db.scalar(select(OwnerUser).where(OwnerUser.username == claims.subject))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Account not found",
        )
    revoke_token_jti(db, claims.jti, user.id, claims.expires_at)
    db.commit()
    return TokenResponse(
        access_token=create_access_token(user.username, settings),
        refresh_token=create_refresh_token(user.username, settings),
        username=user.username,
        display_name=user.display_name,
    )


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(
    body: LogoutRequest | None = None,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    owner: OwnerUser = Depends(get_current_owner),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> None:
    if credentials and credentials.credentials:
        claims = decode_token_claims(credentials.credentials, "access", settings)
        revoke_token_jti(db, claims.jti, owner.id, claims.expires_at)
    if body and body.refresh_token:
        try:
            ref_claims = decode_token_claims(body.refresh_token, "refresh", settings)
            if ref_claims.subject == owner.username:
                revoke_token_jti(db, ref_claims.jti, owner.id, ref_claims.expires_at)
        except HTTPException:
            pass
    db.commit()


@router.get("/me")
def me(owner: OwnerUser = Depends(get_current_owner)) -> dict[str, str | None]:
    return {"username": owner.username, "displayName": owner.display_name}
