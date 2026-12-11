from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_current_active_user
from app.core.database import get_db
from app.models.user import Profile, User
from app.schemas.profile import (
    ProfileCreateRequest,
    ProfileResponse,
    ProfileUpdateRequest,
)

router = APIRouter()


@router.post(
    "",
    response_model=ProfileResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create profile for current user"
)
async def create_profile(
    data: ProfileCreateRequest,
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    # Check if profile already exists
    result = await db.execute(select(Profile).where(Profile.user_id == current_user.id))
    existing_profile = result.scalar_one_or_none()
    if existing_profile:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="A profile already exists for this account. Use PUT to update it.",
        )

    profile = Profile(
        user_id=current_user.id,
        age=data.age,
        gender=data.gender.strip(),
        height_cm=data.height_cm,
        weight_kg=data.weight_kg,
        skin_type=data.skin_type.strip(),
        allergies=data.allergies.strip() if data.allergies else None,
    )
    db.add(profile)
    await db.flush()

    return ProfileResponse(
        id=str(profile.id),
        user_id=str(profile.user_id),
        age=profile.age,
        gender=profile.gender,
        height_cm=profile.height_cm,
        weight_kg=profile.weight_kg,
        skin_type=profile.skin_type,
        allergies=profile.allergies,
        created_at=profile.created_at,
        updated_at=profile.updated_at,
    )


@router.get(
    "/me",
    response_model=ProfileResponse,
    summary="Get current user's profile"
)
async def get_my_profile(
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(select(Profile).where(Profile.user_id == current_user.id))
    profile = result.scalar_one_or_none()

    if not profile:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Profile not found. Please complete profile setup.",
        )

    return ProfileResponse(
        id=str(profile.id),
        user_id=str(profile.user_id),
        age=profile.age,
        gender=profile.gender,
        height_cm=profile.height_cm,
        weight_kg=profile.weight_kg,
        skin_type=profile.skin_type,
        allergies=profile.allergies,
        created_at=profile.created_at,
        updated_at=profile.updated_at,
    )


@router.put(
    "/me",
    response_model=ProfileResponse,
    summary="Update current user's profile"
)
async def update_my_profile(
    data: ProfileUpdateRequest,
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(select(Profile).where(Profile.user_id == current_user.id))
    profile = result.scalar_one_or_none()

    if not profile:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Profile not found. Please complete initial profile setup.",
        )

    if data.age is not None:
        profile.age = data.age
    if data.gender is not None:
        profile.gender = data.gender.strip()
    if data.height_cm is not None:
        profile.height_cm = data.height_cm
    if data.weight_kg is not None:
        profile.weight_kg = data.weight_kg
    if data.skin_type is not None:
        profile.skin_type = data.skin_type.strip()
    if data.allergies is not None:
        profile.allergies = data.allergies.strip() if data.allergies else None

    await db.flush()

    return ProfileResponse(
        id=str(profile.id),
        user_id=str(profile.user_id),
        age=profile.age,
        gender=profile.gender,
        height_cm=profile.height_cm,
        weight_kg=profile.weight_kg,
        skin_type=profile.skin_type,
        allergies=profile.allergies,
        created_at=profile.created_at,
        updated_at=profile.updated_at,
    )

