import os
import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient
from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool, StaticPool

os.environ["ENVIRONMENT"] = "testing"

from app.core.config import settings
from app.core.database import Base, get_db
from app.main import app

# Determine isolated test database URL
dev_url = make_url(settings.DATABASE_URL)

if dev_url.drivername.startswith("postgresql"):
    # Target exclusively skinglow_test_db
    test_url_obj = dev_url.set(database="skinglow_test_db")
    TEST_DATABASE_URL = test_url_obj.render_as_string(hide_password=False)
    TARGET_DB_NAME = "skinglow_test_db"
else:
    TEST_DATABASE_URL = "sqlite+aiosqlite:///:memory:"
    TARGET_DB_NAME = ":memory:"

# ---------------------------------------------------------------------------
# STRICT SAFETY CHECKS (Requirement 4)
# ---------------------------------------------------------------------------
# 1. Hard check: Never allow running against the development database
if TARGET_DB_NAME == "skinglow_db":
    raise RuntimeError(
        "CRITICAL SAFETY ABORT: Pytest target database is 'skinglow_db'! "
        "Automated tests are strictly forbidden from connecting to the development database."
    )

# 2. Strict check: Database name must explicitly contain 'test'
if "test" not in TARGET_DB_NAME.lower() and TARGET_DB_NAME != ":memory:":
    raise RuntimeError(
        f"CRITICAL SAFETY ABORT: Target database '{TARGET_DB_NAME}' does not contain 'test' in its name. "
        "Automated tests must run against an isolated test database."
    )

# Rebind in-memory settings.DATABASE_URL for test process consistency
settings.DATABASE_URL = TEST_DATABASE_URL

if TEST_DATABASE_URL.startswith("postgresql"):
    test_engine = create_async_engine(
        TEST_DATABASE_URL,
        poolclass=NullPool,
    )
else:
    test_engine = create_async_engine(
        TEST_DATABASE_URL,
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )

TestAsyncSessionLocal = async_sessionmaker(
    bind=test_engine,
    class_=AsyncSession,
    expire_on_commit=False,
    autoflush=False,
)


@pytest_asyncio.fixture(autouse=True)
async def setup_db():
    """
    Creates tables before each test and cleans up afterward.
    Includes runtime verification of target database name before executing any DDL or DML.
    """
    async with test_engine.begin() as conn:
        if TEST_DATABASE_URL.startswith("postgresql"):
            live_db = await conn.scalar(text("SELECT current_database()"))
            if live_db != "skinglow_test_db":
                raise RuntimeError(
                    f"CRITICAL SAFETY ABORT: Connected to '{live_db}' instead of 'skinglow_test_db'. "
                    "Aborting to protect non-test database from schema modifications."
                )
        await conn.run_sync(Base.metadata.create_all)
        from app.main import _ensure_auth_schema_columns

        await conn.run_sync(_ensure_auth_schema_columns)

    yield

    async with test_engine.begin() as conn:
        if TEST_DATABASE_URL.startswith("postgresql"):
            live_db = await conn.scalar(text("SELECT current_database()"))
            if live_db != "skinglow_test_db":
                raise RuntimeError(
                    f"CRITICAL SAFETY ABORT: Connected to '{live_db}' instead of 'skinglow_test_db'. "
                    "Aborting to protect non-test database from truncate."
                )
            await conn.execute(
                text(
                    "TRUNCATE TABLE recommendations, analysis_metrics, image_metadata, "
                    "analyses, profiles, password_reset_tokens, user_sessions, users CASCADE;"
                )
            )
        else:
            await conn.run_sync(Base.metadata.drop_all)


@pytest_asyncio.fixture
async def client():
    async def override_get_db():
        async with TestAsyncSessionLocal() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise
            finally:
                await session.close()

    app.dependency_overrides[get_db] = override_get_db
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac
    app.dependency_overrides.clear()
