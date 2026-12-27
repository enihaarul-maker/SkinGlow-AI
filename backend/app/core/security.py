import asyncio
import atexit
import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import hashlib
import os
import secrets
from typing import Any, Optional, Tuple, Union
import uuid
import bcrypt
from jose import jwt, JWTError
from app.core.config import settings

_AUTH_HASH_WORKERS = max(32, min(64, (os.cpu_count() or 4) * 3))
_AUTH_HASH_EXECUTOR = ThreadPoolExecutor(
    max_workers=_AUTH_HASH_WORKERS,
    thread_name_prefix="skinglow-auth-hash",
)
atexit.register(_AUTH_HASH_EXECUTOR.shutdown, wait=False)


def warm_auth_executor() -> None:
    """Pre-spawn initial auth worker threads so burst verification avoids thread creation overhead."""
    warm_count = min(_AUTH_HASH_WORKERS, max(16, (os.cpu_count() or 8) * 2))
    futures = [_AUTH_HASH_EXECUTOR.submit(lambda: None) for _ in range(warm_count)]
    for fut in futures:
        fut.result()


async def verify_password_async(plain_password: str, hashed_password: str) -> bool:
    """Verify password in dedicated auth executor outside the asyncio event loop."""
    loop = asyncio.get_running_loop()
    return await loop.run_in_executor(
        _AUTH_HASH_EXECUTOR, verify_password, plain_password, hashed_password
    )


async def get_password_hash_async(password: str) -> str:
    """Hash password in dedicated auth executor outside the asyncio event loop."""
    loop = asyncio.get_running_loop()
    return await loop.run_in_executor(_AUTH_HASH_EXECUTOR, get_password_hash, password)


def _prepare_bcrypt_bytes(password: str) -> bytes:
    """
    Pre-hash passwords with SHA-256 + Base64 (44 ASCII bytes) before bcrypt so
    passwords up to 128+ characters never silently truncate at bcrypt's 72-byte limit.
    """
    digest = hashlib.sha256(password.encode("utf-8")).digest()
    return base64.b64encode(digest)


def ensure_utc(dt: datetime) -> datetime:
    """Normalize naive datetimes (e.g., from SQLite) to UTC-aware datetimes."""
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def hash_token_identifier(value: str) -> str:
    """Return SHA-256 hex digest so high-entropy identifiers (e.g. refresh jti) are never stored plaintext."""
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify plaintext password against stored bcrypt hash (supporting tagged pre-hashed and legacy <=72B hashes)."""
    try:
        if hashed_password.endswith("$sha256"):
            base_hash = hashed_password[:-7].encode("utf-8")
            return bcrypt.checkpw(_prepare_bcrypt_bytes(plain_password), base_hash)
        hashed_bytes = hashed_password.encode("utf-8")
        if bcrypt.checkpw(_prepare_bcrypt_bytes(plain_password), hashed_bytes):
            return True
        raw_bytes = plain_password.encode("utf-8")
        if len(raw_bytes) <= 72:
            return bcrypt.checkpw(raw_bytes, hashed_bytes)
        return False
    except Exception:
        return False


def get_password_hash(password: str) -> str:
    """Hash a plaintext password using SHA-256 pre-hashing + bcrypt (rounds=12)."""
    salt = bcrypt.gensalt(rounds=12)
    return bcrypt.hashpw(_prepare_bcrypt_bytes(password), salt).decode("utf-8") + "$sha256"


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

