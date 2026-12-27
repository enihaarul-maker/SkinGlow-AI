"""Selenium WebDriver helpers for driving SkinGlow AI Flutter Web in headless Chrome."""

from __future__ import annotations

import http.server
import os
from pathlib import Path
import shutil
import socket
import socketserver
import subprocess
import sys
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
WEB_BUILD_DIR = REPO_ROOT / "skinanalysis" / "build" / "web"


def _python_has_modules(python_exe: Path, modules: tuple[str, ...]) -> bool:
    if os.path.abspath(python_exe) == os.path.abspath(sys.executable):
        import importlib.util
        return all(importlib.util.find_spec(mod) is not None for mod in modules)
    check = (
        "import importlib.util, sys; "
        "sys.exit(0 if all(importlib.util.find_spec(m) is not None for m in sys.argv[1:]) else 1)"
    )
    res = subprocess.run([os.path.abspath(python_exe), "-c", check, *modules], capture_output=True)
    return res.returncode == 0


def resolve_backend_python(
    required_modules: tuple[str, ...] = ("fastapi", "uvicorn", "cv2", "PIL", "httpx", "aiosqlite"),
) -> Path:
    """Resolve a cross-platform Python interpreter containing backend/CV dependencies."""
    explicit = os.environ.get("BACKEND_PYTHON", "").strip()
    if explicit:
        explicit_path = Path(explicit)
        if explicit_path.is_file() and _python_has_modules(explicit_path, required_modules):
            return explicit_path

    candidates: list[Path] = []
    venv_dirs = [BACKEND_DIR / "venv", BACKEND_DIR / ".venv", REPO_ROOT / ".venv"]
    rel_bins = (
        [Path("Scripts") / "python.exe", Path("bin") / "python", Path("bin") / "python3"]
        if sys.platform == "win32"
        else [Path("bin") / "python", Path("bin") / "python3", Path("Scripts") / "python.exe"]
    )
    for vdir in venv_dirs:
        for rel in rel_bins:
            candidates.append(vdir / rel)
    candidates.append(Path(sys.executable))
    for cmd_name in ("python3", "python"):
        found = shutil.which(cmd_name)
        if found:
            candidates.append(Path(found))

    seen: set[str] = set()
    checked: list[str] = []
    for cand in candidates:
        key = os.path.abspath(cand)
        if key in seen:
            continue
        seen.add(key)
        checked.append(str(cand))
        if cand.is_file() and _python_has_modules(cand, required_modules):
            return cand

    raise FileNotFoundError(
        f"No Python interpreter found with modules {required_modules}. Checked: {checked}"
    )


def find_cached_chromedriver() -> str | None:
    """Locate cached or system ChromeDriver executable across Windows and Linux."""
    exe_names = ("chromedriver.exe",) if sys.platform == "win32" else ("chromedriver",)
    cache_dir = Path.home() / ".cache" / "selenium" / "chromedriver"
    if cache_dir.exists():
        matches = [
            p
            for name in exe_names
            for p in sorted(cache_dir.rglob(name), reverse=True)
            if p.is_file()
        ]
        if matches:
            return str(matches[0])
    on_path = shutil.which("chromedriver")
    if on_path:
        return on_path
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
        self.api_log_file = None
        self.db_file: Path | None = None
        self.httpd: socketserver.TCPServer | None = None
        self.web_port: int = 0
        self.api_port: int = 8000
        self.driver: webdriver.Chrome | None = None
        self.api_owned = False
        self.backend_py: Path | None = None

    def __enter__(self) -> "LocalWebEnvironment":
        if not WEB_BUILD_DIR.exists():
            raise RuntimeError(f"Flutter Web build folder missing: {WEB_BUILD_DIR}")

        self.backend_py = resolve_backend_python()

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

        class _ReusableThreadingTCPServer(socketserver.ThreadingTCPServer):
            allow_reuse_address = True
            daemon_threads = True

        self.httpd = _ReusableThreadingTCPServer(("127.0.0.1", 0), OfflineFlutterHandler)
        self.web_port = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

        # Start isolated FastAPI backend on port 8000 if available (matches constants.dart web base URL)
        if not is_port_open(8000):
            import json

            self.db_file = self.temp_root / "selenium_test.db"
            storage_dir = self.temp_root / "storage"
            upload_dir = storage_dir / "uploads"
            upload_dir.mkdir(parents=True, exist_ok=True)
            env = os.environ.copy()
            env["ENVIRONMENT"] = "testing"
            env["DATABASE_URL"] = f"sqlite+aiosqlite:///{self.db_file.as_posix()}"
            env["STORAGE_DIR"] = str(storage_dir)
            env["UPLOAD_DIR"] = str(upload_dir)
            # Isolate Selenium test runs from local developer backend/.env SMTP credentials
            for smtp_var in ("SMTP_HOST", "SMTP_USERNAME", "SMTP_USER", "SMTP_PASSWORD", "SMTP_FROM_EMAIL"):
                env[smtp_var] = ""
            env["BACKEND_CORS_ORIGINS"] = json.dumps([
                f"http://127.0.0.1:{self.web_port}",
                f"http://localhost:{self.web_port}",
                "http://localhost:8080",
                "http://127.0.0.1:8080",
            ])
            log_path = self.temp_root / "uvicorn_selenium.log"
            self.api_log_file = open(log_path, "w+", encoding="utf-8")
            self.api_proc = subprocess.Popen(
                [str(self.backend_py), "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", "8000", "--log-level", "warning"],
                cwd=str(BACKEND_DIR),
                env=env,
                stdout=self.api_log_file,
                stderr=subprocess.STDOUT,
            )
            self.api_owned = True
            deadline = time.monotonic() + 25.0
            ready = False
            while time.monotonic() < deadline:
                if self.api_proc.poll() is not None:
                    self.api_log_file.flush()
                    tail = log_path.read_text(encoding="utf-8", errors="replace")[-1200:]
                    raise RuntimeError(
                        f"Selenium backend exited early with code {self.api_proc.returncode}: {tail}"
                    )
                try:
                    with urllib.request.urlopen("http://127.0.0.1:8000/health", timeout=1.5) as r:
                        if r.status == 200:
                            ready = True
                            break
                except Exception:
                    time.sleep(0.25)
            if not ready:
                self.api_log_file.flush()
                tail = log_path.read_text(encoding="utf-8", errors="replace")[-1200:]
                raise RuntimeError(f"Selenium backend failed to become healthy within 25s: {tail}")

        options = Options()
        options.add_argument("--headless=new")
        options.add_argument("--no-sandbox")
        options.add_argument("--disable-gpu")
        options.add_argument("--disable-dev-shm-usage")
        options.add_argument("--window-size=1440,900")
        options.set_capability("goog:loggingPrefs", {"browser": "ALL"})
        if sys.platform != "win32":
            for browser_bin in ("google-chrome", "chromium", "chromium-browser"):
                found_bin = shutil.which(browser_bin)
                if found_bin:
                    options.binary_location = found_bin
                    break
        user_data_dir = self.temp_root / "chrome_profile"
        user_data_dir.mkdir(parents=True, exist_ok=True)
        options.add_argument(f"--user-data-dir={user_data_dir}")

        cd_path = find_cached_chromedriver()
        if cd_path:
            try:
                self.driver = webdriver.Chrome(service=Service(executable_path=cd_path), options=options)
            except Exception:
                self.driver = webdriver.Chrome(options=options)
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
                try:
                    self.api_proc.kill()
                except Exception:
                    pass
        if self.api_log_file:
            try:
                self.api_log_file.close()
            except Exception:
                pass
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


def is_semantic_disabled(driver: webdriver.Chrome, label_substr: str) -> bool:
    """Return True if the matching Flutter semantics button reports disabled or non-interactive state."""
    low = label_substr.lower()
    return bool(
        driver.execute_script(
            """
            const needle = arguments[0];
            const nodes = Array.from(document.querySelectorAll('flt-semantics, [role="button"], button'));
            const scored = [];
            for (const el of nodes) {
                const txt = (el.getAttribute('aria-label') || el.innerText || '').trim();
                if (!txt) continue;
                const tLow = txt.toLowerCase();
                if (!tLow.includes(needle)) continue;
                const r = el.getBoundingClientRect();
                if (r.width <= 0 || r.height <= 0) continue;
                const roleBonus = el.getAttribute('role') === 'button' ? 0 : 1000;
                scored.push({el, score: roleBonus + txt.length});
            }
            scored.sort((a, b) => a.score - b.score);
            if (!scored.length) return false;
            const target = scored[0].el;
            const ariaDisabled = target.getAttribute('aria-disabled');
            return ariaDisabled === 'true' || target.hasAttribute('disabled') || target.getAttribute('role') !== 'button';
            """,
            low,
        )
    )


def upload_file_via_flutter_picker(
    driver: webdriver.Chrome,
    trigger_label: str,
    file_path: Path,
) -> bool:
    """Intercept HTML file input click opened by image_picker_for_web and supply file_path via Selenium send_keys."""
    driver.execute_script(
        """
        if (!window.__origInputClick) {
            window.__origInputClick = HTMLInputElement.prototype.click;
        }
        window.__lastFileInput = null;
        HTMLInputElement.prototype.click = function() {
            if (this && this.type === 'file') {
                window.__lastFileInput = this;
                return;
            }
            return window.__origInputClick.apply(this, arguments);
        };
        """
    )
    try:
        clicked = click_semantic(driver, trigger_label)
        if not clicked:
            return False
        file_el = None
        deadline = time.monotonic() + 4.0
        while time.monotonic() < deadline:
            file_el = driver.execute_script("return window.__lastFileInput;")
            if file_el is None:
                found = driver.find_elements(By.CSS_SELECTOR, "input[type='file']")
                if found:
                    file_el = found[-1]
            if file_el is not None:
                break
            time.sleep(0.15)
        if file_el is None:
            return False
        file_el.send_keys(str(file_path.resolve()))
        time.sleep(0.4)
        return True
    finally:
        driver.execute_script(
            """
            if (window.__origInputClick) {
                HTMLInputElement.prototype.click = window.__origInputClick;
            }
            """
        )
