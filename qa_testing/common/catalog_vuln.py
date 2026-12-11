"""300 safe, local OWASP-focused Vulnerability Testing cases (VULN-001 to VULN-300)."""

from __future__ import annotations

from qa_testing.common.xlsx_reporter import TestCaseRecord


def build_vuln_cases() -> list[TestCaseRecord]:
    cases: list[TestCaseRecord] = []
    idx = 1

    def add(
        category: str,
        scenario: str,
        steps: str,
        test_data: str,
        expected_result: str,
        priority: str,
        meta: dict,
    ) -> None:
        nonlocal idx
        cases.append(
            TestCaseRecord(
                id=f"VULN-{idx:03d}",
                category=category,
                scenario=scenario,
                steps=steps,
                test_data=test_data,
                expected_result=expected_result,
                priority=priority,
                extra=meta,
            )
        )
        idx += 1

    # -------------------------------------------------------------------------
    # 1. OWASP A01 - Broken Access Control, AuthZ & IDOR (VULN-001 .. VULN-060)
    # -------------------------------------------------------------------------
    protected_routes = [
        ("GET", "/api/v1/auth/me"),
        ("POST", "/api/v1/auth/logout"),
        ("POST", "/api/v1/auth/change-password"),
        ("POST", "/api/v1/profile"),
        ("GET", "/api/v1/profile/me"),
        ("PUT", "/api/v1/profile/me"),
        ("POST", "/api/v1/analysis/upload"),
        ("POST", "/api/v1/analysis/scan"),
        ("GET", "/api/v1/analysis/history"),
        ("GET", "/api/v1/analysis/latest"),
        ("GET", "/api/v1/analysis/00000000-0000-0000-0000-000000000001"),
        ("GET", "/api/v1/analysis/00000000-0000-0000-0000-000000000001/image"),
    ]
    auth_header_variants = [
        ("no_header", "No Authorization header"),
        ("empty_bearer", "Authorization: Bearer "),
        ("basic_scheme", "Authorization: Basic dXNlcjpwYXNz"),
    ]
    for method, route in protected_routes:
        for hdr_key, hdr_desc in auth_header_variants:
            add(
                category="A01: Access Control & AuthZ",
                scenario=f"Unauthenticated {method} {route} rejected ({hdr_desc})",
                steps=f"1. Call {method} {route} against FastAPI TestClient with {hdr_desc}.\n2. Verify HTTP 401/403 and no private payload leak.",
                test_data=f"method={method}; route={route}; auth={hdr_key}",
                expected_result="Request rejected with HTTP 401 Unauthorized (or 403) and zero user/scan data.",
                priority="Critical",
                meta={"check": "unauth_route", "method": method, "route": route, "variant": hdr_key},
            )

    # 36 so far -> add 24 IDOR, path traversal, method tampering & revocation checks
    idor_checks = [
        ("Cross-user GET /analysis/{scan_id} blocked for User B", "idor_scan_detail"),
        ("Cross-user GET /analysis/{scan_id}/image blocked for User B", "idor_scan_image"),
        ("User B GET /analysis/latest returns User B empty 404, not User A scan", "idor_latest"),
        ("User B GET /analysis/history returns 0 items, isolating User A history", "idor_history"),
        ("User B cannot overwrite User A profile via PUT /profile/me", "idor_profile_isolation"),
        ("Duplicate POST /profile rejected with 400 instead of overwriting", "duplicate_profile_block"),
    ]
    for label, key in idor_checks:
        add(
            category="A01: Access Control & AuthZ",
            scenario=label,
            steps="1. Provision isolated synthetic User A and User B with distinct JWTs.\n2. Execute User A resource access using User B Bearer token.\n3. Confirm strict isolation.",
            test_data=f"idor_check={key}",
            expected_result="HTTP 403/404 or empty user-scoped response; zero cross-tenant disclosure.",
            priority="Critical",
            meta={"check": "idor", "variant": key},
        )

    traversal_ids = [
        "..%2F..%2Fetc%2Fpasswd",
        "..\\..\\backend\\.env",
        "....//....//skinglow_dev.db",
        "null%00byte",
        "<invalid-id>",
        "00000000-0000-0000-0000-000000000000",
    ]
    for t_id in traversal_ids:
        add(
            category="A01: Access Control & AuthZ",
            scenario=f"Path traversal / non-canonical analysis_id rejected on /analysis/{t_id}/image",
            steps=f"1. Send authenticated GET /api/v1/analysis/{t_id}/image.\n2. Verify filesystem escape is impossible.",
            test_data=f"analysis_id={t_id}",
            expected_result="HTTP 404/422; no arbitrary file contents returned.",
            priority="High",
            meta={"check": "path_traversal", "analysis_id": t_id},
        )

    revocation_scenarios = [
        ("Logout current session immediately invalidates access token sid check", "logout_revokes_access"),
        ("Logout all devices bumps token_version and invalidates all prior access tokens", "logout_all_tv"),
        ("Logout all devices invalidates all prior refresh tokens", "logout_all_refresh"),
        ("Inactive account (is_active=False) blocked across /auth/me and protected routes", "inactive_user_blocked"),
        ("Inactive account blocked on /auth/login even with valid password", "inactive_login_blocked"),
        ("Inactive account blocked on /auth/refresh even with prior refresh token", "inactive_refresh_blocked"),
        ("HTTP DELETE on /analysis/latest not exposed unexpectedly (405)", "method_delete_latest"),
        ("HTTP PATCH on /auth/login rejected cleanly (405)", "method_patch_login"),
        ("HTTP GET on /auth/register rejected cleanly (405)", "method_get_register"),
        ("Upload filename path segments stripped cleanly during UUID storage save", "upload_filename_sanitized"),
        ("Authenticated User cannot pass spoofed user_id field in ProfileCreateRequest", "mass_assignment_profile"),
        ("Authenticated User cannot elevate is_verified/is_active via UserRegisterRequest", "mass_assignment_register"),
    ]
    for scen, key in revocation_scenarios:
        add(
            category="A01: Access Control & AuthZ",
            scenario=scen,
            steps="1. Execute targeted authorization/lifecycle probe against FastAPI app.\n2. Assert expected HTTP status and DB invariant.",
            test_data=f"authz_case={key}",
            expected_result="Access denied or ignored mass-assignment field cleanly.",
            priority="Critical" if "token" in key or "inactive" in key else "High",
            meta={"check": "authz_lifecycle", "variant": key},
        )

    # -------------------------------------------------------------------------
    # 2. OWASP A02 - Cryptographic Failures & Secret Hygiene (VULN-061 .. VULN-105)
    # -------------------------------------------------------------------------
    crypto_checks = [
        ("User password hashed with bcrypt ($2b$12$) and not stored plaintext", "bcrypt_user_hash", "Critical"),
        ("Two hashes of same password produce distinct random salts", "bcrypt_unique_salts", "High"),
        ("Reset token formatted as <selector>.<secret> with high entropy >= 24 chars", "reset_token_entropy", "High"),
        ("PasswordResetToken DB row stores hashed secret and never plaintext token", "reset_token_hashed_db", "Critical"),
        ("UserSession DB row stores SHA-256 hash of refresh jti, never raw jti", "refresh_jti_sha256", "Critical"),
        ("ForgotPasswordResponse never exposes dev_reset_token or raw token", "forgot_no_token_leak", "Critical"),
        ("ForgotPasswordResponse uses identical anti-enumeration text for existing vs missing email (when configured)", "forgot_anti_enum", "High"),
        ("JWT signed with explicit HS256 header and valid exp/iat/sub/jti/tv/sid claims", "jwt_claims_present", "Critical"),
        ("Access and refresh tokens carry distinct 'type' claims ('access' vs 'refresh')", "jwt_distinct_type", "Critical"),
        ("Settings .env file excluded from git via root .gitignore", "gitignore_excludes_env", "Critical"),
        ("SQLite DB files (*.db, skinglow_dev.db) excluded from git via .gitignore", "gitignore_excludes_db", "High"),
        ("Backup directories (skinanalysis_backup/) excluded via .gitignore", "gitignore_excludes_backups", "Medium"),
        ("No hardcoded real Gmail app password or SMTP secret in source files", "no_hardcoded_smtp_secret", "Critical"),
        ("Production SECRET_KEY check flags default dev fallback key if used in production", "default_secret_key_check", "High"),
        ("SMTP delivery enforces STARTTLS (port 587 -> ehlo -> starttls -> ehlo -> login)", "smtp_starttls_order", "High"),
        ("SMTP failure error logs/messages never contain SMTP_PASSWORD or reset link token", "smtp_error_no_secret_leak", "Critical"),
        ("UserResponse schema omits hashed_password and token_version", "user_response_omits_hash", "Critical"),
        ("Login error response treats wrong password identically to unknown email (401 generic)", "login_anti_enum", "High"),
        ("Password verification handles invalid hash strings gracefully without 500 crash", "verify_password_safe_fail", "Medium"),
        ("Token expiry durations match security policy (access=60m, refresh=7d, reset=15m)", "token_expiry_policy", "High"),
    ]
    for scen, key, prio in crypto_checks:
        add(
            category="A02: Crypto & Secret Hygiene",
            scenario=scen,
            steps="1. Inspect FastAPI security module / DB models / API responses locally.\n2. Verify cryptographic invariant.",
            test_data=f"crypto_check={key}",
            expected_result="Cryptographic best practice verified cleanly with zero secret exposure.",
            priority=prio,
            meta={"check": "crypto", "variant": key},
        )

    # Add 25 more A02 parameter/hashing/secret hygiene checks (61..105 = 45 total)
    edge_passwords = [
        "Passw0rd!",
        "correct-horse-battery-staple",
        "Aa1!@#%^&*()_+",
        "UnicodePass_\u00e9\u00f1",
        "MaxLen70_" + "x" * 60,
        "Boundary72_" + "y" * 61,
        "Space In Middle 123",
        "LeadingSpace 999",
        "TrailingSpace 999 ",
        "SymbolsOnly!@#$%^&*",
        "Digits1234567890",
        "LowerCaseMin6abc",
        "UpperCaseMin6ABC",
        "Tab\tCharPass99",
        "Long128_" + "z" * 120,
    ]
    for p_idx, pw in enumerate(edge_passwords):
        add(
            category="A02: Crypto & Secret Hygiene",
            scenario=f"Bcrypt hashing & verification handles edge password pattern #{p_idx + 1} safely",
            steps="1. Hash synthetic edge-case password via get_password_hash().\n2. Assert verify_password(pw, h) == True and wrong password == False without truncation bug/500.",
            test_data=f"password_len={len(pw)}; repr_prefix={repr(pw[:12])}",
            expected_result="Hash succeeds in <1s, starts with $2b$12$, and verifies exact match cleanly.",
            priority="Medium",
            meta={"check": "bcrypt_edge", "password": pw},
        )
    for k_idx in range(1, 11):
        add(
            category="A02: Crypto & Secret Hygiene",
            scenario=f"SHA-256 token identifier hashing uniqueness & collision resistance sample #{k_idx}",
            steps="1. Generate two unique JTI UUIDs.\n2. Verify 64-char lowercase hex SHA-256 digest and non-reversibility.",
            test_data=f"sample={k_idx}; digest_bits=256",
            expected_result="Distinct 64-char SHA-256 digests matching zero raw token characters.",
            priority="Medium",
            meta={"check": "sha256_unique", "sample": k_idx},
        )

    # -------------------------------------------------------------------------
    # 3. OWASP A03 - Injection, XSS Storage Safety & Schema Validation (VULN-106 .. VULN-170: 65 cases)
    # -------------------------------------------------------------------------
    safe_sqli_like_inputs = [
        "' OR '1'='1",
        "'; DROP TABLE users; --",
        "\" OR \"1\"=\"1",
        "admin'--",
        "1 UNION SELECT NULL,NULL--",
        "') OR ('x'='x",
        "\\'; EXEC xp_cmdshell('dir'); --",
        "' OR SLEEP(1)--",
        "1; SELECT pg_sleep(1)--",
        "test' AND 1=CONVERT(int,'x')--",
    ]
    for s_idx, probe in enumerate(safe_sqli_like_inputs):
        # Test on login email (Pydantic EmailStr rejects cleanly 422)
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"SQL-metacharacter input in /auth/login email rejected safely (#{s_idx + 1})",
            steps="1. POST /api/v1/auth/login with SQL-metacharacter synthetic email string.\n2. Verify Pydantic EmailStr returns HTTP 422 without raw DB error.",
            test_data=f"endpoint=/api/v1/auth/login; email={probe}",
            expected_result="HTTP 422 Validation Error; parameterized ORM prevents SQL execution and hides SQL internals.",
            priority="Critical",
            meta={"check": "sqli_login_email", "value": probe},
        )
        # Test on register full_name (accepted as safe parameterized literal string and users table stays intact)
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"SQL-metacharacter string in /auth/register full_name handled safely as parameterized data (#{s_idx + 1})",
            steps="1. Register user with SQL-metacharacter synthetic full_name.\n2. Confirm parameterized SQLAlchemy insert treats it as inert text and /health DB stays healthy.",
            test_data=f"endpoint=/api/v1/auth/register; full_name={probe}",
            expected_result="Safe inert storage or 422 validation; zero SQL syntax error and DB tables completely intact.",
            priority="Critical",
            meta={"check": "sqli_register_name", "value": probe},
        )
        # Test on profile allergies field
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"SQL-metacharacter string in /profile allergies handled safely as parameterized text (#{s_idx + 1})",
            steps="1. Submit authenticated POST /api/v1/profile with SQL-metacharacter synthetic allergies text.\n2. Verify parameterized ORM storage with zero SQL execution.",
            test_data=f"endpoint=/api/v1/profile; allergies={probe}",
            expected_result="Parameterized ORM stores string cleanly as literal value or rejects invalid syntax; zero DB alteration.",
            priority="High",
            meta={"check": "sqli_profile_allergies", "value": probe},
        )

    # 30 so far -> add XSS payload handling, malformed JSON, query param bounds, Pydantic schema bounds (35 more = 65 total)
    xss_strings = [
        "<script>alert(1)</script>",
        "<img src=x onerror=alert(1)>",
        "javascript:alert('xss')",
        "<svg onload=alert(1)>",
        "\"><script>console.log(1)</script>",
    ]
    for x_idx, xss in enumerate(xss_strings):
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"HTML/Script payload in full_name / profile allergies returned strictly as JSON text (#{x_idx + 1})",
            steps="1. Save synthetic HTML/JS literal string via /auth/register and /profile.\n2. Verify response Content-Type is strictly application/json (never text/html).",
            test_data=f"payload={xss}",
            expected_result="Content-Type application/json prevents browser HTML script execution.",
            priority="High",
            meta={"check": "json_content_type_xss", "value": xss},
        )

    boundary_inputs = [
        ("POST", "/api/v1/auth/register", {"email": "bad-email", "password": "Password1!", "full_name": "Valid User"}, 422, "Invalid EmailStr format"),
        ("POST", "/api/v1/auth/register", {"email": "shortpw@example.com", "password": "123", "full_name": "Valid User"}, 422, "Password below min_length=6"),
        ("POST", "/api/v1/auth/register", {"email": "longpw@example.com", "password": "A" * 129, "full_name": "Valid User"}, 422, "Password above max_length=128"),
        ("POST", "/api/v1/auth/register", {"email": "a@example.com", "password": "Password1!", "full_name": "X"}, 422, "full_name below min_length=2"),
        ("POST", "/api/v1/auth/register", {"email": "a@example.com", "password": "Password1!", "full_name": "X" * 101}, 422, "full_name above max_length=100"),
        ("POST", "/api/v1/profile", {"age": 0, "gender": "Female", "height_cm": 165, "weight_kg": 60, "skin_type": "Oily"}, 422, "Age < 1"),
        ("POST", "/api/v1/profile", {"age": 121, "gender": "Female", "height_cm": 165, "weight_kg": 60, "skin_type": "Oily"}, 422, "Age > 120"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 29.0, "weight_kg": 60, "skin_type": "Oily"}, 422, "Height < 30.0 cm"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 301.0, "weight_kg": 60, "skin_type": "Oily"}, 422, "Height > 300.0 cm"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 165, "weight_kg": 9.5, "skin_type": "Oily"}, 422, "Weight < 10.0 kg"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 165, "weight_kg": 401.0, "skin_type": "Oily"}, 422, "Weight > 400.0 kg"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 165, "weight_kg": 60, "skin_type": "A"}, 422, "skin_type below min_length=2"),
        ("POST", "/api/v1/profile", {"age": 25, "gender": "Female", "height_cm": 165, "weight_kg": 60, "skin_type": "Oily", "allergies": "A" * 1001}, 422, "allergies above max_length=1000"),
        ("GET", "/api/v1/analysis/history?offset=-1&limit=10", None, 422, "Negative pagination offset=-1"),
        ("GET", "/api/v1/analysis/history?offset=0&limit=0", None, 422, "Zero pagination limit=0"),
        ("GET", "/api/v1/analysis/history?offset=0&limit=101", None, 422, "Excessive pagination limit=101 (>100)"),
        ("GET", "/api/v1/analysis/history?offset=abc&limit=10", None, 422, "Non-integer offset parameter"),
        ("POST", "/api/v1/auth/reset-password", {"token": "abc", "new_password": "NewPassword1!"}, 422, "Reset token below min_length=6"),
        ("POST", "/api/v1/auth/reset-password", {"token": "x" * 257, "new_password": "NewPassword1!"}, 422, "Reset token above max_length=256"),
        ("POST", "/api/v1/auth/change-password", {"current_password": "", "new_password": "NewPassword1!"}, 422, "Empty current_password"),
    ]
    for method, route, body, code, label in boundary_inputs:
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"Schema boundary validation rejects: {label} ({method} {route})",
            steps=f"1. Send {method} {route} with out-of-bounds synthetic test data ({label}).\n2. Assert HTTP {code}.",
            test_data=f"body_or_query={body}",
            expected_result=f"Rejected cleanly with HTTP {code} validation response.",
            priority="Medium",
            meta={"check": "schema_bound", "method": method, "route": route, "body": body, "expect_status": code},
        )

    malformed_json_payloads = [
        "{invalid json",
        "",
        "null",
        "[]",
        '{"email": 12345, "password": true, "full_name": ["arr"]}',
        '{"email": "a@example.com", "password": "Password1!", "full_name": "Test User", "extra": {"deep": 1}}',
        '{"age": "NaN", "gender": "F", "height_cm": 165, "weight_kg": 60, "skin_type": "Oily"}',
        '{"age": 25, "gender": "F", "height_cm": 1e999, "weight_kg": 60, "skin_type": "Oily"}',
        '{"email": "test\x00@example.com", "password": "Password1!", "full_name": "NullByte"}',
        '{"email": "  spaces@example.com  ", "password": "Password1!", "full_name": "TrimCheck"}',
    ]
    for m_idx, raw in enumerate(malformed_json_payloads):
        add(
            category="A03: Injection & Input Bounds",
            scenario=f"Malformed/type-confused JSON payload handled cleanly (#{m_idx + 1})",
            steps="1. Send raw body with application/json header to FastAPI endpoint.\n2. Confirm HTTP 4xx (never HTTP 500 crash).",
            test_data=f"raw_json={repr(raw[:60])}",
            expected_result="HTTP 4xx client/validation error; zero unhandled server 500 traceback.",
            priority="High",
            meta={"check": "malformed_json", "raw": raw},
        )

    # -------------------------------------------------------------------------
    # 4. OWASP A04 / Upload & Parser Security (VULN-171 .. VULN-220: 50 cases)
    # -------------------------------------------------------------------------
    disallowed_mimes = [
        ("application/pdf", b"%PDF-1.4\n%synthetic\n", "fake.pdf"),
        ("text/plain", b"plain text note", "note.txt"),
        ("text/html", b"<html><body>test</body></html>", "page.html"),
        ("image/svg+xml", b"<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>", "vector.svg"),
        ("application/javascript", b"console.log(1);", "script.js"),
        ("application/octet-stream", b"\x00\x01\x02\x03", "blob.bin"),
        ("application/x-msdownload", b"MZ\x90\x00", "binary.exe"),
        ("image/gif", b"GIF89a\x01\x00\x01\x00", "anim.gif"),
        ("image/bmp", b"BM\x00\x00", "raw.bmp"),
        ("image/tiff", b"II*\x00", "photo.tif"),
    ]
    for endpoint in ("/api/v1/analysis/upload", "/api/v1/analysis/scan"):
        for mime, content, fname in disallowed_mimes:
            add(
                category="A04: File Upload Security",
                scenario=f"{endpoint} rejects disallowed MIME {mime} ({fname})",
                steps=f"1. POST {endpoint} multipart file={fname}, content_type={mime}.\n2. Verify rejection and 0 saved DB records.",
                test_data=f"endpoint={endpoint}; filename={fname}; mime={mime}",
                expected_result="HTTP 400/415 rejection; rejected file not saved as completed analysis.",
                priority="Critical" if mime in ("image/svg+xml", "text/html", "application/x-msdownload") else "High",
                meta={"check": "upload_mime", "endpoint": endpoint, "mime": mime, "bytes_hex": content.hex(), "filename": fname},
            )

    corrupt_or_spoofed = [
        ("Spoofed JPEG header with plain text payload", b"NOT_AN_IMAGE_AT_ALL", "spoof.jpg", "image/jpeg", "Critical"),
        ("Spoofed PNG header with HTML payload", b"<html><script>alert(1)</script></html>", "xss.png", "image/png", "Critical"),
        ("Empty zero-byte upload with image/jpeg MIME", b"", "empty.jpg", "image/jpeg", "High"),
        ("Truncated JPEG SOI marker only", b"\xff\xd8\xff\xe0", "trunc.jpg", "image/jpeg", "High"),
        ("Truncated PNG signature only", b"\x89PNG\r\n\x1a\n\x00\x00", "trunc.png", "image/png", "High"),
        ("Double-extension filename payload.php.jpg with invalid bytes", b"<?php echo 'test'; ?>", "payload.php.jpg", "image/jpeg", "High"),
        ("Traversal filename ../../../evil.jpg with non-image bytes", b"badbytes", "../../../evil.jpg", "image/jpeg", "Critical"),
        ("Null-byte filename test\\x00.jpg rejected cleanly", b"bad", "test\x00.jpg", "image/jpeg", "Critical"),
        ("Tiny sub-threshold 50x50 PNG rejected cleanly", "tiny_50x50", "tiny.png", "image/png", "Medium"),
        ("Tiny 199x199 JPEG below MIN_IMAGE_DIMENSION=200 rejected", "tiny_199x199", "small199.jpg", "image/jpeg", "Medium"),
        ("Sub-threshold blurry solid gray 300x300 JPEG rejected", "flat_gray_300", "flat.jpg", "image/jpeg", "Medium"),
        ("Extremely dark 300x300 frame below MIN_BRIGHTNESS rejected", "dark_300", "dark.jpg", "image/jpeg", "Medium"),
        ("Overexposed whiteout 300x300 frame rejected", "bright_300", "bright.jpg", "image/jpeg", "Low"),
        ("Non-face synthetic checkerboard 320x320 rejected with NO_FACE_DETECTED", "checker_320", "checker.jpg", "image/jpeg", "High"),
        ("Oversized byte length > 10MB MAX_UPLOAD_SIZE_BYTES rejected cleanly", "oversized_11mb", "huge.jpg", "image/jpeg", "High"),
    ]
    for endpoint in ("/api/v1/analysis/upload", "/api/v1/analysis/scan"):
        for scen, spec, fname, mime, prio in corrupt_or_spoofed:
            add(
                category="A04: File Upload Security",
                scenario=f"{endpoint}: {scen}",
                steps=f"1. Upload {fname} ({mime}) to {endpoint}.\n2. Assert HTTP 4xx rejection and verify /analysis/history count remains unchanged.",
                test_data=f"endpoint={endpoint}; spec={spec if isinstance(spec, str) else fname}; mime={mime}",
                expected_result="Upload rejected (HTTP 400/413/415/422) and zero analysis rows created.",
                priority=prio,
                meta={"check": "upload_corrupt", "endpoint": endpoint, "spec": spec if isinstance(spec, str) else spec.hex(), "is_raw": not isinstance(spec, str), "filename": fname, "mime": mime},
            )

    # -------------------------------------------------------------------------
    # 5. OWASP A05 - Security Misconfiguration & HTTP Hardening (VULN-221 .. VULN-260: 40 cases)
    # -------------------------------------------------------------------------
    hardening_headers = [
        ("X-Content-Type-Options: nosniff header present on /health", "/health", "x-content-type-options", "nosniff"),
        ("X-Frame-Options header present on /health (clickjacking defense)", "/health", "x-frame-options", "DENY"),
        ("Referrer-Policy header present on API responses", "/health", "referrer-policy", "strict-origin"),
        ("Permissions-Policy header restricts sensitive browser APIs", "/health", "permissions-policy", "camera"),
        ("Content-Security-Policy header configured on API responses", "/health", "content-security-policy", "default-src"),
        ("Cache-Control: no-store set on /api/v1/auth/me response", "/api/v1/auth/me", "cache-control", "no-store"),
        ("Strict-Transport-Security considered / documented for HTTPS deployment", "/health", "strict-transport-security", "max-age"),
    ]
    for scen, route, hdr, exp_sub in hardening_headers:
        add(
            category="A05: Config & HTTP Hardening",
            scenario=scen,
            steps=f"1. Inspect HTTP response headers from {route}.\n2. Verify defensive header '{hdr}' contains '{exp_sub}'.",
            test_data=f"route={route}; header={hdr}; expected_substring={exp_sub}",
            expected_result=f"Response includes '{hdr}' header to harden web clients.",
            priority="Medium",
            meta={"check": "security_header", "route": route, "header": hdr, "expected": exp_sub},
        )

    config_audits = [
        ("CORS wildcard '*' combined with allow_credentials=True flagged if active in production mode", "cors_wildcard_credentials"),
        ("No Server framework version banner leaked excessively", "server_banner_minimal"),
        ("404 response on unknown route leaks zero stack trace or file paths", "404_no_stacktrace"),
        ("422 validation error exposes field path cleanly without Python source paths", "422_no_source_paths"),
        ("500 internal exception handler audit across endpoints (no unhandled raw tracebacks leaked)", "exception_sanitization"),
        ("Database URL in backend/core/config default uses local dev file, and tests abort on skinglow_db", "test_db_safety_guard"),
        ("Android debug cleartext HTTP exception restricted strictly to src/debug manifest", "android_cleartext_debug_only"),
        ("Android release AndroidManifest excludes debug network security override", "android_release_secure"),
        ("Web frontend build/web/index.html contains no hardcoded API tokens or credentials", "web_index_no_secrets"),
        ("API client enforces HTTPS or localhost/LAN dev restriction cleanly", "flutter_api_constants_audit"),
        ("Upload storage files saved with opaque UUID filenames rather than user-supplied filenames", "uuid_upload_storage"),
        ("Alembic migrations & models store zero plain-text user passwords or reset secrets", "models_no_plaintext_secrets"),
        ("ALLOWED_IMAGE_TYPES excludes image/svg+xml and text/html", "allowed_mimes_strict"),
        ("MAX_UPLOAD_SIZE_BYTES bounded cleanly at <= 10 MB (10485760 bytes)", "max_upload_bounded"),
        ("MIN_IMAGE_DIMENSION (>=200) and MAX_IMAGE_DIMENSION (<=4096) bounded against pixel floods", "image_dims_bounded"),
        ("Flutter ProfileScreen hides diagnostic/internal engine strings from consumer view", "profile_hides_internals"),
        ("Swagger /docs disabled or restricted check when ENVIRONMENT=production audit", "docs_in_production_check"),
        ("Rate limiting middleware check on /api/v1/auth/login and /forgot-password", "rate_limiter_audit"),
        ("ForgotPassword email enumeration / SMTP timing disclosure check", "smtp_timing_audit"),
        ("HTTP TRACE / TRACK methods disabled on FastAPI ASGI app", "http_trace_disabled"),
    ]
    for scen, key in config_audits:
        add(
            category="A05: Config & HTTP Hardening",
            scenario=scen,
            steps="1. Inspect FastAPI configuration, middleware, source, or HTTP method response locally.\n2. Record honest pass or hardening gap.",
            test_data=f"audit_key={key}",
            expected_result="Configuration satisfies defensive hardening baseline.",
            priority="High" if "cors" in key or "rate" in key or "secret" in key else "Medium",
            meta={"check": "config_audit", "variant": key},
        )

    # Check static absence of dangerous sinks / subprocess / eval / pickle across backend/app (13 cases -> 40 total)
    static_patterns = [
        ("Audit backend/app for unsafe eval() calls", "eval("),
        ("Audit backend/app for unsafe exec() calls", "exec("),
        ("Audit backend/app for unsafe pickle.loads() calls", "pickle.loads"),
        ("Audit backend/app for unsafe yaml.load() without SafeLoader", "yaml.load("),
        ("Audit backend/app for subprocess shell=True", "shell=True"),
        ("Audit backend/app for os.system() calls", "os.system("),
        ("Audit backend/app for raw SQL f-strings in execute(text(f\"...\"))", "text(f\""),
        ("Audit backend/app for hardcoded AWS keys (AKIA...)", "AKIA"),
        ("Audit backend/app for verify=False TLS disablement", "verify=False"),
        ("Audit backend/app for md5/sha1 password hashing usage", "hashlib.md5"),
        ("Audit skinanalysis/lib for hardcoded Bearer/JWT secrets", "Bearer eyJ"),
        ("Audit skinanalysis/lib for exposed dev_reset_token references", "dev_reset_token"),
        ("Audit backend/app for print() leaking JWT or Password strings", "print(password"),
    ]
    for scen, pat in static_patterns:
        add(
            category="A05: Config & HTTP Hardening",
            scenario=scen,
            steps=f"1. Scan application source directory for pattern {repr(pat)}.\n2. Verify zero unsafe occurrences.",
            test_data=f"pattern={pat}",
            expected_result="Zero matches of dangerous pattern in application code.",
            priority="High",
            meta={"check": "static_grep", "pattern": pat},
        )

    # -------------------------------------------------------------------------
    # 6. OWASP A07 - Authentication Failures & JWT Lifecycle (VULN-261 .. VULN-300: 40 cases)
    # -------------------------------------------------------------------------
    jwt_attacks = [
        ("JWT signed with alg='none' rejected cleanly (401)", "jwt_alg_none", "Critical"),
        ("JWT with modified 'sub' claim and stale signature rejected (401)", "jwt_tampered_sub", "Critical"),
        ("JWT with expired 'exp' timestamp rejected across protected routes (401)", "jwt_expired_access", "Critical"),
        ("JWT signed with wrong HMAC secret key rejected cleanly (401)", "jwt_wrong_secret", "Critical"),
        ("Refresh-type JWT presented in Authorization Bearer header rejected (401)", "jwt_refresh_as_access", "Critical"),
        ("Access-type JWT presented in /auth/refresh body rejected (401)", "jwt_access_as_refresh", "Critical"),
        ("JWT missing 'sub' claim rejected cleanly (401)", "jwt_missing_sub", "High"),
        ("JWT missing 'type' claim rejected cleanly (401)", "jwt_missing_type", "High"),
        ("JWT containing future/mismatched 'tv' token_version rejected (401)", "jwt_wrong_tv", "Critical"),
        ("JWT referencing nonexistent session 'sid' rejected cleanly (401)", "jwt_invalid_sid", "Critical"),
        ("Expired refresh token rejected cleanly at POST /auth/refresh (401)", "jwt_expired_refresh", "Critical"),
        ("Single-use refresh token replay revokes parent session family", "refresh_replay_revokes_family", "Critical"),
        ("Duplicate email registration (exact case) blocked with 400/409", "duplicate_email_exact", "High"),
        ("Duplicate email registration (mixed case User@Example.com) normalized & blocked", "duplicate_email_case", "High"),
        ("Login with extra whitespace or uppercase normalizes cleanly without duplicate bypass", "login_case_norm", "Medium"),
        ("Password reset fails with invalid token format (400)", "reset_invalid_format", "High"),
        ("Password reset fails when selector matches wrong secret (400)", "reset_wrong_secret", "Critical"),
        ("Password reset token rejected cleanly after single successful use (400)", "reset_replay_blocked", "Critical"),
        ("Expired password reset token (>15 minutes) rejected cleanly (400)", "reset_expired_blocked", "Critical"),
        ("Password reset with short new_password (<6 chars) rejected cleanly (422)", "reset_weak_password", "High"),
        ("New reset request invalidates/supersedes older unused reset tokens cleanly", "reset_supersedes_prior", "High"),
        ("Change password rejected with 401 when current_password is wrong", "change_pw_wrong_current", "Critical"),
        ("Change password rejects setting same weak <6 char new_password (422)", "change_pw_weak", "High"),
        ("Change password invalidates pre-existing access & refresh tokens cleanly", "change_pw_revokes_old_tokens", "Critical"),
        ("Malformed non-3-part JWT string ('abc.def') rejected cleanly (401)", "jwt_malformed_parts", "High"),
        ("Non-base64 garbage JWT string rejected without 500 error (401)", "jwt_garbage_bytes", "High"),
        ("Empty refresh_token string rejected at /auth/refresh (401/422)", "refresh_empty", "High"),
        ("Logout with tampered refresh_token ignores invalid token safely without crashing", "logout_bad_refresh_safe", "Medium"),
        ("Repeated logout calls idempotent and do not raise 500", "logout_idempotent", "Medium"),
        ("Account registration rejects whitespace-only full_name", "register_blank_name", "Medium"),
    ]
    for scen, key, prio in jwt_attacks:
        add(
            category="A07: Auth & JWT Security",
            scenario=scen,
            steps="1. Execute targeted authentication / JWT / token lifecycle scenario.\n2. Verify rejection status or token revocation invariant.",
            test_data=f"auth_sec={key}",
            expected_result="Attack vector blocked cleanly with HTTP 4xx and proper session enforcement.",
            priority=prio,
            meta={"check": "auth_jwt", "variant": key},
        )

    # 10 more token & header mutation tests to hit exact 300 (291..300)
    header_mutations = [
        ("Authorization header containing Bearer plus trailing whitespace rejected", "bearer_extra_space"),
        ("Authorization header with lowercase 'bearer <invalid>' rejected", "lowercase_bearer_bad"),
        ("JWT payload containing negative exp (-1000) rejected", "jwt_negative_exp"),
        ("JWT payload containing non-integer 'tv' string rejected", "jwt_string_tv"),
        ("JWT with extra 4th dot segment rejected cleanly", "jwt_four_segments"),
        ("Registration with excessively long email (>255 chars) rejected safely", "register_long_email"),
        ("Password reset token reuse after failed second attempt remains revoked", "reset_remains_invalid"),
        ("Concurrent/back-to-back refresh attempts only allow first holder to rotate", "refresh_first_wins"),
        ("OAuth2 /auth/token rejects JSON body requiring form-urlencoded cleanly", "token_requires_form"),
        ("Password change refuses reuse if user supplies incorrect password with SQL chars", "change_pw_wrong_sql_chars"),
    ]
    for scen, key in header_mutations:
        add(
            category="A07: Auth & JWT Security",
            scenario=scen,
            steps="1. Send mutated JWT/auth request to FastAPI test app.\n2. Confirm strict 4xx failure without 500 error.",
            test_data=f"mutation={key}",
            expected_result="Rejected cleanly with HTTP 400/401/422.",
            priority="High",
            meta={"check": "auth_mutation", "variant": key},
        )

    assert len(cases) == 300, f"Expected 300 VULN cases, got {len(cases)}"
    return cases
