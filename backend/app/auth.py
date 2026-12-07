from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
import uuid
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import jwt
from pwdlib import PasswordHash
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import Settings, get_settings
from app.database import get_db
from app.models import OwnerUser, RevokedToken

password_hasher = PasswordHash.recommended()
bearer_scheme = HTTPBearer(auto_error=False)


@dataclass(frozen=True)
class TokenClaims:
    subject: str
    jti: str
    expires_at: datetime


def verify_password(plain_password: str, hashed_password: str) -> bool:
    return password_hasher.verify(plain_password, hashed_password)


def hash_password(plain_password: str) -> str:
    return password_hasher.hash(plain_password)


def seed_owner_user(db: Session, settings: Settings) -> OwnerUser:
    """Idempotently ensure the configured single owner exists."""
    user = db.scalar(select(OwnerUser).where(OwnerUser.username == settings.owner_username))
    if user is None:
        user = OwnerUser(
            username=settings.owner_username,
            password_hash=hash_password(settings.owner_password),
        )
        db.add(user)
        db.commit()
        db.refresh(user)
    return user


def _create_token(subject: str, token_type: str, expires_delta: timedelta, settings: Settings) -> str:
    now = datetime.now(timezone.utc)
    exp = now + expires_delta
    payload = {
        "sub": subject,
        "type": token_type,
        "jti": str(uuid.uuid4()),
        "iat": int(now.timestamp()),
        "exp": int(exp.timestamp()),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def create_access_token(subject: str, settings: Settings) -> str:
    return _create_token(
        subject=subject,
        token_type="access",
        expires_delta=timedelta(minutes=settings.access_token_expire_minutes),
        settings=settings,
    )


def create_refresh_token(subject: str, settings: Settings) -> str:
    return _create_token(
        subject=subject,
        token_type="refresh",
        expires_delta=timedelta(days=settings.refresh_token_expire_days),
        settings=settings,
    )


def decode_token_claims(token: str, expected_type: str, settings: Settings) -> TokenClaims:
    try:
        payload = jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    except jwt.InvalidTokenError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired token",
        ) from exc

    if payload.get("type") != expected_type or not payload.get("sub") or not payload.get("jti"):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token type",
        )
    exp_ts = payload.get("exp")
    expires_at = (
        datetime.fromtimestamp(int(exp_ts), tz=timezone.utc)
        if exp_ts is not None
        else datetime.now(timezone.utc) + timedelta(days=30)
    )
    return TokenClaims(
        subject=str(payload["sub"]),
        jti=str(payload["jti"]),
        expires_at=expires_at,
    )


def decode_token(token: str, expected_type: str, settings: Settings) -> str:
    return decode_token_claims(token, expected_type, settings).subject


def is_token_revoked(db: Session, jti: str) -> bool:
    return db.get(RevokedToken, jti) is not None


def revoke_token_jti(db: Session, jti: str, user_id: int, expires_at: datetime) -> None:
    if db.get(RevokedToken, jti) is None:
        db.add(RevokedToken(jti=jti, user_id=user_id, expires_at=expires_at))


def get_current_owner(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> OwnerUser:
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required",
        )
    claims = decode_token_claims(credentials.credentials, "access", settings)
    if is_token_revoked(db, claims.jti):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token has been revoked",
        )
    user = db.scalar(select(OwnerUser).where(OwnerUser.username == claims.subject))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Owner account not found",
        )
    return user
