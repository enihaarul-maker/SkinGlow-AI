from datetime import datetime
from typing import Optional
from pydantic import BaseModel, ConfigDict, Field


class ProfileCreateRequest(BaseModel):
    age: int = Field(..., ge=1, le=120, description="Age in years")
    gender: str = Field(..., min_length=1, max_length=50)
    height_cm: float = Field(..., ge=30.0, le=300.0, allow_inf_nan=False, description="Height in centimeters")
    weight_kg: float = Field(..., ge=10.0, le=400.0, allow_inf_nan=False, description="Weight in kilograms")
    skin_type: str = Field(..., min_length=2, max_length=50, description="Oily, Dry, Combination, Normal, Sensitive")
    allergies: Optional[str] = Field(None, max_length=1000, description="Known skin allergies or ingredient sensitivities")


class ProfileUpdateRequest(BaseModel):
    age: Optional[int] = Field(None, ge=1, le=120)
    gender: Optional[str] = Field(None, min_length=1, max_length=50)
    height_cm: Optional[float] = Field(None, ge=30.0, le=300.0, allow_inf_nan=False)
    weight_kg: Optional[float] = Field(None, ge=10.0, le=400.0, allow_inf_nan=False)
    skin_type: Optional[str] = Field(None, min_length=2, max_length=50)
    allergies: Optional[str] = Field(None, max_length=1000)


class ProfileResponse(BaseModel):
    id: str
    user_id: str
    age: int
    gender: str
    height_cm: float
    weight_kg: float
    skin_type: str
    allergies: Optional[str] = None
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)


