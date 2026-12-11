import json
from pathlib import Path
from typing import List, Optional, Union
from pydantic import AnyHttpUrl, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parent.parent.parent
ENV_PATH = BASE_DIR / ".env"


class Settings(BaseSettings):
    ENVIRONMENT: str = "development"
    PROJECT_NAME: str = "Skin Glow API"
    API_V1_STR: str = "/api/v1"

    # JWT Security
    SECRET_KEY: str = "default_dev_secret_key_please_change_in_production"
    ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 60
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7
    PASSWORD_RESET_TOKEN_EXPIRE_MINUTES: int = 15
    PASSWORD_RESET_URL_BASE: str = "http://127.0.0.1:8080/reset-password"

    # Optional Email / SMTP Configuration for Password Reset Delivery
    SMTP_HOST: Optional[str] = None
    SMTP_PORT: int = 587
    SMTP_USERNAME: Optional[str] = None
    SMTP_USER: Optional[str] = None  # Legacy alias supported as fallback
    SMTP_PASSWORD: Optional[str] = None
    SMTP_FROM_EMAIL: Optional[str] = None
    SMTP_USE_TLS: bool = True

    @property
    def smtp_username(self) -> Optional[str]:
        val = self.SMTP_USERNAME or self.SMTP_USER
        if val and val.strip():
            return val.strip()
        return None

    @property
    def is_email_configured(self) -> bool:
        return bool(
            self.SMTP_HOST
            and self.SMTP_HOST.strip()
            and ((self.SMTP_FROM_EMAIL and self.SMTP_FROM_EMAIL.strip()) or self.smtp_username)
        )

    # Database
    DATABASE_URL: str = "sqlite+aiosqlite:///./skinglow_dev.db"

    # CORS
    BACKEND_CORS_ORIGINS: List[str] = ["*"]

    # Secure Storage & Uploads
    STORAGE_DIR: Path = BASE_DIR / "storage"
    UPLOAD_DIR: Path = BASE_DIR / "storage" / "uploads"
    MAX_UPLOAD_SIZE_BYTES: int = 10 * 1024 * 1024  # 10 MB
    ALLOWED_IMAGE_TYPES: List[str] = ["image/jpeg", "image/png", "image/webp"]
    MIN_IMAGE_DIMENSION: int = 200
    MAX_IMAGE_DIMENSION: int = 4096
    BLUR_THRESHOLD: float = 60.0
    MIN_BRIGHTNESS: float = 40.0
    MAX_BRIGHTNESS: float = 230.0

    @field_validator("BACKEND_CORS_ORIGINS", mode="before")
    @classmethod
    def assemble_cors_origins(cls, v: Union[str, List[str]]) -> List[str]:
        if isinstance(v, str) and not v.startswith("["):
            return [i.strip() for i in v.split(",") if i.strip()]
        elif isinstance(v, str) and v.startswith("["):
            try:
                return json.loads(v)
            except Exception:
                return ["*"]
        return v

    model_config = SettingsConfigDict(
        env_file=[str(ENV_PATH), ".env"],
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )


settings = Settings()


