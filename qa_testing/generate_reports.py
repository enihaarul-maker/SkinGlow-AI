"""Generate initial (or refreshed) 4-suite Excel QA reports for SkinGlow AI."""

from __future__ import annotations

from pathlib import Path
import sys

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from qa_testing.common.catalog_load import build_load_cases
from qa_testing.common.catalog_mobile import build_mobile_cases
from qa_testing.common.catalog_vuln import build_vuln_cases
from qa_testing.common.catalog_web import build_web_cases
from qa_testing.common.xlsx_reporter import summarize_xlsx_report, write_xlsx_report

REPORTS_DIR = REPO_ROOT / "qa_testing" / "reports"


def generate_all_initial_reports() -> list[dict]:
    specs = [
        (
            REPORTS_DIR / "SkinGlow_Load_Testing_Report.xlsx",
            "Load Testing Report (Locust)",
            "300 Locust load, concurrency, image pipeline throughput, pagination, auth-rotation & error-flood cases (LOAD-001 to LOAD-300).",
            "Initial report generated prior to Locust execution.",
            build_load_cases(),
        ),
        (
            REPORTS_DIR / "SkinGlow_Vulnerability_Testing_Report.xlsx",
            "Vulnerability Testing Report (Safe Local OWASP)",
            "300 defensive local OWASP Top-10 aligned checks across AuthZ/IDOR, Crypto/Secrets, Injection/Bounds, Upload Security, Config/Headers & JWT Lifecycle (VULN-001 to VULN-300).",
            "Initial report generated prior to local OWASP test execution.",
            build_vuln_cases(),
        ),
        (
            REPORTS_DIR / "SkinGlow_Selenium_Web_Testing_Report.xlsx",
            "Selenium Web Automation Report (Chrome)",
            "300 Flutter Web browser automation cases across routes, responsive breakpoints, Auth, Workspace, Scan Upload/Validation, Reports, History & Ingredient Checker (WEB-001 to WEB-300).",
            "Initial report generated prior to Selenium Chrome execution.",
            build_web_cases(),
        ),
        (
            REPORTS_DIR / "SkinGlow_Appium_Android_Testing_Report.xlsx",
            "Appium Android Testing Report (UiAutomator2)",
            "300 Android mobile QA cases for com.example.skinanalysis across lifecycle, orientation lock, LAN HTTP config, permissions/camera/gallery, touch accessibility & offline INCI DB (MOBILE-001 to MOBILE-300).",
            "Initial report generated prior to Appium/ADB environment check.",
            build_mobile_cases(),
        ),
    ]

    summaries = []
    for path, title, desc, notes, cases in specs:
        write_xlsx_report(path, title, desc, notes, cases)
        summaries.append(summarize_xlsx_report(path))
    return summaries


if __name__ == "__main__":
    for info in generate_all_initial_reports():
        print(info)
