"""Selenium WebDriver helpers for driving SkinGlow AI Flutter Web in headless Chrome."""

from __future__ import annotations

import http.server
import os
from pathlib import Path
import socket
import socketserver
import subprocess
import tempfile
import threading
import time
import urllib.request
from typing import Any

from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
BACKEND_DIR = REPO_ROOT / "backend"
BACKEND_PY = BACKEND_DIR / "venv" / "Scripts" / "python.exe"
WEB_BUILD_DIR = REPO_ROOT / "skinanalysis" / "build" / "web"


def find_cached_chromedriver() -> str | None:
    """Locate Selenium Manager's cached ChromeDriver executable if present."""
    cache_dir = Path.home() / ".cache" / "selenium" / "chromedriver"
    if cache_dir.exists():
        matches = sorted(cache_dir.rglob("chromedriver.exe"), reverse=True)
        if matches:
            return str(matches[0])
    return None


def find_free_port(preferred: int | None = None) -> int:
    if preferred is not None:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind(("127.0.0.1", preferred))
                return preferred
            except OSError:
                pass
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def is_port_open(port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(0.5)
        return s.connect_ex(("127.0.0.1", port)) == 0


class LocalWebEnvironment:
    """Context manager running isolated FastAPI (port 8000 if free) + Flutter Web static server + Chrome WebDriver."""

    def __init__(self) -> None:
        self.temp_root = Path(tempfile.mkdtemp(prefix="skinglow_web_env_"))
        self.api_proc: subprocess.Popen | None = None
        self.httpd: socketserver.TCPServer | None = None
        self.web_port: int = 0
        self.api_port: int = 8000
        self.driver: webdriver.Chrome | None = None
        self.api_owned = False

    def __enter__(self) -> "LocalWebEnvironment":
        if not WEB_BUILD_DIR.exists():
            raise RuntimeError(f"Flutter Web build folder missing: {WEB_BUILD_DIR}")

        # Start isolated FastAPI backend on port 8000 if available (matches constants.dart web base URL)
        if not is_port_open(8000):
            db_file = self.temp_root / "selenium_test.db"
            storage_dir = self.temp_root / "storage"
            upload_dir = storage_dir / "uploads"
            upload_dir.mkdir(parents=True, exist_ok=True)
            env = os.environ.copy()
            env["ENVIRONMENT"] = "testing"
            env["DATABASE_URL"] = f"sqlite+aiosqlite:///{db_file.as_posix()}"
            env["STORAGE_DIR"] = str(storage_dir)
            env["UPLOAD_DIR"] = str(upload_dir)
            env["BACKEND_CORS_ORIGINS"] = '["*"]'
            self.api_proc = subprocess.Popen(
                [str(BACKEND_PY), "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", "8000", "--log-level", "warning"],
                cwd=str(BACKEND_DIR),
                env=env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.STDOUT,
            )
            self.api_owned = True
            deadline = time.monotonic() + 20.0
            while time.monotonic() < deadline:
                try:
                    with urllib.request.urlopen("http://127.0.0.1:8000/health", timeout=1.5) as r:
                        if r.status == 200:
                            break
                except Exception:
                    time.sleep(0.25)

        bootstrap_patched = (WEB_BUILD_DIR / "flutter_bootstrap.js").read_text(encoding="utf-8").replace(
            "_flutter.loader.load({\n",
            '_flutter.loader.load({\n  config: {canvasKitBaseUrl: "/canvaskit/"},\n',
        )

        class OfflineFlutterHandler(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, directory=str(WEB_BUILD_DIR), **kwargs)

            def log_message(self, format, *args):
                pass

            def do_GET(self):
                if self.path.split("?")[0] == "/flutter_bootstrap.js":
                    data = bootstrap_patched.encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/javascript")
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data)
                    return
                super().do_GET()

        self.httpd = socketserver.ThreadingTCPServer(("127.0.0.1", 0), OfflineFlutterHandler)
        self.web_port = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

        options = Options()
        options.add_argument("--headless=new")
        options.add_argument("--no-sandbox")
        options.add_argument("--disable-gpu")
        options.add_argument("--disable-dev-shm-usage")
        options.add_argument("--window-size=1440,900")
        options.set_capability("goog:loggingPrefs", {"browser": "ALL"})
        user_data_dir = self.temp_root / "chrome_profile"
        user_data_dir.mkdir(parents=True, exist_ok=True)
        options.add_argument(f"--user-data-dir={user_data_dir}")

        cd_path = find_cached_chromedriver()
        if cd_path:
            self.driver = webdriver.Chrome(service=Service(executable_path=cd_path), options=options)
        else:
            self.driver = webdriver.Chrome(options=options)
        self.driver.set_page_load_timeout(20)
        return self

    def __exit__(self, exc_type, exc_val, exc_tb) -> None:
        if self.driver:
            try:
                self.driver.quit()
            except Exception:
                pass
        if self.httpd:
            try:
                self.httpd.shutdown()
                self.httpd.server_close()
            except Exception:
                pass
        if self.api_proc and self.api_owned:
            try:
                self.api_proc.terminate()
                self.api_proc.wait(timeout=5)
            except Exception:
                self.api_proc.kill()
        import shutil
        shutil.rmtree(self.temp_root, ignore_errors=True)

    @property
    def base_url(self) -> str:
        return f"http://127.0.0.1:{self.web_port}"


def enable_semantics(driver: webdriver.Chrome, wait_s: float = 10.0) -> bool:
    """Wait for Flutter Web mount and activate its accessibility semantics tree."""
    deadline = time.monotonic() + wait_s
    while time.monotonic() < deadline:
        res = driver.execute_script(
            """
            const ph = document.querySelector('flt-semantics-placeholder');
            if (ph) { ph.click(); return 'clicked'; }
            const existing = document.querySelector('flt-semantics, flutter-view');
            if (existing) return 'present';
            return null;
            """
        )
        if res == "clicked":
            time.sleep(0.6)
            return True
        if res == "present":
            time.sleep(0.3)
            sem_count = driver.execute_script("return document.querySelectorAll('flt-semantics').length;")
            if sem_count > 0:
                return True
        time.sleep(0.25)
    return False


def wait_for_label(driver: webdriver.Chrome, needle: str, timeout_s: float = 8.0) -> bool:
    deadline = time.monotonic() + timeout_s
    low = needle.lower()
    while time.monotonic() < deadline:
        driver.execute_script("document.querySelector('flt-semantics-placeholder')?.click();")
        snap = get_snapshot(driver)
        if any(low in item["text"].lower() for item in snap["nodes"]):
            return True
        time.sleep(0.25)
    return False


def get_snapshot(driver: webdriver.Chrome) -> dict[str, Any]:
    """Capture DOM geometry, scroll dimensions, current hash, and Flutter semantics labels quickly."""
    return driver.execute_script(
        """
        const nodes = [];
        document.querySelectorAll('flt-semantics, input, textarea, [aria-label], [role]').forEach((el) => {
            const label = (el.getAttribute('aria-label') || el.getAttribute('placeholder') || el.innerText || '').trim();
            if (!label) return;
            const r = el.getBoundingClientRect();
            nodes.push({
                tag: el.tagName.toLowerCase(),
                role: el.getAttribute('role') || '',
                type: el.getAttribute('type') || '',
                text: label,
                left: r.left,
                top: r.top,
                right: r.right,
                bottom: r.bottom,
                width: r.width,
                height: r.height
            });
        });
        return {
            title: document.title || '',
            hash: window.location.hash || '',
            innerWidth: window.innerWidth,
            innerHeight: window.innerHeight,
            scrollWidth: document.documentElement.scrollWidth,
            hasFlutterView: !!document.querySelector('flutter-view, flt-glass-pane'),
            semCount: nodes.length,
            nodes: nodes
        };
        """
    )


def get_severe_console_errors(driver: webdriver.Chrome) -> list[str]:
    """Return uncaught browser SEVERE console errors, filtering known offline external font CDN block."""
    out: list[str] = []
    try:
        for entry in driver.get_log("browser"):
            if entry.get("level") == "SEVERE":
                msg = entry.get("message", "")
                if "fonts.gstatic.com" in msg or "fonts.googleapis.com" in msg:
                    continue
                out.append(msg)
    except Exception:
        pass
    return out


def set_input_value(driver: webdriver.Chrome, label_substr: str, value: str) -> bool:
    """Locate Flutter Web HTML <input>/<textarea> by aria-label substring and enter synthetic value."""
    enable_semantics(driver, wait_s=5.0)
    inputs = driver.find_elements(By.CSS_SELECTOR, "input, textarea")
    low = label_substr.lower()
    target = None
    for el in inputs:
        lbl = (el.get_attribute("aria-label") or el.get_attribute("placeholder") or "").lower()
        if lbl == low:
            target = el
            break
    if target is None:
        for el in inputs:
            lbl = (el.get_attribute("aria-label") or el.get_attribute("placeholder") or "").lower()
            if low in lbl:
                target = el
                break
    if target is None and len(inputs) == 1:
        target = inputs[0]
    if target is None:
        return False
    driver.execute_script("arguments[0].scrollIntoView({block:'center'}); arguments[0].focus();", target)
    try:
        target.click()
    except Exception:
        driver.execute_script("arguments[0].click();", target)
    target.send_keys(Keys.CONTROL, "a")
    target.send_keys(Keys.BACKSPACE)
    if value:
        target.send_keys(value)
    time.sleep(0.2)
    return True


def click_semantic(driver: webdriver.Chrome, label_substr: str, exact: bool = False) -> bool:
    """Click a visible Flutter semantics element matching label text."""
    enable_semantics(driver, wait_s=5.0)
    low = label_substr.lower()
    clicked = driver.execute_script(
        """
        const needle = arguments[0];
        const exact = arguments[1];
        const candidates = Array.from(document.querySelectorAll('flt-semantics, [role="button"], button, a'));
        // Prefer interactive role nodes with shortest matching label
        const scored = [];
        for (const el of candidates) {
            const txt = (el.getAttribute('aria-label') || el.innerText || '').trim();
            if (!txt) continue;
            const tLow = txt.toLowerCase();
            const match = exact ? (tLow === needle) : tLow.includes(needle);
            if (!match) continue;
            const r = el.getBoundingClientRect();
            if (r.width <= 0 || r.height <= 0) continue;
            const roleBonus = el.getAttribute('role') === 'button' ? 0 : 1000;
            scored.push({el, score: roleBonus + txt.length});
        }
        scored.sort((a, b) => a.score - b.score);
        if (!scored.length) return false;
        const target = scored[0].el;
        target.scrollIntoView({block: 'center'});
        target.click();
        return true;
        """,
        low,
        exact,
    )
    time.sleep(0.35)
    return bool(clicked)
