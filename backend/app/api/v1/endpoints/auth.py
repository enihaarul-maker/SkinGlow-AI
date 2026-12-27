import asyncio
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
import hmac
import logging
import smtplib
from typing import Optional
from urllib.parse import urlencode
import uuid
from fastapi import APIRouter, Body, Depends, Header, HTTPException, status
from fastapi.security import OAuth2PasswordRequestForm
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_current_active_user
from app.core.config import settings
from app.core.database import get_db
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_token,
    ensure_utc,
    generate_reset_token_pair,
    get_password_hash_async,
    hash_token_identifier,
    verify_password_async,
)
from app.models.user import PasswordResetToken, Profile, User, UserSession
from app.schemas.auth import (
    ChangePasswordRequest,
    ChangePasswordResponse,
    ForgotPasswordRequest,
    ForgotPasswordResponse,
    LogoutRequest,
    MessageResponse,
    RefreshTokenRequest,
    ResetPasswordRequest,
    TokenResponse,
    UserLoginRequest,
    UserRegisterRequest,
    UserResponse,
)

logger = logging.getLogger(__name__)
router = APIRouter()


async def _issue_session_tokens(user: User, db: AsyncSession) -> TokenResponse:
    """Create a persistent revocable session and return signed access + refresh tokens."""
    now = datetime.now(timezone.utc)
    session_id = str(uuid.uuid4())
    refresh_jti = uuid.uuid4().hex

    session = UserSession(
        id=session_id,
        user_id=str(user.id),
        refresh_jti_hash=hash_token_identifier(refresh_jti),
        is_revoked=False,
        expires_at=now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS),
    )
    db.add(session)
    await db.flush()

    access_token = create_access_token(
        subject=str(user.id),
        session_id=session_id,
        token_version=user.token_version,
    )
    refresh_token = create_refresh_token(
        subject=str(user.id),
        session_id=session_id,
        token_version=user.token_version,
        jti=refresh_jti,
    )
    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        token_type="bearer",
        expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
    )


async def _revoke_all_user_sessions(user: User, db: AsyncSession, now: datetime) -> None:
    """Bump user's token_version and mark every existing session revoked."""
    user.token_version = int(user.token_version or 1) + 1
    await db.execute(
        update(UserSession)
        .where(UserSession.user_id == str(user.id), UserSession.is_revoked.is_(False))
        .values(is_revoked=True, revoked_at=now)
    )
    await db.flush()


def _build_password_reset_link(raw_token: str) -> str:
    """Build a clickable password reset URL carrying the single-use reset token."""
    base = settings.PASSWORD_RESET_URL_BASE.strip().rstrip("/")
    separator = "&" if "?" in base else "?"
    return f"{base}{separator}{urlencode({'token': raw_token})}"


def _send_smtp_reset_email(recipient: str, reset_link: str, expires_minutes: int) -> None:
    """Synchronously send a single-use password reset link via configured SMTP."""
    host = (settings.SMTP_HOST or "").strip()
    port = int(settings.SMTP_PORT)
    username = settings.smtp_username
    password = (settings.SMTP_PASSWORD or "").strip()
    from_email = (settings.SMTP_FROM_EMAIL or username or "").strip()

    msg = EmailMessage()
    msg["Subject"] = f"{settings.PROJECT_NAME} Password Reset"
    msg["From"] = from_email
    msg["To"] = recipient
    msg.set_content(
        f"You requested a password reset for your {settings.PROJECT_NAME} account.\n\n"
        f"Use the single-use password reset link below (valid for {expires_minutes} minutes):\n"
        f"{reset_link}\n\n"
        "If you did not request this reset, you can safely ignore this email."
    )

    with smtplib.SMTP(host, port, timeout=15) as smtp:
        smtp.ehlo()
        if settings.SMTP_USE_TLS:
            smtp.starttls()
            smtp.ehlo()
        if username and password:
            smtp.login(username, password)
        smtp.send_message(msg)


@router.post(
    "/register",
    response_model=UserResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Register a new user account"
)
async def register(
    data: UserRegisterRequest,
    db: AsyncSession = Depends(get_db),
):
    email_clean = data.email.lower().strip()

    # Query only User.id and release the read-only DB transaction before CPU-bound bcrypt
    existing_user_id = await db.scalar(select(User.id).where(User.email == email_clean))
    await db.rollback()
    if existing_user_id is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="An account with this email address already exists.",
        )

    # Hash password securely with bcrypt outside the event loop
    hashed = await get_password_hash_async(data.password)

    user = User(
        email=email_clean,
        hashed_password=hashed,
        full_name=data.full_name.strip(),
        is_active=True,
        is_verified=False,
        token_version=1,
    )
    db.add(user)
    try:
        await db.flush()
    except IntegrityError as exc:
        await db.rollback()
        if await db.scalar(select(User.id).where(User.email == email_clean)) is not None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="An account with this email address already exists.",
            ) from exc
        raise

    return UserResponse(
        id=str(user.id),
        email=user.email,
        full_name=user.full_name,
        is_active=user.is_active,
        is_verified=user.is_verified,
        profile_completed=False,
        created_at=user.created_at,
    )


@router.post(
    "/login",
    response_model=TokenResponse,
    summary="Authenticate and receive JWT tokens"
)
async def login(
    data: UserLoginRequest,
    db: AsyncSession = Depends(get_db),
):
    email_clean = data.email.lower().strip()

    result = await db.execute(select(User).where(User.email == email_clean))
    user = result.scalar_one_or_none()
    hashed_password = user.hashed_password if user else None
    # Release the read-only DB transaction/connection before CPU-bound bcrypt.
    await db.commit()

    password_ok = await verify_password_async(data.password, hashed_password) if hashed_password else False
    if not user or not password_ok:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Your account has been deactivated. Please contact support.",
        )

    return await _issue_session_tokens(user, db)


@router.post(
    "/token",
    response_model=TokenResponse,
    summary="OAuth2 Password Flow token endpoint for Swagger UI"
)
async def login_for_swagger(
    form_data: OAuth2PasswordRequestForm = Depends(),
    db: AsyncSession = Depends(get_db),
):
    """
    OAuth2 compatible token login endpoint for Swagger UI Authorize button.
    Accepts application/x-www-form-urlencoded credentials (username/email and password).
    """
    email_clean = form_data.username.lower().strip()

    result = await db.execute(select(User).where(User.email == email_clean))
    user = result.scalar_one_or_none()
    hashed_password = user.hashed_password if user else None
    # Release the read-only DB transaction/connection before CPU-bound bcrypt.
    await db.commit()

    password_ok = await verify_password_async(form_data.password, hashed_password) if hashed_password else False
    if not user or not password_ok:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Your account has been deactivated. Please contact support.",
        )

    return await _issue_session_tokens(user, db)


@router.post(
    "/refresh",
    response_model=TokenResponse,
    summary="Refresh an expired access token with single-use refresh rotation"
)
async def refresh_token(
    data: RefreshTokenRequest,
    db: AsyncSession = Depends(get_db),
):
    payload = decode_token(data.refresh_token)
    if not payload or payload.get("type") != "refresh":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired refresh token.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    user_id = payload.get("sub")
    session_id = payload.get("sid")
    refresh_jti = payload.get("jti")
    if not user_id or not session_id or not refresh_jti:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired refresh token.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    result = await db.execute(select(User).where(User.id == user_id))
    user = result.scalar_one_or_none()

    if not user or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found or inactive.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    token_tv = payload.get("tv")
    try:
        if token_tv is not None and int(token_tv) != int(user.token_version):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Session has been invalidated. Please sign in again.",
                headers={"WWW-Authenticate": "Bearer"},
            )
    except (TypeError, ValueError):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired refresh token.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    now = datetime.now(timezone.utc)
    sess_res = await db.execute(
        select(UserSession).where(
            UserSession.id == str(session_id),
            UserSession.user_id == str(user.id),
        )
    )
    session = sess_res.scalar_one_or_none()
    if (
        session is None
        or session.is_revoked
        or ensure_utc(session.expires_at) <= now
    ):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Session expired or logged out. Please sign in again.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    presented_hash = hash_token_identifier(str(refresh_jti))
    if not hmac.compare_digest(presented_hash, session.refresh_jti_hash):
        # Refresh token replay detected: permanently revoke compromised session
        session.is_revoked = True
        session.revoked_at = now
        await db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has already been used or revoked. Please sign in again.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    new_jti = uuid.uuid4().hex
    session.refresh_jti_hash = hash_token_identifier(new_jti)
    session.expires_at = now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS)
    await db.flush()

    new_access_token = create_access_token(
        subject=str(user.id),
        session_id=str(session.id),
        token_version=user.token_version,
    )
    new_refresh_token = create_refresh_token(
        subject=str(user.id),
        session_id=str(session.id),
        token_version=user.token_version,
        jti=new_jti,
    )

    return TokenResponse(
        access_token=new_access_token,
        refresh_token=new_refresh_token,
        token_type="bearer",
        expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
    )


@router.post(
    "/logout",
    response_model=MessageResponse,
    summary="Sign out and invalidate the current session (or all sessions)"
)
async def logout(
    data: Optional[LogoutRequest] = Body(default=None),
    authorization: Optional[str] = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    req = data or LogoutRequest()
    now = datetime.now(timezone.utc)

    bearer_token: Optional[str] = None
    if authorization and authorization.lower().startswith("bearer "):
        bearer_token = authorization.split(" ", 1)[1].strip()

    user_id: Optional[str] = None
    session_ids_to_revoke: set[str] = set()

    if bearer_token:
        payload = decode_token(bearer_token)
        if payload and payload.get("type") == "access" and payload.get("sub"):
            user_id = str(payload["sub"])
            if payload.get("sid"):
                session_ids_to_revoke.add(str(payload["sid"]))

    if req.refresh_token:
        ref_payload = decode_token(req.refresh_token)
        if ref_payload and ref_payload.get("type") == "refresh" and ref_payload.get("sub"):
            ref_uid = str(ref_payload["sub"])
            if user_id is None:
                user_id = ref_uid
            if user_id == ref_uid and ref_payload.get("sid"):
                session_ids_to_revoke.add(str(ref_payload["sid"]))

    if user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate credentials",
            headers={"WWW-Authenticate": "Bearer"},
        )

    user_res = await db.execute(select(User).where(User.id == user_id))
    user = user_res.scalar_one_or_none()
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate credentials",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if req.logout_all:
        await _revoke_all_user_sessions(user, db, now)
        return MessageResponse(message="Signed out from all active devices.")

    if session_ids_to_revoke:
        await db.execute(
            update(UserSession)
            .where(
                UserSession.id.in_(list(session_ids_to_revoke)),
                UserSession.user_id == str(user.id),
                UserSession.is_revoked.is_(False),
            )
            .values(is_revoked=True, revoked_at=now)
        )
        await db.flush()

    return MessageResponse(message="Signed out successfully.")


@router.post(
    "/forgot-password",
    response_model=ForgotPasswordResponse,
    summary="Request a time-limited, single-use password reset link via email"
)
async def forgot_password(
    data: ForgotPasswordRequest,
    db: AsyncSession = Depends(get_db),
):
    email_clean = data.email.lower().strip()
    now = datetime.now(timezone.utc)

    if not settings.is_email_configured:
        return ForgotPasswordResponse(
            message=(
                "Password recovery via email is temporarily unavailable because email delivery "
                "is not configured on this server. No email was sent."
            ),
            email_sent=False,
            delivery_mode="unavailable",
            expires_in_minutes=settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES,
        )

    result = await db.execute(select(User).where(User.email == email_clean))
    user = result.scalar_one_or_none()

    if user and user.is_active:
        # Invalidate any previously issued unused tokens for this user
        await db.execute(
            update(PasswordResetToken)
            .where(
                PasswordResetToken.user_id == str(user.id),
                PasswordResetToken.used_at.is_(None),
            )
            .values(used_at=now)
        )

        generated_raw, selector, hashed_secret = generate_reset_token_pair()
        reset_entry = PasswordResetToken(
            user_id=str(user.id),
            token_prefix=selector,
            hashed_token=hashed_secret,
            expires_at=now + timedelta(minutes=settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES),
        )
        db.add(reset_entry)
        await db.flush()

        reset_link = _build_password_reset_link(generated_raw)
        try:
            await asyncio.to_thread(
                _send_smtp_reset_email,
                user.email,
                reset_link,
                settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES,
            )
        except Exception as exc:
            smtp_code = getattr(exc, "smtp_code", None)
            logger.warning(
                "SMTP password reset delivery failed (%s%s)",
                type(exc).__name__,
                f" code={smtp_code}" if smtp_code is not None else "",
            )
            await db.rollback()
            return ForgotPasswordResponse(
                message="Password recovery via email is temporarily unavailable. Please try again later.",
                email_sent=False,
                delivery_mode="unavailable",
                expires_in_minutes=settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES,
            )

    return ForgotPasswordResponse(
        message="If an active account exists for that email address, a password reset link has been sent.",
        email_sent=True,
        delivery_mode="email",
        expires_in_minutes=settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES,
    )


@router.post(
    "/reset-password",
    response_model=MessageResponse,
    summary="Complete password reset using a valid single-use reset token"
)
async def reset_password(
    data: ResetPasswordRequest,
    db: AsyncSession = Depends(get_db),
):
    token_clean = data.token.strip()
    if "." not in token_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset token.",
        )

    selector, secret_part = token_clean.split(".", 1)
    if not selector or not secret_part:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset token.",
        )

    if not data.new_password or not data.new_password.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password cannot be blank or whitespace only.",
        )

    now = datetime.now(timezone.utc)
    res = await db.execute(
        select(PasswordResetToken).where(PasswordResetToken.token_prefix == selector)
    )
    reset_record = res.scalar_one_or_none()

    secret_matches = (
        await verify_password_async(secret_part, reset_record.hashed_token)
        if reset_record is not None
        else False
    )
    if reset_record is None or not secret_matches:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset token.",
        )

    if reset_record.used_at is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="This password reset token has already been used. Please request a new one.",
        )

    if ensure_utc(reset_record.expires_at) <= now:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="This password reset token has expired. Please request a new one.",
        )

    user_res = await db.execute(select(User).where(User.id == reset_record.user_id))
    user = user_res.scalar_one_or_none()
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Account is unavailable for password reset.",
        )

    reset_record.used_at = now
    user.hashed_password = await get_password_hash_async(data.new_password)
    await _revoke_all_user_sessions(user, db, now)

    return MessageResponse(
        message="Password has been reset successfully. Please sign in with your new password."
    )


@router.post(
    "/change-password",
    response_model=ChangePasswordResponse,
    summary="Change password for authenticated user and rotate session tokens"
)
async def change_password(
    data: ChangePasswordRequest,
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    if not await verify_password_async(data.current_password, current_user.hashed_password):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Current password is incorrect.",
        )

    if not data.new_password or not data.new_password.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password cannot be blank or whitespace only.",
        )

    if data.new_password == data.current_password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="New password must be different from your current password.",
        )

    now = datetime.now(timezone.utc)
    current_user.hashed_password = await get_password_hash_async(data.new_password)
    await _revoke_all_user_sessions(current_user, db, now)
    tokens = await _issue_session_tokens(current_user, db)

    return ChangePasswordResponse(
        message="Password updated successfully. Previous sessions have been signed out.",
        access_token=tokens.access_token,
        refresh_token=tokens.refresh_token,
        token_type=tokens.token_type,
        expires_in=tokens.expires_in,
    )


@router.get(
    "/me",
    response_model=UserResponse,
    summary="Get current authenticated user information"
)
async def get_me(
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    profile_id = await db.scalar(select(Profile.id).where(Profile.user_id == current_user.id))
    return UserResponse(
        id=str(current_user.id),
        email=current_user.email,
        full_name=current_user.full_name,
        is_active=current_user.is_active,
        is_verified=current_user.is_verified,
        profile_completed=(profile_id is not None),
        created_at=current_user.created_at,
    )

