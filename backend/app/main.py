from collections import defaultdict, deque
from contextlib import asynccontextmanager
import math
import posixpath
import re
import time
from fastapi import FastAPI, Request, status
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import inspect, text
from app.api.v1.api_router import api_router
from app.core.config import Settings, settings
from app.core.database import AsyncSessionLocal, Base, engine
from app.core.security import warm_auth_executor

_RATE_LIMITED_AUTH_SUFFIXES = (
    "/auth/login",
    "/auth/token",
    "/auth/forgot-password",
    "/auth/reset-password",
)


def _sanitize_nonfinite_floats(obj):
    """Recursively replace NaN/Inf floats so validation error JSON serialization never crashes."""
    if isinstance(obj, float):
        return obj if math.isfinite(obj) else str(obj)
    if isinstance(obj, bytes):
        return obj.decode("utf-8", errors="replace")
    if isinstance(obj, dict):
        return {k: _sanitize_nonfinite_floats(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple)):
        return [_sanitize_nonfinite_floats(v) for v in obj]
    return obj


class SecurityHeadersMiddleware:
    """Lightweight ASGI middleware injecting standard HTTP hardening headers."""

    def __init__(self, app, api_v1_str: str | None = None):
        self.app = app
        self.api_v1_str = api_v1_str if api_v1_str is not None else settings.API_V1_STR

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        path = scope.get("path", "")
        is_https = str(scope.get("scheme", "")).lower() == "https"

        async def send_with_security_headers(message):
            if message["type"] == "http.response.start":
                raw_headers = list(message.get("headers", []))
                existing = {k.lower() for k, _ in raw_headers}

                def _add(name: bytes, value: bytes) -> None:
                    if name.lower() not in existing:
                        raw_headers.append((name, value))
                        existing.add(name.lower())

                _add(b"x-content-type-options", b"nosniff")
                _add(b"x-frame-options", b"DENY")
                _add(b"referrer-policy", b"strict-origin-when-cross-origin")
                _add(b"permissions-policy", b"camera=(), microphone=(), geolocation=()")
                if is_https:
                    _add(b"strict-transport-security", b"max-age=31536000; includeSubDomains")

                if not path.startswith(("/docs", "/redoc")):
                    _add(b"content-security-policy", b"default-src 'none'; frame-ancestors 'none'")
                if path.startswith(f"{self.api_v1_str}/auth/") or path.startswith(f"{self.api_v1_str}/profile"):
                    _add(b"cache-control", b"no-store")

                message["headers"] = raw_headers
            await send(message)

        await self.app(scope, receive, send_with_security_headers)


class AuthRateLimitMiddleware:
    """Sliding-window per-client IP rate limiter for sensitive authentication endpoints."""

    def __init__(
        self,
        app,
        max_requests: int = 30,
        window_seconds: int = 60,
        enabled: bool | None = None,
        app_settings: Settings | None = None,
        max_tracked_keys: int = 10000,
    ):
        self.app = app
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self.enabled_override = enabled
        self._settings = app_settings or settings
        self.max_tracked_keys = max_tracked_keys
        self._hits: dict[str, deque[float]] = defaultdict(deque)
        self._last_prune: float = 0.0

    def _is_enabled(self) -> bool:
        if self.enabled_override is not None:
            return self.enabled_override
        return self._settings.effective_auth_rate_limit_enabled

    def _normalize_rate_limited_target(self, raw_path: str) -> str | None:
        collapsed = re.sub(r"/+", "/", (raw_path or "").strip())
        normalized = posixpath.normpath("/" + collapsed.lstrip("/")).rstrip("/").lower()
        api_prefix = self._settings.API_V1_STR.rstrip("/").lower()
        for suffix in _RATE_LIMITED_AUTH_SUFFIXES:
            if normalized == f"{api_prefix}{suffix}" or normalized == suffix:
                return suffix
        return None

    def _prune_stale_hits(self, cutoff: float, now: float, force: bool = False) -> None:
        if not force and (now - self._last_prune) < float(self.window_seconds) and len(self._hits) < self.max_tracked_keys:
            return
        self._last_prune = now
        stale_keys = []
        for k, bucket in self._hits.items():
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()
            if not bucket:
                stale_keys.append(k)
        for k in stale_keys:
            del self._hits[k]

    def reset(self) -> None:
        self._hits.clear()
        self._last_prune = 0.0

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or not self._is_enabled():
            await self.app(scope, receive, send)
            return

        method = scope.get("method", "GET").upper()
        target_suffix = self._normalize_rate_limited_target(scope.get("path", "")) if method == "POST" else None
        if target_suffix is not None:
            client = scope.get("client")
            client_ip = client[0] if client else "unknown"
            key = f"{client_ip}:{target_suffix}"
            now = time.monotonic()
            cutoff = now - float(self.window_seconds)
            self._prune_stale_hits(cutoff, now)
            bucket = self._hits.get(key)
            if bucket is not None:
                while bucket and bucket[0] <= cutoff:
                    bucket.popleft()
                if not bucket:
                    del self._hits[key]
                    bucket = None
            if bucket is not None and len(bucket) >= self.max_requests:
                retry_after = max(1, math.ceil((bucket[0] + float(self.window_seconds)) - now))
                resp = JSONResponse(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    content={"detail": "Too many authentication requests. Please try again later."},
                    headers={"Retry-After": str(retry_after)},
                )
                await resp(scope, receive, send)
                return
            if bucket is None:
                if len(self._hits) >= self.max_tracked_keys:
                    self._prune_stale_hits(cutoff, now, force=True)
                    while len(self._hits) >= self.max_tracked_keys:
                        oldest_key = next(iter(self._hits))
                        del self._hits[oldest_key]
                bucket = deque()
                self._hits[key] = bucket
            bucket.append(now)

        await self.app(scope, receive, send)


def _ensure_auth_schema_columns(sync_conn) -> None:
    """Safely add new auth columns when connecting to an existing dev database."""
    inspector = inspect(sync_conn)
    if "users" in inspector.get_table_names():
        existing_cols = {col["name"] for col in inspector.get_columns("users")}
        if "token_version" not in existing_cols:
            sync_conn.execute(
                text("ALTER TABLE users ADD COLUMN token_version INTEGER NOT NULL DEFAULT 1")
            )


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup: ensure tables, incremental auth columns, and pre-warmed auth thread pool exist
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
        await conn.run_sync(_ensure_auth_schema_columns)
    warm_auth_executor()
    yield
    # Shutdown: dispose database pool
    await engine.dispose()


def create_app(app_settings: Settings | None = None) -> FastAPI:
    """Create and configure a FastAPI instance for the given Settings."""
    cfg = app_settings or settings
    is_production = cfg.ENVIRONMENT.strip().lower() == "production"

    application = FastAPI(
        title=cfg.PROJECT_NAME,
        description="Skin Glow - AI Skin Analysis & Skincare Recommendation REST API",
        version="1.0.0",
        docs_url=None if is_production else "/docs",
        redoc_url=None if is_production else "/redoc",
        openapi_url=None if is_production else f"{cfg.API_V1_STR}/openapi.json",
        lifespan=lifespan,
    )

    @application.exception_handler(RequestValidationError)
    async def validation_exception_handler(_request: Request, exc: RequestValidationError):
        """Ensure non-finite float inputs or malformed values return clean HTTP 422 JSON."""
        safe_errors = _sanitize_nonfinite_floats(jsonable_encoder(exc.errors(), custom_encoder={float: lambda v: v if math.isfinite(v) else str(v)}))
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content={"detail": safe_errors},
        )

    # HTTP Hardening & Rate Limit Middleware
    application.add_middleware(SecurityHeadersMiddleware, api_v1_str=cfg.API_V1_STR)
    application.add_middleware(
        AuthRateLimitMiddleware,
        max_requests=cfg.AUTH_RATE_LIMIT_MAX_REQUESTS,
        window_seconds=cfg.AUTH_RATE_LIMIT_WINDOW_SECONDS,
        app_settings=cfg,
    )

    # CORS Middleware for Flutter Client (explicit origins/regex, never wildcard '*' + credentials)
    cors_origins, cors_origin_regex = cfg.get_effective_cors()
    application.add_middleware(
        CORSMiddleware,
        allow_origins=cors_origins,
        allow_origin_regex=cors_origin_regex,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    # Register API v1 routes
    application.include_router(api_router, prefix=cfg.API_V1_STR)

    @application.get(
        "/health",
        tags=["System"],
        status_code=status.HTTP_200_OK,
        summary="Service Health Check"
    )
    async def health_check():
        """Verify backend and database connectivity."""
        db_status = "healthy"
        try:
            async with AsyncSessionLocal() as session:
                await session.execute(text("SELECT 1"))
        except Exception as e:
            db_status = f"unhealthy: {str(e)}"

        return {
            "status": "online",
            "service": cfg.PROJECT_NAME,
            "database": db_status,
            "environment": cfg.ENVIRONMENT,
        }

    return application


app = create_app()

