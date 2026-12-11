"""Runner and Excel updater for Appium Android Testing suite (MOBILE-001 to MOBILE-300)."""

from __future__ import annotations

import os
from pathlib import Path
import sys

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from qa_testing.common.catalog_mobile import build_mobile_cases
from qa_testing.common.xlsx_reporter import TestCaseRecord, summarize_xlsx_report, write_xlsx_report
from qa_testing.mobile_appium.test_mobile_appium import (
    build_android_capabilities,
    check_mobile_environment,
    run_single_appium_case,
)

REPORT_PATH = REPO_ROOT / "qa_testing" / "reports" / "SkinGlow_Appium_Android_Testing_Report.xlsx"


def execute_all_mobile_cases() -> list[TestCaseRecord]:
    cases = build_mobile_cases()
    appium_url = os.environ.get("APPIUM_SERVER_URL", "http://127.0.0.1:4723")
    env_probe = check_mobile_environment(appium_url=appium_url)
    print(f"[MOBILE] Environment check: {env_probe}", flush=True)

    if not env_probe["ready"]:
        blocker = f"BLOCKED: {env_probe['blocker_summary']}"
        for c in cases:
            c.status = "BLOCKED"
            c.actual_result = blocker
        notes = (
            f"Android Appium runtime prerequisites unavailable in current host environment: "
            f"{env_probe['blocker_summary']}. All 300 cases are honestly marked BLOCKED (not executed)."
        )
        write_xlsx_report(
            REPORT_PATH,
            "Appium Android Testing Report (UiAutomator2)",
            "300 Android mobile QA cases for com.example.skinanalysis across lifecycle, orientation lock, LAN HTTP config, permissions/camera/gallery, touch accessibility & offline INCI DB (MOBILE-001 to MOBILE-300).",
            notes,
            cases,
        )
        return cases

    # Live execution path when an Android device/emulator + APK + Appium server ARE running
    from appium import webdriver
    from appium.options.android import UiAutomator2Options

    device_id = env_probe["devices"][0]
    caps = build_android_capabilities(device_id, env_probe["apk_path"])
    options = UiAutomator2Options().load_capabilities(caps)
    driver = webdriver.Remote(appium_url, options=options)
    try:
        for c in cases:
            try:
                status_val, actual = run_single_appium_case(driver, env_probe["adb_binary"], device_id, c.extra)
                c.status = status_val
                c.actual_result = actual
            except Exception as exc:
                c.status = "FAILED"
                c.actual_result = f"Appium execution error: {exc}"
    finally:
        driver.quit()

    notes = f"Executed via Appium UiAutomator2 on Android device {device_id} against {appium_url}."
    write_xlsx_report(
        REPORT_PATH,
        "Appium Android Testing Report (UiAutomator2)",
        "300 Android mobile QA cases for com.example.skinanalysis across lifecycle, orientation lock, LAN HTTP config, permissions/camera/gallery, touch accessibility & offline INCI DB (MOBILE-001 to MOBILE-300).",
        notes,
        cases,
    )
    return cases


if __name__ == "__main__":
    execute_all_mobile_cases()
    print(summarize_xlsx_report(REPORT_PATH))
