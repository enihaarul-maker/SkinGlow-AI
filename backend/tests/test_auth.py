import pytest
from httpx import AsyncClient
from app.core.security import verify_password


@pytest.mark.asyncio
async def test_register_user_success(client: AsyncClient):
    """Test successful user registration."""
    payload = {
        "email": "sarah.connor@example.com",
        "password": "SecurePassword123!",
        "full_name": "Sarah Connor"
    }
    response = await client.post("/api/v1/auth/register", json=payload)
    assert response.status_code == 201
    data = response.json()
    assert data["email"] == "sarah.connor@example.com"
    assert data["full_name"] == "Sarah Connor"
    assert "id" in data
    assert data["is_active"] is True
    assert data["profile_completed"] is False
    assert "password" not in data
    assert "hashed_password" not in data


@pytest.mark.asyncio
async def test_register_duplicate_email(client: AsyncClient):
    """Test registering with an existing email returns 400 Bad Request."""
    payload = {
        "email": "duplicate@example.com",
        "password": "Password123!",
        "full_name": "Original User"
    }
    res1 = await client.post("/api/v1/auth/register", json=payload)
    assert res1.status_code == 201

    # Attempt duplicate
    res2 = await client.post("/api/v1/auth/register", json=payload)
    assert res2.status_code == 400
    assert "already exists" in res2.json()["detail"].lower()


@pytest.mark.asyncio
async def test_login_success_and_jwt(client: AsyncClient):
    """Test login with correct credentials yields valid access & refresh tokens."""
    # Register user
    reg_payload = {
        "email": "login.test@example.com",
        "password": "MySecretPassword456!",
        "full_name": "Login Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    # Login
    login_payload = {
        "email": "login.test@example.com",
        "password": "MySecretPassword456!"
    }
    response = await client.post("/api/v1/auth/login", json=login_payload)
    assert response.status_code == 200
    data = response.json()
    assert "access_token" in data
    assert "refresh_token" in data
    assert data["token_type"] == "bearer"
    assert data["expires_in"] > 0


@pytest.mark.asyncio
async def test_login_invalid_password(client: AsyncClient):
    """Test login with wrong password returns 401 Unauthorized."""
    reg_payload = {
        "email": "wrongpw@example.com",
        "password": "CorrectPassword123!",
        "full_name": "Password Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    # Wrong password
    login_payload = {
        "email": "wrongpw@example.com",
        "password": "WrongPassword999!"
    }
    response = await client.post("/api/v1/auth/login", json=login_payload)
    assert response.status_code == 401
    assert "invalid" in response.json()["detail"].lower()


@pytest.mark.asyncio
async def test_get_current_user_me(client: AsyncClient):
    """Test accessing protected /me endpoint with Bearer token."""
    reg_payload = {
        "email": "me.endpoint@example.com",
        "password": "Password12345!",
        "full_name": "Me Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    # Login
    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": "me.endpoint@example.com", "password": "Password12345!"}
    )
    token = login_res.json()["access_token"]

    # Access /me with token
    headers = {"Authorization": f"Bearer {token}"}
    me_res = await client.get("/api/v1/auth/me", headers=headers)
    assert me_res.status_code == 200
    assert me_res.json()["email"] == "me.endpoint@example.com"
    assert me_res.json()["full_name"] == "Me Tester"

    # Access /me without token fails
    unauth_res = await client.get("/api/v1/auth/me")
    assert unauth_res.status_code == 401


@pytest.mark.asyncio
async def test_token_refresh_flow(client: AsyncClient):
    """Test refreshing an access token with a valid refresh token."""
    reg_payload = {
        "email": "refresh.flow@example.com",
        "password": "Password9876!",
        "full_name": "Refresh Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": "refresh.flow@example.com", "password": "Password9876!"}
    )
    refresh_token = login_res.json()["refresh_token"]

    # Refresh
    refresh_res = await client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": refresh_token}
    )
    assert refresh_res.status_code == 200
    new_data = refresh_res.json()
    assert "access_token" in new_data
    assert "refresh_token" in new_data


@pytest.mark.asyncio
async def test_oauth2_form_token_login_success(client: AsyncClient):
    """Test Swagger-compatible OAuth2 password flow form login at /api/v1/auth/token."""
    reg_payload = {
        "email": "form.swagger@example.com",
        "password": "SwaggerPassword123!",
        "full_name": "Swagger Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    # Submit form-encoded data (as Swagger UI Authorize does)
    form_data = {
        "username": "form.swagger@example.com",
        "password": "SwaggerPassword123!"
    }
    response = await client.post(
        "/api/v1/auth/token",
        data=form_data,
        headers={"Content-Type": "application/x-www-form-urlencoded"}
    )
    assert response.status_code == 200
    data = response.json()
    assert "access_token" in data
    assert "refresh_token" in data
    assert data["token_type"] == "bearer"

    # Verify token can access protected endpoints
    me_res = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {data['access_token']}"}
    )
    assert me_res.status_code == 200
    assert me_res.json()["email"] == "form.swagger@example.com"


@pytest.mark.asyncio
async def test_oauth2_form_token_login_invalid_password(client: AsyncClient):
    """Test Swagger OAuth2 form login with wrong password returns 401."""
    reg_payload = {
        "email": "form.wrong@example.com",
        "password": "CorrectPassword123!",
        "full_name": "Wrong Form Tester"
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    form_data = {
        "username": "form.wrong@example.com",
        "password": "IncorrectPassword999!"
    }
    response = await client.post(
        "/api/v1/auth/token",
        data=form_data,
        headers={"Content-Type": "application/x-www-form-urlencoded"}
    )
    assert response.status_code == 401
    assert "invalid" in response.json()["detail"].lower()


@pytest.mark.asyncio
async def test_logout_invalidates_session_and_logout_all(client: AsyncClient):
    """Verify single-session logout and logout_all revocation across access & refresh tokens."""
    reg_payload = {
        "email": "logout.test@example.com",
        "password": "Password123!",
        "full_name": "Logout Tester",
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    # Create two concurrent sessions (e.g., phone + desktop)
    s1 = (await client.post("/api/v1/auth/login", json={"email": reg_payload["email"], "password": reg_payload["password"]})).json()
    s2 = (await client.post("/api/v1/auth/login", json={"email": reg_payload["email"], "password": reg_payload["password"]})).json()

    # Logout session 1 only
    logout_res = await client.post(
        "/api/v1/auth/logout",
        headers={"Authorization": f"Bearer {s1['access_token']}"},
        json={"refresh_token": s1["refresh_token"], "logout_all": False},
    )
    assert logout_res.status_code == 200

    # Session 1 access & refresh tokens must both be rejected
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {s1['access_token']}"})).status_code == 401
    assert (await client.post("/api/v1/auth/refresh", json={"refresh_token": s1["refresh_token"]})).status_code == 401

    # Session 2 still works until logout_all
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {s2['access_token']}"})).status_code == 200

    logout_all_res = await client.post(
        "/api/v1/auth/logout",
        headers={"Authorization": f"Bearer {s2['access_token']}"},
        json={"logout_all": True},
    )
    assert logout_all_res.status_code == 200
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {s2['access_token']}"})).status_code == 401
    assert (await client.post("/api/v1/auth/refresh", json={"refresh_token": s2["refresh_token"]})).status_code == 401


@pytest.mark.asyncio
async def test_refresh_token_rotation_blocks_replay(client: AsyncClient):
    """Verify refresh tokens are single-use and replaying an old token revokes the session."""
    reg_payload = {
        "email": "rotate.test@example.com",
        "password": "Password123!",
        "full_name": "Rotate Tester",
    }
    await client.post("/api/v1/auth/register", json=reg_payload)

    tokens = (await client.post("/api/v1/auth/login", json={"email": reg_payload["email"], "password": reg_payload["password"]})).json()
    old_refresh = tokens["refresh_token"]

    rot_res = await client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert rot_res.status_code == 200
    rotated = rot_res.json()
    assert rotated["refresh_token"] != old_refresh
    assert rotated["access_token"] != tokens["access_token"]

    # Replay of old refresh token fails and revokes compromised session
    replay_res = await client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert replay_res.status_code == 401

    # Newly rotated tokens from that compromised session are now revoked too
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {rotated['access_token']}"})).status_code == 401


@pytest.mark.asyncio
async def test_forgot_and_reset_password_flow_single_use_and_hashed_storage(
    client: AsyncClient, monkeypatch
):
    """Verify SMTP reset-link delivery, zero API token exposure, hashed DB storage, single-use reset, and expiry."""
    from datetime import datetime, timedelta, timezone
    import re
    import smtplib
    from urllib.parse import parse_qs, urlparse
    from sqlalchemy import select
    from app.core.config import settings
    from app.core.database import get_db
    from app.main import app
    from app.models.user import PasswordResetToken

    email = "reset.user@example.com"
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": "OldPassword123!", "full_name": "Reset Tester"},
    )
    old_session = (await client.post("/api/v1/auth/login", json={"email": email, "password": "OldPassword123!"})).json()

    sent_emails: list[str] = []

    class _FakeSMTP:
        def __init__(self, host, port, timeout=10):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def ehlo(self):
            pass

        def starttls(self):
            pass

        def login(self, user, pw):
            pass

        def send_message(self, msg):
            sent_emails.append(msg.get_content())

    with monkeypatch.context() as m:
        m.setattr(settings, "SMTP_HOST", "smtp.example.org")
        m.setattr(settings, "SMTP_FROM_EMAIL", "noreply@example.org")
        m.setattr(smtplib, "SMTP", _FakeSMTP)

        forgot_res = await client.post("/api/v1/auth/forgot-password", json={"email": email})
        assert forgot_res.status_code == 200
        forgot_data = forgot_res.json()
        assert forgot_data["email_sent"] is True
        assert forgot_data["delivery_mode"] == "email"
        assert forgot_data["expires_in_minutes"] == 15
        assert "dev_reset_token" not in forgot_data

        # Nonexistent email must return identical response and send zero emails
        unknown_res = await client.post("/api/v1/auth/forgot-password", json={"email": "nobody@example.com"})
        assert unknown_res.status_code == 200
        assert unknown_res.json() == forgot_data
        assert len(sent_emails) == 1

    # Extract single-use reset link from SMTP email body
    match = re.search(r"https?://[^\s]+", sent_emails[0])
    assert match is not None
    parsed_link = urlparse(match.group(0))
    raw_token = parse_qs(parsed_link.query)["token"][0]
    assert "." in raw_token

    # Verify plaintext reset token is NEVER stored in database
    db_gen = app.dependency_overrides[get_db]()
    db_session = await db_gen.__anext__()
    try:
        rows = (await db_session.execute(select(PasswordResetToken))).scalars().all()
        assert len(rows) == 1
        assert rows[0].hashed_token != raw_token
        assert raw_token.split(".", 1)[1] not in rows[0].hashed_token
        assert rows[0].used_at is None
    finally:
        await db_gen.aclose()

    # Complete reset using emailed token
    reset_res = await client.post(
        "/api/v1/auth/reset-password",
        json={"token": raw_token, "new_password": "NewPassword456!"},
    )
    assert reset_res.status_code == 200

    # Token cannot be reused
    reuse_res = await client.post(
        "/api/v1/auth/reset-password",
        json={"token": raw_token, "new_password": "AnotherPassword789!"},
    )
    assert reuse_res.status_code == 400
    assert "already been used" in reuse_res.json()["detail"].lower()

    # Pre-reset session & old password invalidated; new password works
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {old_session['access_token']}"})).status_code == 401
    assert (await client.post("/api/v1/auth/login", json={"email": email, "password": "OldPassword123!"})).status_code == 401
    assert (await client.post("/api/v1/auth/login", json={"email": email, "password": "NewPassword456!"})).status_code == 200

    # Request second reset email and verify expiry enforcement
    with monkeypatch.context() as m:
        m.setattr(settings, "SMTP_HOST", "smtp.example.org")
        m.setattr(settings, "SMTP_FROM_EMAIL", "noreply@example.org")
        m.setattr(smtplib, "SMTP", _FakeSMTP)
        await client.post("/api/v1/auth/forgot-password", json={"email": email})
    assert len(sent_emails) == 2
    exp_match = re.search(r"https?://[^\s]+", sent_emails[1])
    exp_token = parse_qs(urlparse(exp_match.group(0)).query)["token"][0]

    db_gen2 = app.dependency_overrides[get_db]()
    db_session2 = await db_gen2.__anext__()
    try:
        prefix = exp_token.split(".", 1)[0]
        rec = (await db_session2.execute(select(PasswordResetToken).where(PasswordResetToken.token_prefix == prefix))).scalar_one()
        rec.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        await db_session2.commit()
    finally:
        await db_gen2.aclose()

    expired_res = await client.post(
        "/api/v1/auth/reset-password",
        json={"token": exp_token, "new_password": "ExpiredAttemptPassword1!"},
    )
    assert expired_res.status_code == 400
    assert "expired" in expired_res.json()["detail"].lower()


@pytest.mark.asyncio
async def test_forgot_password_unavailable_when_smtp_not_configured_or_failing(
    client: AsyncClient, monkeypatch
):
    """Verify forgot-password never exposes tokens and reports unavailability honestly when SMTP is missing or failing."""
    import smtplib
    from sqlalchemy import func, select
    from app.core.config import settings
    from app.core.database import get_db
    from app.main import app
    from app.models.user import PasswordResetToken

    email = "smtp.unavailable@example.com"
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": "ProdPassword123!", "full_name": "Unavailable Tester"},
    )

    # 1. Unconfigured SMTP in both development and production: never issue/expose token
    for env_name in ("development", "production"):
        with monkeypatch.context() as m:
            m.setattr(settings, "ENVIRONMENT", env_name)
            m.setattr(settings, "SMTP_HOST", None)
            m.setattr(settings, "SMTP_FROM_EMAIL", None)
            res = await client.post("/api/v1/auth/forgot-password", json={"email": email})
        assert res.status_code == 200
        body = res.json()
        assert body["email_sent"] is False
        assert body["delivery_mode"] == "unavailable"
        assert "temporarily unavailable" in body["message"].lower()
        assert "dev_reset_token" not in body

    # 2. Configured SMTP raising delivery error: reports unavailable, exposes zero tokens, creates zero lingering tokens
    class _FailingSMTP:
        def __init__(self, host, port, timeout=10):
            raise OSError("SMTP connection refused")

    with monkeypatch.context() as m:
        m.setattr(settings, "ENVIRONMENT", "development")
        m.setattr(settings, "SMTP_HOST", "smtp.example.org")
        m.setattr(settings, "SMTP_FROM_EMAIL", "noreply@example.org")
        m.setattr(smtplib, "SMTP", _FailingSMTP)
        res_fail = await client.post("/api/v1/auth/forgot-password", json={"email": email})

    assert res_fail.status_code == 200
    fail_data = res_fail.json()
    assert fail_data["email_sent"] is False
    assert fail_data["delivery_mode"] == "unavailable"
    assert "dev_reset_token" not in fail_data

    db_gen = app.dependency_overrides[get_db]()
    db_session = await db_gen.__anext__()
    try:
        assert (await db_session.scalar(select(func.count(PasswordResetToken.id)))) == 0
    finally:
        await db_gen.aclose()


@pytest.mark.asyncio
async def test_change_password_validates_current_and_rotates_sessions(client: AsyncClient):
    """Verify change-password rejects bad current/duplicate passwords and invalidates prior sessions."""
    email = "change.pw@example.com"
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": "InitialPassword1!", "full_name": "Change Tester"},
    )
    session1 = (await client.post("/api/v1/auth/login", json={"email": email, "password": "InitialPassword1!"})).json()
    other_session = (await client.post("/api/v1/auth/login", json={"email": email, "password": "InitialPassword1!"})).json()

    # Wrong current password returns 400 (not 401)
    bad_cur = await client.post(
        "/api/v1/auth/change-password",
        headers={"Authorization": f"Bearer {session1['access_token']}"},
        json={"current_password": "WrongPassword9!", "new_password": "BrandNewPassword2!"},
    )
    assert bad_cur.status_code == 400

    # Reusing current password returns 400
    same_pw = await client.post(
        "/api/v1/auth/change-password",
        headers={"Authorization": f"Bearer {session1['access_token']}"},
        json={"current_password": "InitialPassword1!", "new_password": "InitialPassword1!"},
    )
    assert same_pw.status_code == 400

    # Valid change rotates tokens and revokes all older sessions
    ok_res = await client.post(
        "/api/v1/auth/change-password",
        headers={"Authorization": f"Bearer {session1['access_token']}"},
        json={"current_password": "InitialPassword1!", "new_password": "BrandNewPassword2!"},
    )
    assert ok_res.status_code == 200
    new_tokens = ok_res.json()
    assert "access_token" in new_tokens and "refresh_token" in new_tokens

    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {session1['access_token']}"})).status_code == 401
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {other_session['access_token']}"})).status_code == 401
    assert (await client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {new_tokens['access_token']}"})).status_code == 200
    assert (await client.post("/api/v1/auth/login", json={"email": email, "password": "BrandNewPassword2!"})).status_code == 200


@pytest.mark.asyncio
async def test_smtp_handshake_sequence_uses_smtp_username_and_hides_secrets(
    client: AsyncClient, monkeypatch, caplog
):
    """
    Verify Gmail SMTP handshake order (connect -> EHLO -> STARTTLS -> EHLO -> login -> send_message)
    uses SMTP_USERNAME and never leaks SMTP_PASSWORD or reset tokens in logs.
    """
    import logging
    import smtplib
    from app.api.v1.endpoints.auth import _send_smtp_reset_email
    from app.core.config import Settings, settings

    # 1. Verify Settings supports SMTP_USERNAME alias cleanly and matches SMTP_FROM_EMAIL
    parsed = Settings(
        SMTP_HOST="smtp.gmail.com",
        SMTP_PORT=587,
        SMTP_USERNAME="sender@gmail.com",
        SMTP_PASSWORD="super_secret_app_pw",
        SMTP_FROM_EMAIL="sender@gmail.com",
        _env_file=None,
    )
    assert parsed.smtp_username == "sender@gmail.com"
    assert parsed.is_email_configured is True

    # 2. Verify exact call sequence: connect -> ehlo -> starttls -> ehlo -> login -> send_message
    events: list[tuple] = []

    class _OrderedFakeSMTP:
        def __init__(self, host, port, timeout=15):
            events.append(("connect", host, port))

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def ehlo(self):
            events.append(("ehlo",))

        def starttls(self):
            events.append(("starttls",))

        def login(self, user, pw):
            events.append(("login", user, pw))

        def send_message(self, msg):
            events.append(("send_message", msg["From"], msg["To"]))

    with monkeypatch.context() as m:
        m.setattr(settings, "SMTP_HOST", "smtp.gmail.com")
        m.setattr(settings, "SMTP_PORT", 587)
        m.setattr(settings, "SMTP_USERNAME", "sender@gmail.com")
        m.setattr(settings, "SMTP_USER", None)
        m.setattr(settings, "SMTP_PASSWORD", "super_secret_app_pw")
        m.setattr(settings, "SMTP_FROM_EMAIL", "sender@gmail.com")
        m.setattr(settings, "SMTP_USE_TLS", True)
        m.setattr(smtplib, "SMTP", _OrderedFakeSMTP)
        _send_smtp_reset_email(
            "recipient@example.com",
            "http://127.0.0.1:8080/reset-password?token=abc.secret_tok",
            15,
        )

    assert events == [
        ("connect", "smtp.gmail.com", 587),
        ("ehlo",),
        ("starttls",),
        ("ehlo",),
        ("login", "sender@gmail.com", "super_secret_app_pw"),
        ("send_message", "sender@gmail.com", "recipient@example.com"),
    ]

    # 3. Verify SMTP authentication errors never log password or raw reset token
    await client.post(
        "/api/v1/auth/register",
        json={"email": "logcheck@example.com", "password": "Password123!", "full_name": "Log Check"},
    )

    class _AuthFailSMTP:
        def __init__(self, host, port, timeout=15):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def ehlo(self):
            pass

        def starttls(self):
            pass

        def login(self, user, pw):
            raise smtplib.SMTPAuthenticationError(535, b"5.7.8 Username and Password not accepted")

    with caplog.at_level(logging.WARNING), monkeypatch.context() as m:
        m.setattr(settings, "SMTP_HOST", "smtp.gmail.com")
        m.setattr(settings, "SMTP_PORT", 587)
        m.setattr(settings, "SMTP_USERNAME", "sender@gmail.com")
        m.setattr(settings, "SMTP_PASSWORD", "super_secret_app_pw")
        m.setattr(settings, "SMTP_FROM_EMAIL", "sender@gmail.com")
        m.setattr(smtplib, "SMTP", _AuthFailSMTP)
        res = await client.post("/api/v1/auth/forgot-password", json={"email": "logcheck@example.com"})

    assert res.status_code == 200
    assert res.json()["email_sent"] is False
    combined_logs = "\n".join(caplog.messages)
    assert "super_secret_app_pw" not in combined_logs
    assert "token=" not in combined_logs

