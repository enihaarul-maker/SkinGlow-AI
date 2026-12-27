"""300 distinct Locust Load Testing scenarios (LOAD-001 to LOAD-300) for SkinGlow AI FastAPI backend."""

from __future__ import annotations

import os

from qa_testing.common.xlsx_reporter import TestCaseRecord


def build_load_cases() -> list[TestCaseRecord]:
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
                id=f"LOAD-{idx:03d}",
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

    # 1. Baseline Single-Endpoint Latency & Throughput (LOAD-001 .. LOAD-050: 50 cases)
    baseline_endpoints = [
        ("GET", "/health", "health", "No auth", 150, "High"),
        ("GET", "/api/v1/analysis/quality-criteria", "quality_criteria", "Public JSON criteria", 150, "Medium"),
        ("GET", "/api/v1/auth/me", "auth_me", "Valid Bearer JWT", 200, "Critical"),
        ("GET", "/api/v1/profile/me", "profile_get", "Valid Bearer JWT + profile row", 220, "High"),
        ("PUT", "/api/v1/profile/me", "profile_put", "Partial update skin_type='Oily'", 260, "High"),
        ("POST", "/api/v1/auth/login", "auth_login", "Synthetic verified user JSON", 900, "Critical"),
        ("POST", "/api/v1/auth/token", "auth_token", "OAuth2 form username/password", 900, "High"),
        ("POST", "/api/v1/auth/refresh", "auth_refresh", "Rotating valid refresh_token", 450, "Critical"),
        ("GET", "/api/v1/analysis/latest", "analysis_latest", "Authenticated user with scan", 280, "High"),
        ("GET", "/api/v1/analysis/history?offset=0&limit=10", "analysis_history", "Authenticated user paginated", 300, "Critical"),
    ]
    user_tiers = [(1, 1, 100), (5, 2, 150), (10, 5, 220), (15, 5, 300), (20, 10, 400)]
    for method, path, op_key, td_note, base_ms, prio in baseline_endpoints:
        for users, spawn_rate, threshold_add in user_tiers:
            sla_ms = base_ms + threshold_add
            add(
                category="Baseline Endpoint Load",
                scenario=f"{method} {path} throughput & p95 latency at {users} concurrent Locust users",
                steps=f"1. Start Locust headless (-u {users} -r {spawn_rate}).\n2. Issue {method} {path} continuously.\n3. Verify 0% 5xx and p95 <= {sla_ms} ms.",
                test_data=f"method={method}; path={path}; users={users}; spawn_rate={spawn_rate}; payload={td_note}",
                expected_result=f"HTTP 200 OK with 0% unexpected 5xx failures and p95 response time <= {sla_ms} ms.",
                priority=prio,
                meta={"mode": "locust_op", "op": op_key, "users": users, "spawn_rate": spawn_rate, "sla_ms": sla_ms, "expect_status": 200},
            )

    # 2. Mixed User Journey & Weighted Locust TaskSets (LOAD-051 .. LOAD-100: 50 cases)
    journeys = [
        ("Read-Heavy Dashboard Mix (health + auth/me + profile + latest + history)", "read_heavy", "High"),
        ("Auth Lifecycle Mix (register -> login -> me -> refresh -> logout)", "auth_lifecycle", "Critical"),
        ("History & Explanation Drill-Down (history -> analysis detail -> image stream)", "history_drill", "High"),
        ("Scan Pipeline End-to-End (quality-criteria -> scan -> latest -> history)", "scan_e2e", "Critical"),
        ("Multi-Client Mobile + Web Traffic Simulation (mixed headers & CORS preflight)", "multi_client", "Medium"),
    ]
    profiles = [
        (4, 2, "Warm-up ramp"),
        (8, 4, "Nominal studio traffic"),
        (12, 4, "Peak classroom demo"),
        (16, 8, "Burst concurrent users"),
        (20, 10, "Sustained multi-user plateau"),
        (25, 5, "Gradual ramp stress cap"),
        (6, 6, "Step-load spike (instant spawn)"),
        (10, 2, "Steady trickle ramp"),
        (14, 7, "Balanced mid-tier load"),
        (18, 6, "Concurrent session mix"),
    ]
    for j_idx, (j_name, j_key, prio) in enumerate(journeys):
        for p_idx, (users, spawn, p_desc) in enumerate(profiles):
            sla_ms = 1200 if j_key in ("auth_lifecycle", "scan_e2e") else 600
            add(
                category="Mixed User Journey",
                scenario=f"{j_name} — {p_desc} ({users} users, r={spawn}/s)",
                steps=f"1. Launch Locust TaskSet '{j_key}' with -u {users} -r {spawn}.\n2. Run workload across weighted tasks.\n3. Verify aggregate failure rate = 0% and p95 <= {sla_ms} ms.",
                test_data=f"taskset={j_key}; users={users}; spawn_rate={spawn}; profile={p_desc}",
                expected_result=f"All weighted tasks succeed with 0 server errors and aggregate p95 <= {sla_ms} ms.",
                priority=prio,
                meta={"mode": "locust_journey", "journey": j_key, "users": users, "spawn_rate": spawn, "sla_ms": sla_ms, "variant": j_idx * 10 + p_idx},
            )

    # 3. Skin Scan & Image Validation Concurrency (LOAD-101 .. LOAD-155: 55 cases)
    image_profiles = [
        ("Portrait 300x300 RGB JPEG (valid synthetic face)", "face_300", 200, "Critical"),
        ("Portrait 512x512 RGB JPEG (canonical studio light)", "face_512", 200, "Critical"),
        ("Landscape 800x600 RGB JPEG (off-center padded face)", "face_landscape_800x600", 200, "High"),
        ("Portrait 600x800 RGB PNG (lossless upload)", "face_png_600x800", 200, "High"),
        ("Close-Up 640x640 RGB JPEG (high face coverage)", "face_closeup_640", 200, "Critical"),
        ("Distant Small Face 720x720 JPEG (rejection latency check)", "small_face_reject", 400, "Medium"),
        ("Blurry Synthetic Portrait 480x480 JPEG (Laplacian reject load)", "blurry_reject", 400, "Medium"),
        ("Underexposed Dark Portrait 480x480 JPEG (brightness reject)", "dark_reject", 400, "Medium"),
        ("Overexposed Bright Portrait 480x480 JPEG (glare reject)", "bright_reject", 400, "Low"),
        ("Non-Face Geometric Texture 400x400 JPEG (no-face reject load)", "nonface_reject", 400, "High"),
        ("Upload-Only Validation POST /api/v1/analysis/upload 512x512", "upload_validate_512", 200, "High"),
    ]
    concurrencies = [1, 3, 5, 8, 12]
    for img_label, img_key, expected_code, prio in image_profiles:
        for conc in concurrencies:
            sla_ms = 2200 if expected_code == 200 else 800
            add(
                category="Image Pipeline Concurrency",
                scenario=f"{img_label} under {conc} parallel OpenCV workers",
                steps=f"1. Pre-authenticate {conc} Locust users.\n2. Submit {img_label} concurrently.\n3. Verify HTTP {expected_code}, schema validity, and latency <= {sla_ms} ms.",
                test_data=f"image_profile={img_key}; concurrency={conc}; expected_http={expected_code}",
                expected_result=f"Returns deterministic HTTP {expected_code} cleanly across {conc} parallel requests in <= {sla_ms} ms without thread contention.",
                priority=prio,
                meta={"mode": "locust_image", "image_key": img_key, "users": conc, "spawn_rate": conc, "expect_status": expected_code, "sla_ms": sla_ms},
            )

    # 4. History Pagination, Query Bounds & Asset Streaming (LOAD-156 .. LOAD-200: 45 cases)
    skips = [0, 5, 20, 50, 100]
    limits = [1, 5, 10, 25, 50]
    for s in skips:
        for lim in limits:
            add(
                category="Pagination & DB Read Load",
                scenario=f"GET /api/v1/analysis/history pagination offset={s}, limit={lim} under load",
                steps=f"1. Seed user scan history records.\n2. Query /api/v1/analysis/history?offset={s}&limit={lim} via concurrent Locust clients.\n3. Validate JSON response structure and total count consistency.",
                test_data=f"offset={s}; limit={lim}; users=8",
                expected_result=f"HTTP 200 with items length <= {lim}, consistent total field, and p95 <= 350 ms.",
                priority="Medium" if s > 20 else "High",
                meta={"mode": "locust_history_page", "offset": s, "limit": lim, "users": 8, "spawn_rate": 1, "sla_ms": 350},
            )

    # Remaining 20 cases in category 4: Scan detail + Scan image streaming concurrency
    for idx_i in range(1, 21):
        mode = "image_stream" if idx_i % 2 == 0 else "scan_detail"
        users = 2 + (idx_i % 10)
        ep = "/api/v1/analysis/{id}/image" if mode == "image_stream" else "/api/v1/analysis/{id}"
        add(
            category="Pagination & DB Read Load",
            scenario=f"Concurrent FileResponse/Detail retrieval ({ep}) batch #{idx_i} at {users} users",
            steps=f"1. Execute scan to obtain analysis_id.\n2. Stream {ep} concurrently across {users} users.\n3. Verify byte integrity / JSON explanation schema.",
            test_data=f"endpoint={ep}; users={users}; batch={idx_i}",
            expected_result="HTTP 200 OK with full payload bytes, 0 broken file handles, and p95 <= 400 ms.",
            priority="High",
            meta={"mode": "locust_op", "op": mode, "users": users, "spawn_rate": 1, "sla_ms": 400, "expect_status": 200},
        )

    # 5. Auth, Bcrypt & Session Rotation Scaling (LOAD-201 .. LOAD-240: 40 cases)
    for b_idx in range(1, 41):
        sub_type = ["register_unique", "login_bcrypt", "refresh_rotate", "change_pw_rotate"][(b_idx - 1) % 4]
        users = [1, 2, 4, 6, 8][(b_idx - 1) // 8]
        op_desc = {
            "register_unique": ("Unique user registrations", "POST /api/v1/auth/register", 201, 1400),
            "login_bcrypt": ("Bcrypt-12 login verification burst", "POST /api/v1/auth/login", 200, 1400),
            "refresh_rotate": ("Single-use refresh token rotation chain", "POST /api/v1/auth/refresh", 200, 500),
            "change_pw_rotate": ("Password change + new token issuance", "POST /api/v1/auth/change-password", 200, 1600),
        }[sub_type]
        add(
            category="Auth & Session Scaling",
            scenario=f"{op_desc[0]} under {users} concurrent sessions (run #{b_idx})",
            steps=f"1. Drive {op_desc[1]} in Locust with {users} concurrent virtual users.\n2. Confirm session/token invariants and absence of SQLite lock errors.",
            test_data=f"auth_op={sub_type}; users={users}; expected_http={op_desc[2]}",
            expected_result=f"HTTP {op_desc[2]} cleanly handled with 0 DB lock failures and p95 <= {op_desc[3]} ms.",
            priority="Critical" if sub_type in ("login_bcrypt", "refresh_rotate") else "High",
            meta={"mode": "locust_op", "op": sub_type, "users": users, "spawn_rate": 1, "expect_status": op_desc[2], "sla_ms": op_desc[3]},
        )

    # 6. Error-Path & Negative Traffic Flood Resilience (LOAD-241 .. LOAD-270: 30 cases)
    negative_cases = [
        ("Invalid Bearer JWT flood on /auth/me", "bad_jwt_me", 401),
        ("Malformed email register flood (422)", "bad_email_register", 422),
        ("Wrong password login flood (401)", "wrong_pw_login", 401),
        ("Invalid UUID scan lookup flood (404/422)", "bad_scan_id", 404),
        ("Unsupported MIME upload flood on /scan (400/415)", "bad_mime_scan", 400),
        ("Empty JSON login body flood (422)", "empty_body_login", 422),
    ]
    # Calibration note: wrong_pw_login executes genuine bcrypt rounds=12 (timing-parity);
    # SLAs for LOAD-251..255 reflect CI 4-vCPU runner bursts (390-1576 ms p95 measured).
    wrong_pw_slas = {5: 500, 10: 800, 15: 1150, 20: 1550, 25: 1900}
    for neg_label, neg_key, code in negative_cases:
        for burst_u in [5, 10, 15, 20, 25]:
            sla_ms = wrong_pw_slas[burst_u] if neg_key == "wrong_pw_login" else 250
            add(
                category="Negative Traffic Resilience",
                scenario=f"{neg_label} at {burst_u} concurrent clients",
                steps=f"1. Send {burst_u} concurrent malformed/unauthorized requests ({neg_key}).\n2. Verify fast HTTP {code} rejection and 0 server 5xx errors.",
                test_data=f"negative_op={neg_key}; users={burst_u}; expected_http={code}",
                expected_result=f"Fast deterministic HTTP {code} rejection in <= {sla_ms} ms with 0 unhandled exceptions.",
                priority="High",
                meta={"mode": "locust_op", "op": neg_key, "users": burst_u, "spawn_rate": burst_u, "expect_status": code, "sla_ms": sla_ms},
            )

    # 7. Boundary Payloads, CORS Preflight & Recovery (LOAD-271 .. LOAD-300: 30 cases)
    for r_idx in range(1, 31):
        variant = (r_idx - 1) % 3
        if variant == 0:
            allergies_len = 50 + (r_idx * 30)
            allergies_len = min(980, allergies_len)
            add(
                category="Boundary Payloads & Recovery",
                scenario=f"Profile PUT payload boundary allergies_length={allergies_len} chars under 5 concurrent users",
                steps="1. Update user profile with synthetic ingredient-allergy list.\n2. Verify persistence round-trip and latency <= 350 ms.",
                test_data=f"op=profile_boundary; allergies_len={allergies_len}; users=5",
                expected_result="HTTP 200 OK with persisted allergy length matching payload.",
                priority="Medium",
                meta={"mode": "locust_op", "op": "profile_boundary", "allergies_len": allergies_len, "users": 5, "spawn_rate": 1, "expect_status": 200, "sla_ms": 350},
            )
        elif variant == 1:
            primary_origin = os.environ.get("SKINGLOW_CORS_PRIMARY_ORIGIN", "").strip() or "http://localhost:8080"
            secondary_origin = os.environ.get("SKINGLOW_CORS_SECONDARY_ORIGIN", "").strip() or "http://127.0.0.1:8080"
            origin = primary_origin if r_idx % 2 == 0 else secondary_origin
            add(
                category="Boundary Payloads & Recovery",
                scenario=f"OPTIONS CORS preflight burst from {origin} (sample #{r_idx})",
                steps=f"1. Send concurrent OPTIONS preflight requests with Origin={origin}.\n2. Verify Access-Control-Allow-Origin headers and <= 150 ms latency.",
                test_data=f"op=cors_preflight; origin={origin}; users=10",
                expected_result="HTTP 200 OK with valid CORS response headers and p95 <= 150 ms.",
                priority="Medium",
                meta={"mode": "locust_op", "op": "cors_preflight", "origin": origin, "users": 10, "spawn_rate": 10, "expect_status": 200, "sla_ms": 150},
            )
        else:
            add(
                category="Boundary Payloads & Recovery",
                scenario=f"Post-spike recovery health & authenticated GET latency check (cycle #{r_idx})",
                steps="1. Follow burst scan/auth requests with /health + /analysis/latest probes.\n2. Verify DB pool recovers immediately with p95 <= 200 ms.",
                test_data=f"op=recovery_probe; cycle={r_idx}; users=5",
                expected_result="HTTP 200 healthy status with database='healthy' and zero stalled connections.",
                priority="High",
                meta={"mode": "locust_op", "op": "recovery_probe", "users": 5, "spawn_rate": 1, "expect_status": 200, "sla_ms": 200},
            )

    assert len(cases) == 300, f"Expected 300 LOAD cases, got {len(cases)}"
    return cases
