from datetime import datetime, timezone
from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from app.core.config import settings
from app.core.database import get_db
from app.core.security import decode_token, ensure_utc
from app.models.user import User, UserSession

oauth2_scheme = OAuth2PasswordBearer(tokenUrl=f"{settings.API_V1_STR}/auth/token")


async def get_current_user(
    token: str = Depends(oauth2_scheme),
    db: AsyncSession = Depends(get_db),
) -> User:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )

    payload = decode_token(token)
    if payload is None:
        raise credentials_exception

    user_id: str = payload.get("sub")
    token_type: str = payload.get("type")

    if user_id is None or token_type != "access":
        raise credentials_exception

    result = await db.execute(select(User).where(User.id == user_id))
    user = result.scalar_one_or_none()

    if user is None:
        raise credentials_exception

    token_tv = payload.get("tv")
    if token_tv is not None:
        try:
            if int(token_tv) != int(user.token_version):
                raise credentials_exception
        except (TypeError, ValueError):
            raise credentials_exception

    session_id = payload.get("sid")
    if session_id:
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
            or ensure_utc(session.expires_at) <= datetime.now(timezone.utc)
        ):
            raise credentials_exception

    return user


async def get_current_active_user(
    current_user: User = Depends(get_current_user),
) -> User:
    if not current_user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Inactive user account",
        )
    return current_user

