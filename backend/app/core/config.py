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
    BACKEND_BASE_URL: str = "http://127.0.0.1:8000"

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

    # CORS (explicit origins only; production defaults empty and never auto-allows localhost or '*')
    BACKEND_CORS_ORIGINS: Union[List[str], str] = []
    BACKEND_CORS_ORIGIN_REGEX: Optional[str] = None

    # Auth Rate Limiting Middleware
    AUTH_RATE_LIMIT_ENABLED: Optional[bool] = None
    AUTH_RATE_LIMIT_MAX_REQUESTS: int = 30
    AUTH_RATE_LIMIT_WINDOW_SECONDS: int = 60

    @property
    def effective_auth_rate_limit_enabled(self) -> bool:
        if self.AUTH_RATE_LIMIT_ENABLED is not None:
            return bool(self.AUTH_RATE_LIMIT_ENABLED)
        return self.ENVIRONMENT.strip().lower() != "testing"

    def get_effective_cors(self) -> tuple[List[str], Optional[str]]:
        """Return safe explicit CORS origins (never '*') plus loopback/configured regex when needed."""
        explicit = [
            o.strip().rstrip("/")
            for o in self.BACKEND_CORS_ORIGINS
            if o and o.strip() and o.strip() != "*"
        ]
        custom_regex = (
            self.BACKEND_CORS_ORIGIN_REGEX.strip()
            if self.BACKEND_CORS_ORIGIN_REGEX and self.BACKEND_CORS_ORIGIN_REGEX.strip()
            else None
        )
        if self.ENVIRONMENT.strip().lower() == "production":
            return explicit, custom_regex
        dev_defaults = [
            "http://localhost:8080",
            "http://127.0.0.1:8080",
            "http://localhost:3000",
            "http://127.0.0.1:3000",
        ]
        backend_origin = self.BACKEND_BASE_URL.strip().rstrip("/")
        if backend_origin and backend_origin != "*":
            dev_defaults.append(backend_origin)
        for d in dev_defaults:
            if d not in explicit:
                explicit.append(d)
        # Support ephemeral loopback ports in dev/testing unless overridden by BACKEND_CORS_ORIGIN_REGEX
        dev_regex = custom_regex or r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"
        return explicit, dev_regex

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
        if isinstance(v, str):
            raw = v.strip()
            if raw.startswith("["):
                try:
                    parsed = json.loads(raw)
                    return [str(i).strip() for i in parsed if str(i).strip()] if isinstance(parsed, list) else []
                except Exception:
                    return []
            return [i.strip() for i in raw.split(",") if i.strip()]
        return v

    model_config = SettingsConfigDict(
        env_file=[str(ENV_PATH), ".env"],
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )


settings = Settings()


