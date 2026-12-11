from contextlib import asynccontextmanager
from fastapi import FastAPI, status
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import inspect, text
from app.api.v1.api_router import api_router
from app.core.config import settings
from app.core.database import AsyncSessionLocal, Base, engine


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
    # Startup: ensure tables and incremental auth columns exist
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
        await conn.run_sync(_ensure_auth_schema_columns)
    yield
    # Shutdown: dispose database pool
    await engine.dispose()


app = FastAPI(
    title=settings.PROJECT_NAME,
    description="Skin Glow - AI Skin Analysis & Skincare Recommendation REST API",
    version="1.0.0",
    lifespan=lifespan,
)

# CORS Middleware for Flutter Client
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.BACKEND_CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Register API v1 routes
app.include_router(api_router, prefix=settings.API_V1_STR)


@app.get(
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
        "service": settings.PROJECT_NAME,
        "database": db_status,
        "environment": settings.ENVIRONMENT,
    }

