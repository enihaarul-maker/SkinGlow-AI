"""300 Selenium Web Automation test cases (WEB-001 to WEB-300) for SkinGlow AI Flutter Web."""

from __future__ import annotations

from qa_testing.common.xlsx_reporter import TestCaseRecord


def build_web_cases() -> list[TestCaseRecord]:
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
                id=f"WEB-{idx:03d}",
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
    # 1. Web Bootstrap, DOM, Routes, Console & Viewports (WEB-001 .. WEB-050: 50 cases)
    # -------------------------------------------------------------------------
    routes = [
        ("#/", "Splash / Entry", "Critical"),
        ("#/login", "Welcome Back / Sign In", "Critical"),
        ("#/register", "Create Account", "Critical"),
        ("#/forgot-password", "Reset Password", "High"),
        ("#/reset-password?token=sampletok.123456", "Confirm Password Reset", "High"),
        ("#/ingredient-checker", "Universal Ingredient Checker", "Critical"),
        ("#/profile-setup", "Profile Setup", "Medium"),
        ("#/home", "Home Shell / Dashboard", "High"),
        ("#/analysis-report", "Analysis Report", "Medium"),
        ("#/scan-comparison", "Scan Comparison", "High"),
    ]
    viewports = [
        (1440, 900, "Desktop 1440x900"),
        (1280, 800, "Laptop 1280x800"),
        (820, 900, "Tablet 820x900"),
        (768, 1024, "Portrait Tablet 768x1024"),
        (390, 844, "Mobile 390x844"),
    ]
    for route, route_label, prio in routes:
        for vw, vh, vp_name in viewports:
            add(
                category="Bootstrap, Routes & Responsive",
                scenario=f"Load '{route}' ({route_label}) cleanly at {vp_name} without horizontal overflow or console SEVERE errors",
                steps=(
                    f"1. Resize headless Chrome viewport to {vw}x{vh}.\n"
                    f"2. Navigate to <web_url>/{route} and enable Flutter accessibility tree.\n"
                    "3. Assert zero HTTP 404 assets, zero uncaught JS exceptions, and scrollWidth <= innerWidth."
                ),
                test_data=f"route={route}; viewport={vw}x{vh}",
                expected_result=f"Flutter Web mounts cleanly at {vw}x{vh}, route renders without horizontal overflow or uncaught SEVERE console errors.",
                priority=prio,
                meta={"suite": "web_route_vp", "route": route, "width": vw, "height": vh, "label": route_label},
            )

    # -------------------------------------------------------------------------
    # 2. Authentication UI Flows in Chrome (WEB-051 .. WEB-110: 60 cases)
    # -------------------------------------------------------------------------
    auth_scenarios = [
        ("Login renders 'Welcome Back', Email, Password fields and 'Sign In' CTA", "login_render", "#/login", "Critical"),
        ("Login empty submit displays email & password required validation errors", "login_empty_validation", "#/login", "Critical"),
        ("Login invalid email format displays validation error cleanly", "login_bad_email", "#/login", "High"),
        ("Login with wrong credentials displays server authentication error without navigation", "login_wrong_pw", "#/login", "Critical"),
        ("Login password visibility toggle reveals/masks password input via semantics", "login_pw_toggle", "#/login", "Medium"),
        ("Login 'Forgot Password?' button navigates directly to #/forgot-password passing email", "login_to_forgot_nav", "#/login", "High"),
        ("Login 'Create Account' link navigates cleanly to #/register", "login_to_register_nav", "#/login", "High"),
        ("Valid login succeeds, stores JWT session, and enters workspace", "login_success_e2e", "#/login", "Critical"),
        ("Register renders Full Name, Email, Password, Confirm Password and 'Create Account'", "register_render", "#/register", "Critical"),
        ("Register rejects short full name (<2 chars) client-side", "register_short_name", "#/register", "High"),
        ("Register rejects short password (<6 chars) client-side", "register_short_pw", "#/register", "High"),
        ("Register rejects mismatched Confirm Password client-side", "register_pw_mismatch", "#/register", "High"),
        ("Register valid synthetic user persists account via POST /auth/register", "register_success_e2e", "#/register", "Critical"),
        ("Register duplicate email surfaces clean error snackbar/banner", "register_duplicate_error", "#/register", "High"),
        ("Forgot Password hides any plaintext dev reset token card in consumer UI", "forgot_no_dev_token", "#/forgot-password", "Critical"),
        ("Forgot Password validates email before submitting recovery request", "forgot_empty_email", "#/forgot-password", "High"),
        ("Forgot Password displays truthful unavailable notice when SMTP unconfigured", "forgot_smtp_unavailable", "#/forgot-password", "Critical"),
        ("Deep link #/reset-password?token=abc pre-fills token reset form cleanly", "reset_deeplink_prefill", "#/reset-password?token=abc.def12345", "High"),
        ("Reset Password enforces matching new & confirm password (>=6 chars)", "reset_pw_mismatch", "#/reset-password?token=abc.def12345", "High"),
        ("Change Password rejects empty/wrong current password cleanly", "change_pw_wrong_current", "#/change-password", "High"),
    ]
    for s_label, s_key, s_route, prio in auth_scenarios:
        for browser_mode, vp in [("Desktop 1440x900", (1440, 900)), ("Tablet 820x900", (820, 900)), ("Mobile 390x844", (390, 844))]:
            add(
                category="Web Auth & Session UI",
                scenario=f"{s_label} on {browser_mode}",
                steps=f"1. Open {s_route} at {vp[0]}x{vp[1]}.\n2. Drive Flutter semantics controls for '{s_key}'.\n3. Verify UI state and backend/session feedback.",
                test_data=f"case={s_key}; route={s_route}; viewport={vp[0]}x{vp[1]}",
                expected_result=f"Authentication control & feedback behaves accurately on {browser_mode}.",
                priority=prio,
                meta={"suite": "web_auth", "case": s_key, "route": s_route, "width": vp[0], "height": vp[1]},
            )

    # -------------------------------------------------------------------------
    # 3. Workspace Navigation, Dashboard & Profile UI (WEB-111 .. WEB-160: 50 cases)
    # -------------------------------------------------------------------------
    workspace_checks = [
        ("Desktop (>=1000px) renders fixed left Editorial Sidebar ('SKINCARE STUDIO')", "sidebar_desktop", 1440, 900, "Critical"),
        ("Tablet (820x900) adapts navigation from wide sidebar to NavigationRail", "rail_tablet", 820, 900, "High"),
        ("Mobile (390x844) adapts navigation to CustomBottomNavBar without clipping", "bottom_nav_mobile", 390, 844, "Critical"),
        ("Dashboard displays latest Overall Score, Skin Progress & Condition Balance cleanly", "dashboard_cards_populated", 1440, 900, "High"),
        ("Dashboard empty state shows 'Start First Skin Scan' onboarding CTA", "dashboard_empty_cta", 1440, 900, "High"),
        ("Dashboard lower-right cards align without excessive empty bottom margin", "dashboard_right_balance", 1440, 900, "Medium"),
        ("Dashboard quick shortcut navigates to Universal Ingredient Checker", "dashboard_to_ingredients", 1440, 900, "High"),
        ("Dashboard 'View Full Analysis & Routine Recommendations' opens Analysis Report", "dashboard_to_report", 1440, 900, "High"),
        ("Profile screen renders Account & Security, Change Password, About & Sign Out", "profile_sections", 1440, 900, "High"),
        ("Profile screen hides technical diagnostic labels (AI Engine / Model Version)", "profile_hides_tech", 1440, 900, "High"),
        ("Profile Sign Out confirmation dialog logs out and redirects to Login cleanly", "profile_signout_flow", 1440, 900, "Critical"),
        ("Profile Setup form validates numeric age, height, weight and skin type", "profile_setup_validation", 1440, 900, "High"),
        ("Profile Setup valid submission persists via POST /profile and opens Home", "profile_setup_submit", 1440, 900, "Critical"),
        ("Desktop Chrome window shrink 1440 -> 390 dynamically transitions sidebar cleanly", "live_resize_transition", 1440, 900, "High"),
        ("CanvasKit / Flutter root semantics node focusable for assistive web navigation", "semantics_enabled", 1440, 900, "High"),
    ]
    for w_idx, (scen, key, vw, vh, prio) in enumerate(workspace_checks):
        add(
            category="Workspace, Dashboard & Profile",
            scenario=scen,
            steps=f"1. Load authenticated SkinGlow Web workspace at {vw}x{vh}.\n2. Inspect navigation/section semantics & layout bounding rects.",
            test_data=f"workspace_case={key}; viewport={vw}x{vh}",
            expected_result="Workspace element renders in expected position without overlap or overflow.",
            priority=prio,
            meta={"suite": "web_workspace", "case": key, "width": vw, "height": vh, "requires_auth": True},
        )
    # 35 more parameterized viewport/theme/history/comparison workspace checks (126..160)
    skin_types = ["Normal", "Oily", "Dry", "Combination", "Sensitive"]
    for st in skin_types:
        add(
            category="Workspace, Dashboard & Profile",
            scenario=f"Profile Setup persists skin_type='{st}' cleanly and displays Personalized Routine",
            steps=f"1. Select skin type '{st}' on Profile Setup.\n2. Save and verify dashboard displays tailored profile chip.",
            test_data=f"skin_type={st}",
            expected_result=f"Profile saves skin_type='{st}' and updates Dashboard.",
            priority="Medium",
            meta={"suite": "web_profile_type", "skin_type": st},
        )
    for bp in [320, 360, 390, 480, 600, 720, 820, 920, 1000, 1024, 1180, 1280, 1366, 1440, 1600, 1920]:
        add(
            category="Workspace, Dashboard & Profile",
            scenario=f"Document body maintains zero horizontal scrollbar (scrollWidth <= innerWidth) at width={bp}px on /#/login",
            steps=f"1. Resize browser window to {bp}x900.\n2. Evaluate document.documentElement.scrollWidth <= window.innerWidth.",
            test_data=f"route=#/login; width={bp}; height=900",
            expected_result=f"Zero horizontal document overflow at {bp}px.",
            priority="Medium",
            meta={"suite": "web_no_overflow", "route": "#/login", "width": bp, "height": 900},
        )
    for r_bp in [360, 390, 600, 768, 820, 920, 1024, 1200, 1280, 1440, 1600, 1920, 2560, 412]:
        add(
            category="Workspace, Dashboard & Profile",
            scenario=f"Ingredient Checker route #/ingredient-checker renders with zero horizontal overflow at width={r_bp}px",
            steps=f"1. Open #/ingredient-checker at {r_bp}x900.\n2. Verify flutter loader mount and zero document overflow.",
            test_data=f"route=#/ingredient-checker; width={r_bp}; height=900",
            expected_result=f"Route loads cleanly without horizontal scrollbar at {r_bp}px.",
            priority="Medium",
            meta={"suite": "web_no_overflow", "route": "#/ingredient-checker", "width": r_bp, "height": 900},
        )

    # -------------------------------------------------------------------------
    # 4. Scan Upload, Preview, Validation UI & Report/Compare (WEB-161 .. WEB-240: 80 cases)
    # -------------------------------------------------------------------------
    upload_web_cases = [
        ("Valid portrait upload shows full-frame BoxFit.contain preview & green 'Ready for Analysis' badge", "valid_portrait_preview", "Critical"),
        ("Landscape photo upload displays uncropped full preview without stretching", "landscape_uncropped", "High"),
        ("Close-up portrait shows full forehead/chin in Scan preview and avoids false FACE_TOO_SMALL", "closeup_accepted", "Critical"),
        ("Distant small face shows red 'Not Ready — Face Too Small' badge and disabled Analyze Skin button", "small_face_red_disabled", "Critical"),
        ("Blurry photo shows red 'Not Ready' blur badge and disables 'Analyze Skin' button", "blurry_red_disabled", "Critical"),
        ("Non-face image shows red 'Not Ready — No Face Detected' badge and disables 'Analyze Skin' button", "nonface_red_disabled", "Critical"),
        ("Tiger/animal photo shows 'Animal Image Detected — Please Upload a Human Face' and disables Analyze Skin", "animal_rejected_red", "Critical"),
        ("Retake Photo resets validation badge cleanly back to initial upload prompt", "retake_resets_state", "High"),
        ("Clicking enabled 'Analyze Skin' uploads scan and navigates to Analysis Report", "analyze_navigates_report", "Critical"),
        ("Guide modal opens 'Photo Capture Standards' dialog cleanly and closes on 'I Understand, Continue'", "capture_guide_modal", "Medium"),
    ]
    for scen, key, prio in upload_web_cases:
        for vp_label, vw, vh in [("Desktop", 1440, 900), ("Mobile", 390, 844)]:
            add(
                category="Scan Upload & Validation UI",
                scenario=f"{scen} on Web ({vp_label} {vw}x{vh})",
                steps=f"1. Open Upload/Scan view at {vw}x{vh}.\n2. Trigger scenario '{key}'.\n3. Verify badge color, button disabled state, and preview containment.",
                test_data=f"upload_case={key}; viewport={vw}x{vh}",
                expected_result="Accurate validation status badge, disabled Analyze button on failure, and uncropped photo preview.",
                priority=prio,
                meta={"suite": "web_upload", "case": key, "width": vw, "height": vh},
            )

    report_history_cases = [
        ("Analysis Report displays complete uploaded photograph cleanly with BoxFit.contain", "report_full_photo", "Critical"),
        ("Analysis Report shows Clarity score direction label (higher = healthier clarity)", "report_clarity_label", "High"),
        ("Expandable 'How is this score calculated?' reveals weighted formula 30/25/25/20", "report_formula_expand", "Critical"),
        ("Explainability renders measured features for Acne, Redness, Dark Spots and Texture", "report_metric_cards", "Critical"),
        ("Image quality & detector telemetry section displays canonical resolution & face status", "report_quality_section", "High"),
        ("Visual Region Inspection overlay aligns with processed canonical crop cleanly", "report_overlay_toggle", "High"),
        ("Limitations & non-medical disclaimer banner clearly visible on report", "report_limitations_banner", "High"),
        ("Legacy scan without stored telemetry shows truthful fallback notice cleanly", "report_legacy_fallback", "High"),
        ("History desktop places Comparison banner + Score Trend chart side-by-side above 3-col scan grid", "history_desktop_layout", "High"),
        ("History scan card click opens corresponding Analysis Report cleanly", "history_to_report", "High"),
        ("History 'Compare' button opens Scan Comparison with two selected scans", "history_to_compare", "High"),
        ("Scan Comparison left/right columns remain vertically balanced above 'Return to History'", "compare_balanced_columns", "High"),
        ("Scan Comparison displays before/after portraits and metric score deltas", "compare_deltas", "High"),
        ("Offline backend unreachable displays friendly retry banner instead of hanging spinner", "offline_error_graceful", "Medium"),
        ("Refresh-token 401 recovery transparently refreshes JWT without dropping Dashboard", "silent_refresh_recovery", "Critical"),
    ]
    for scen, key, prio in report_history_cases:
        for vp_label, vw, vh in [("Desktop", 1440, 900), ("Tablet", 820, 900), ("Mobile", 390, 844), ("Wide 1920", 1920, 1080)]:
            add(
                category="Report, History & Comparison UI",
                scenario=f"{scen} at {vp_label} ({vw}x{vh})",
                steps=f"1. Open target screen at {vw}x{vh}.\n2. Inspect rendered layout geometry, expandables, and actions.",
                test_data=f"report_case={key}; viewport={vw}x{vh}",
                expected_result="Layout renders cleanly across responsive breakpoints with zero clipping or blank columns.",
                priority=prio,
                meta={"suite": "web_report_history", "case": key, "width": vw, "height": vh},
            )

    # -------------------------------------------------------------------------
    # 5. Universal Ingredient Checker Full-Width Web Flow (WEB-241 .. WEB-300: 60 cases)
    # -------------------------------------------------------------------------
    presets = [
        ("Minimalist 10% Niacinamide", 9),
        ("CeraVe Moisturizing Cream", 15),
        ("La Roche-Posay Anthelios SPF", 10),
        ("Cetaphil Gentle Cleanser", 7),
    ]
    for preset_name, p_count in presets:
        for vw, vh in [(1440, 900), (1024, 768), (820, 900), (390, 844)]:
            add(
                category="Ingredient Checker Web E2E",
                scenario=f"Brand preset '{preset_name}' ({p_count} INCI) analyzes & renders full-width at {vw}x{vh}",
                steps=f"1. Open #/ingredient-checker at {vw}x{vh}.\n2. Click preset pill '{preset_name}'.\n3. Verify summary count ({p_count} INCI), CosIng notice, and responsive grid.",
                test_data=f"preset={preset_name}; expected_count={p_count}; viewport={vw}x{vh}",
                expected_result=f"Preset populates textarea, triggers analysis, displays All ({p_count}), and renders 2 cols >=540px or 1 col <540px.",
                priority="Critical" if vw == 1440 else "High",
                meta={"suite": "web_ing_preset", "preset": preset_name, "count": p_count, "width": vw, "height": vh},
            )

    filter_tabs = ["All", "Beneficial", "Neutral", "Concerns", "Unknown"]
    for f_tab in filter_tabs:
        for vw, vh in [(1440, 900), (820, 900), (390, 844)]:
            add(
                category="Ingredient Checker Web E2E",
                scenario=f"Filter tab '{f_tab}' updates visible ingredient cards without breaking grid width at {vw}x{vh}",
                steps=f"1. Analyze formulation containing mixed + unknown ingredients at {vw}x{vh}.\n2. Click '{f_tab}' filter chip.\n3. Confirm filtered subset & full-width grid alignment.",
                test_data=f"filter={f_tab}; viewport={vw}x{vh}",
                expected_result=f"Only '{f_tab}' matching cards remain visible, maintaining column alignment.",
                priority="High",
                meta={"suite": "web_ing_filter", "filter": f_tab, "width": vw, "height": vh},
            )

    ing_counts = [1, 5, 16, 17, 24, 33, 40]
    for count in ing_counts:
        for vw, vh in [(1440, 900), (820, 900), (390, 844)]:
            cols = 2 if vw >= 540 else 1
            add(
                category="Ingredient Checker Web E2E",
                scenario=f"Custom {count}-ingredient list renders all {count} cards in exact order ({cols}-col grid, no blank left pane) at {vw}x{vh}",
                steps=f"1. Enter {count} comma-separated INCI names at {vw}x{vh}.\n2. Click 'Analyze Product Formulation'.\n3. Verify full-width results beneath top section, {cols}-column layout, and all {count} cards visible.",
                test_data=f"ingredient_count={count}; expected_cols={cols}; viewport={vw}x{vh}",
                expected_result=f"All {count} ingredient cards render in exact order across full content width ({cols} columns).",
                priority="Critical" if count == 33 else "Medium",
                meta={"suite": "web_ing_count", "count": count, "width": vw, "height": vh},
            )

    extra_ing_cases = [
        ("Empty ingredient textarea click shows SnackBar guidance prompt cleanly", "ing_empty_submit"),
        ("Clear button resets textarea, hides result grid, and restores pre-analysis guide", "ing_clear_reset"),
        ("Semicolon and newline separated INCI list parses cleanly alongside commas", "ing_multi_delimiter"),
        ("Unknown misspelling displays Unrated badge + verification warning without fabricated rating", "ing_unknown_honest"),
        ("EU CosIng regulatory notice card and educational disclaimer remain readable", "ing_notices_visible"),
        ("Analyze remains responsive when external network lookup stalls/times out", "ing_timeout_resilient"),
        ("Web favicon.png, manifest.json, and Flutter font assets load HTTP 200", "web_assets_http200"),
        ("Flutter service worker / bootstrap JS initializes without uncaught syntax error", "web_bootstrap_js"),
    ]
    for scen, key in extra_ing_cases:
        add(
            category="Ingredient Checker Web E2E",
            scenario=scen,
            steps=f"1. Execute check '{key}' in headless Chrome against built Flutter Web app.\n2. Verify DOM/console state.",
            test_data=f"web_case={key}",
            expected_result="Expected UI/asset check succeeds cleanly.",
            priority="High",
            meta={"suite": "web_misc", "case": key},
        )

    assert len(cases) == 300, f"Expected 300 WEB cases, got {len(cases)}"
    return cases
