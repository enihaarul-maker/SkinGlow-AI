from datetime import datetime, timedelta, timezone
import hashlib
import secrets
from typing import Any, Optional, Tuple, Union
import uuid
import bcrypt
from jose import jwt, JWTError
from app.core.config import settings


def ensure_utc(dt: datetime) -> datetime:
    """Normalize naive datetimes (e.g., from SQLite) to UTC-aware datetimes."""
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def hash_token_identifier(value: str) -> str:
    """Return SHA-256 hex digest so high-entropy identifiers (e.g. refresh jti) are never stored plaintext."""
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify that a plaintext password matches the hashed password using bcrypt."""
    try:
        return bcrypt.checkpw(
            plain_password.encode("utf-8"),
            hashed_password.encode("utf-8"),
        )
    except Exception:
        return False


def get_password_hash(password: str) -> str:
    """Hash a plaintext password using bcrypt with automatic salt generation."""
    salt = bcrypt.gensalt(rounds=12)
    return bcrypt.hashpw(password.encode("utf-8"), salt).decode("utf-8")


def generate_reset_token_pair() -> Tuple[str, str, str]:
    """
    Generate a single-use password reset token formatted as '<selector>.<secret>'.
    Only the selector prefix and bcrypt hash of <secret> are persisted in the database.
    """
    selector = secrets.token_hex(6)
    secret_part = secrets.token_urlsafe(24)
    raw_token = f"{selector}.{secret_part}"
    hashed_secret = get_password_hash(secret_part)
    return raw_token, selector, hashed_secret


def create_access_token(
    subject: Union[str, Any],
    expires_delta: Optional[timedelta] = None,
    session_id: Optional[str] = None,
    token_version: int = 1,
) -> str:
    """Generate a signed JWT access token bound to user token_version and optional session."""
    now = datetime.now(timezone.utc)
    if expires_delta:
        expire = now + expires_delta
    else:
        expire = now + timedelta(minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES)

    to_encode = {
        "exp": expire,
        "iat": now,
        "sub": str(subject),
        "type": "access",
        "jti": uuid.uuid4().hex,
        "tv": token_version,
    }
    if session_id:
        to_encode["sid"] = str(session_id)

    encoded_jwt = jwt.encode(to_encode, settings.SECRET_KEY, algorithm=settings.ALGORITHM)
    return encoded_jwt


def create_refresh_token(
    subject: Union[str, Any],
    expires_delta: Optional[timedelta] = None,
    session_id: Optional[str] = None,
    token_version: int = 1,
    jti: Optional[str] = None,
) -> str:
    """Generate a signed JWT refresh token with longer expiration and rotation identifier."""
    now = datetime.now(timezone.utc)
    if expires_delta:
        expire = now + expires_delta
    else:
        expire = now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS)

    to_encode = {
        "exp": expire,
        "iat": now,
        "sub": str(subject),
        "type": "refresh",
        "jti": jti or uuid.uuid4().hex,
        "tv": token_version,
    }
    if session_id:
        to_encode["sid"] = str(session_id)

    encoded_jwt = jwt.encode(to_encode, settings.SECRET_KEY, algorithm=settings.ALGORITHM)
    return encoded_jwt


def decode_token(token: str) -> Optional[dict]:
    """Decode and validate a JWT token signature and expiration."""
    try:
        payload = jwt.decode(token, settings.SECRET_KEY, algorithms=[settings.ALGORITHM])
        return payload
    except JWTError:
        return None

