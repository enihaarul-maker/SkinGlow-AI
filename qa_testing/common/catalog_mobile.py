"""300 Appium Android Testing cases (MOBILE-001 to MOBILE-300) for com.example.skinanalysis."""

from __future__ import annotations

from qa_testing.common.xlsx_reporter import TestCaseRecord


def build_mobile_cases() -> list[TestCaseRecord]:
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
                id=f"MOBILE-{idx:03d}",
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
    # 1. Android Launch, Splash, Orientation, Lifecycle & Storage (MOBILE-001 .. MOBILE-050: 50 cases)
    # -------------------------------------------------------------------------
    lifecycle_cases = [
        ("Cold launch APK launches MainActivity within <= 4s cleanly", "cold_launch", "Critical"),
        ("Splash screen transitions smoothly to Login (logged out) or Home (logged in)", "splash_routing", "Critical"),
        ("Activity enforces portrait lock per SystemChrome.setPreferredOrientations", "portrait_orientation_lock", "High"),
        ("Rotating device physically keeps app safely locked in portrait without restart crash", "device_rotation_safe", "Medium"),
        ("Backgrounding app for 10s then foregrounding preserves active screen & state", "warm_resume_10s", "High"),
        ("Pressing Android Hardware Back on Home shows exit/nav behavior without black screen", "android_back_home", "High"),
        ("Pressing Android Back from Ingredient Checker returns directly to Dashboard", "android_back_ingredients", "High"),
        ("App Kill & Relaunch preserves JWT session in flutter_secure_storage", "secure_storage_persistence", "Critical"),
        ("Debug APK connects to configured LAN backend http://10.245.134.167:8000", "android_lan_cleartext_api", "Critical"),
        ("Airplane / offline mode surfaces clear network error instead of infinite spinner", "offline_error_handling", "Critical"),
    ]
    android_profiles = [
        ("Pixel 6 API 33 (1080x2400)", "API33_Pixel"),
        ("Samsung A54 API 34 (1080x2340)", "API34_Galaxy"),
        ("Compact Phone 360x780 API 30", "API30_Compact"),
        ("Budget Device API 28 (720x1520)", "API28_LowDPI"),
        ("Android Tablet API 33 (1600x2560)", "API33_Tablet"),
    ]
    for scen, key, prio in lifecycle_cases:
        for dev_label, dev_key in android_profiles:
            add(
                category="Lifecycle, Storage & LAN Config",
                scenario=f"{scen} [{dev_label}]",
                steps=(
                    f"1. Start Appium UiAutomator2 session on {dev_label} for com.example.skinanalysis.\n"
                    f"2. Run action '{key}'.\n"
                    "3. Assert activity state, logs (adb logcat), and expected behavior."
                ),
                test_data=f"device={dev_key}; appPackage=com.example.skinanalysis; action={key}",
                expected_result=f"App completes '{key}' smoothly on {dev_label} with zero ANR or unhandled exception.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    # -------------------------------------------------------------------------
    # 2. Android Auth, Soft Keyboard & Deep Linking (MOBILE-051 .. MOBILE-110: 60 cases)
    # -------------------------------------------------------------------------
    mobile_auth_actions = [
        ("Login renders Email, Password inputs, visibility icon, and Sign In button cleanly", "m_login_render", "Critical"),
        ("Login email field opens email IME keyboard without overlapping Sign In button", "m_login_ime_email", "High"),
        ("Login soft keyboard Next moves focus smoothly from Email to Password", "m_login_ime_next", "Medium"),
        ("Login invalid credentials shows clean red SnackBar/error card", "m_login_wrong_pw", "Critical"),
        ("Login valid synthetic user navigates cleanly via LAN API to Dashboard/Profile Setup", "m_login_success", "Critical"),
        ("Register validates Full Name, Email, Password (>=6), Confirm Password on mobile", "m_register_validation", "Critical"),
        ("Register scrollable column prevents RenderFlex bottom overflow when keyboard open", "m_register_keyboard_scroll", "Critical"),
        ("Register creates new user cleanly and persists initial tokens", "m_register_success", "Critical"),
        ("Forgot Password hides dev reset token card and handles unavailable SMTP truthfully", "m_forgot_no_dev_token", "Critical"),
        ("Android deep-link intent launches /reset-password?token=... directly into Reset view", "m_reset_deeplink_intent", "High"),
        ("Change Password accepts Current/New/Confirm passwords and rotates tokens cleanly", "m_change_pw_success", "High"),
        ("Logout clears flutter_secure_storage + SharedPreferences and blocks Android Back return", "m_logout_clears_backstack", "Critical"),
    ]
    for scen, key, prio in mobile_auth_actions:
        for dev_label, dev_key in android_profiles:
            add(
                category="Android Auth & Keyboard UI",
                scenario=f"{scen} [{dev_label}]",
                steps=(
                    f"1. Launch Appium session on {dev_label}.\n"
                    "2. Trigger soft keyboard / touch interactions via UiAutomator2.\n"
                    f"3. Verify '{key}' succeeds cleanly."
                ),
                test_data=f"device={dev_key}; auth_flow={key}",
                expected_result="Auth form, IME keyboard scrolling, deep link, and secure storage behave correctly.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    # -------------------------------------------------------------------------
    # 3. Runtime Permissions, Camera, Gallery Picker & Scan Validation (MOBILE-111 .. MOBILE-170: 60 cases)
    # -------------------------------------------------------------------------
    media_scenarios = [
        ("Take Photo requests CAMERA runtime permission dialog on fresh install", "perm_camera_prompt", "Critical"),
        ("Granting CAMERA permission opens native camera viewfinder cleanly", "perm_camera_allow", "Critical"),
        ("Denying CAMERA permission shows informative recovery message without crash", "perm_camera_deny", "High"),
        ("Denying 'Don't ask again' directs user gracefully rather than freezing button", "perm_camera_permanent_deny", "High"),
        ("Gallery Upload grants photo/media permission and picks high-res JPEG portrait", "gallery_pick_portrait", "Critical"),
        ("Gallery Upload of landscape photo preserves full framing with BoxFit.contain", "gallery_pick_landscape", "High"),
        ("Front/Rear camera capture handles Android EXIF orientation tag (90/270 deg) properly", "exif_rotation_preserved", "Critical"),
        ("Close-up portrait passes validation with green 'Ready for Analysis' badge", "m_closeup_valid", "Critical"),
        ("Distant tiny portrait shows red 'Not Ready — Face Too Small' and disables Analyze Skin", "m_small_face_blocked", "Critical"),
        ("Blurry photo capture shows red 'Not Ready' blur badge and keeps Analyze disabled", "m_blurry_blocked", "Critical"),
        ("Tiger/animal photo shows 'Animal Image Detected — Please Upload a Human Face'", "m_tiger_rejected", "Critical"),
        ("Object/non-face photo shows red 'Not Ready — No Face Detected' status", "m_nonface_blocked", "High"),
        ("Valid skin scan uploads via multipart POST /analysis/scan and navigates to Report", "m_scan_upload_report", "Critical"),
        ("Retake Photo resets preview and disables Analyze until re-validated", "m_retake_reset", "High"),
        ("Capture Standards Guide modal scrolls cleanly on small 360dp phones", "m_guide_modal_scroll", "Medium"),
    ]
    for scen, key, prio in media_scenarios:
        for dev_tier, dev_key in [("Android 13/14 Scoped Media", "API33_34"), ("Android 11/12 Legacy Storage", "API30_32"), ("Camera2 Front-Facing Device", "Cam2_Front"), ("Low-Memory Emulator", "LowRAM_EMU")]:
            add(
                category="Camera, Gallery & Image Validation",
                scenario=f"{scen} ({dev_tier})",
                steps=f"1. Push test fixture image to /sdcard/Pictures via adb if gallery flow.\n2. Run Appium UiAutomator2 flow '{key}' under {dev_tier}.\n3. Assert badge color, button state, and preview containment.",
                test_data=f"tier={dev_key}; media_case={key}",
                expected_result="Native Android permissions, image picker, EXIF handling, and validation badges function accurately.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    # -------------------------------------------------------------------------
    # 4. Dashboard, Bottom Navigation, Profile & Accessibility (MOBILE-171 .. MOBILE-220: 50 cases)
    # -------------------------------------------------------------------------
    ui_touch_checks = [
        ("Bottom Navigation switches tabs (Home, Scan, History, Profile) smoothly on tap", "m_bottom_nav_tabs", "Critical"),
        ("All clickable CTA buttons meet Android >=48x48dp touch target guideline", "m_touch_targets_48dp", "High"),
        ("Dashboard scrolls vertically cleanly with 0 RenderFlex yellow/black overflow stripes", "m_dashboard_scroll", "High"),
        ("Dashboard pull-to-refresh re-fetches /analysis/latest cleanly", "m_dashboard_refresh", "Medium"),
        ("Profile Setup age/height/weight inputs use numeric keypad cleanly", "m_profile_numeric_ime", "Medium"),
        ("Profile Setup allergies multiline field submits & returns to Dashboard", "m_profile_allergies", "Medium"),
        ("Profile Screen hides developer diagnostics (AI Engine / Model Version)", "m_profile_clean_consumer", "High"),
        ("Profile Screen About SkinGlow AI sheet opens and closes via Done/Back", "m_profile_about", "Medium"),
        ("Dashboard at OS font scale 1.0x wraps headings cleanly without truncation", "m_font_scale_1_0", "Medium"),
        ("Dashboard at OS font scale 1.3x avoids overflow across cards & nav bar", "m_font_scale_1_3", "High"),
    ]
    for scen, key, prio in ui_touch_checks:
        for dev_label, dev_key in android_profiles:
            add(
                category="Mobile Workspace & Accessibility",
                scenario=f"{scen} [{dev_label}]",
                steps=f"1. Attach Appium driver to {dev_label}.\n2. Execute gesture/accessibility check '{key}'.\n3. Verify layout bounds & zero logcat FlutterError.",
                test_data=f"device={dev_key}; check={key}",
                expected_result="UI renders cleanly within screen bounds with accessible touch targets.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    # -------------------------------------------------------------------------
    # 5. Report, History, Scan Comparison & Local SQLite/Cache (MOBILE-221 .. MOBILE-260: 40 cases)
    # -------------------------------------------------------------------------
    report_mobile_checks = [
        ("Analysis Report displays complete portrait with BoxFit.contain on phone screen", "m_report_full_photo", "Critical"),
        ("Tapping 'How is this score calculated?' smoothly expands formula breakdown (30/25/25/20)", "m_report_explain_expand", "Critical"),
        ("Metric clarity labels explicitly show higher score = healthier clarity on mobile", "m_report_clarity_text", "High"),
        ("Visual Region Inspection toggle renders overlay accurately aligned with normalized crop", "m_report_overlay_toggle", "High"),
        ("Tapping 'Back to Dashboard' from Report navigates cleanly without stale route stack", "m_report_back_dash", "High"),
        ("History loads thumbnail previews over LAN API cleanly and caches cleanly", "m_history_thumbnails", "High"),
        ("History SQflite local cache displays saved metadata if backend briefly offline", "m_sqflite_cache_read", "Medium"),
        ("History scan selector opens Scan Comparison screen cleanly", "m_history_compare", "High"),
        ("Scan Comparison stacks Before/After cards vertically on mobile without clipping", "m_compare_mobile_stack", "High"),
        ("Scan Comparison metric delta chips remain crisp & readable on 360dp width", "m_compare_deltas_mobile", "Medium"),
    ]
    for scen, key, prio in report_mobile_checks:
        for dev_label, dev_key in android_profiles[:4]:
            add(
                category="Mobile Report, History & Cache",
                scenario=f"{scen} [{dev_label}]",
                steps=f"1. Navigate to Analysis Report / History / Scan Comparison on {dev_label}.\n2. Verify rendering & gestures for '{key}'.",
                test_data=f"device={dev_key}; report_mobile={key}",
                expected_result="Report, History, overlays, and Scan Comparison work cleanly on touch screen.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    # -------------------------------------------------------------------------
    # 6. Android Ingredient Checker & Tablet vs Phone Grid (MOBILE-261 .. MOBILE-300: 40 cases)
    # -------------------------------------------------------------------------
    ing_mobile_checks = [
        ("Phone (<540dp) displays Ingredient Breakdown in clean 1-column stack", "m_ing_phone_1col", "Critical"),
        ("Android Tablet (>=540dp) displays Ingredient Breakdown in 2-column grid", "m_ing_tablet_2col", "High"),
        ("Long 33-ingredient Android clipboard paste displays all 33 cards in exact order", "m_ing_paste_33", "Critical"),
        ("Filter chips wrap neatly via Wrap widget without horizontal clipping on 360dp", "m_ing_filter_wrap", "High"),
        ("Tapping 'Beneficial', 'Neutral', 'Concerns' updates counts & list instantaneously", "m_ing_filter_tap", "High"),
        ("Tapping any of the 4 Brand Formulation preset pills loads & analyzes offline DB", "m_ing_presets_tap", "High"),
        ("Pre-warmed INCI asset database (assets/data/) parses 500+ names cleanly offline", "m_ing_offline_assets", "High"),
        ("Clear X icon resets text input and restores pre-analysis UI cleanly", "m_ing_clear_btn", "Medium"),
    ]
    for scen, key, prio in ing_mobile_checks:
        for dev_label, dev_key in android_profiles:
            add(
                category="Android Ingredient Checker",
                scenario=f"{scen} [{dev_label}]",
                steps=f"1. Open Ingredient Checker on {dev_label} via Appium.\n2. Run '{key}' via touch/clipboard actions.\n3. Verify layout columns, zero overflow, and counts.",
                test_data=f"device={dev_key}; mobile_ing={key}",
                expected_result="Ingredient Checker renders cleanly and computes accurate results on Android.",
                priority=prio,
                meta={"action": key, "device": dev_key},
            )

    assert len(cases) == 300, f"Expected 300 MOBILE cases, got {len(cases)}"
    return cases
