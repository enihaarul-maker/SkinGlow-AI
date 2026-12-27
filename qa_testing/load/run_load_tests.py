"""Execute all 300 Locust Load Testing cases (LOAD-001 to LOAD-300) against an isolated SkinGlow FastAPI server."""

from __future__ import annotations

import base64
from dataclasses import dataclass
import importlib.util
import json
import math
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
import uuid

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
BACKEND_DIR = REPO_ROOT / "backend"
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))


def _python_has_modules(python_exe: Path, modules: tuple[str, ...]) -> bool:
    """Return True if the given Python interpreter can locate every required module."""
    # Compare absolute paths without .resolve() so Linux venv symlinks are not collapsed to one base binary.
    if os.path.abspath(python_exe) == os.path.abspath(sys.executable):
        return all(importlib.util.find_spec(mod) is not None for mod in modules)
    check = (
        "import importlib.util, sys; "
        "sys.exit(0 if all(importlib.util.find_spec(m) is not None for m in sys.argv[1:]) else 1)"
    )
    res = subprocess.run([os.path.abspath(python_exe), "-c", check, *modules], capture_output=True)
    return res.returncode == 0


def resolve_backend_python(
    required_modules: tuple[str, ...] = ("fastapi", "uvicorn", "cv2", "PIL"),
) -> Path:
    """Resolve a cross-platform Python interpreter with backend dependencies available."""
    explicit = os.environ.get("BACKEND_PYTHON", "").strip()
    if explicit:
        explicit_path = Path(explicit)
        if not explicit_path.is_file():
            raise FileNotFoundError(f"BACKEND_PYTHON interpreter not found: {explicit_path}")
        if not _python_has_modules(explicit_path, required_modules):
            raise RuntimeError(f"BACKEND_PYTHON lacks required modules {required_modules}: {explicit_path}")
        return explicit_path

    candidates: list[Path] = [Path(sys.executable)]
    venv_dirs = [BACKEND_DIR / "venv", BACKEND_DIR / ".venv", REPO_ROOT / ".venv"]
    rel_bins = (
        [Path("Scripts") / "python.exe", Path("bin") / "python", Path("bin") / "python3"]
        if sys.platform == "win32"
        else [Path("bin") / "python", Path("bin") / "python3", Path("Scripts") / "python.exe"]
    )
    for venv_dir in venv_dirs:
        for rel in rel_bins:
            candidates.append(venv_dir / rel)
    for cmd_name in ("python3", "python"):
        found = shutil.which(cmd_name)
        if found:
            candidates.append(Path(found))

    seen: set[str] = set()
    checked: list[str] = []
    for cand in candidates:
        key = str(cand)
        if key in seen:
            continue
        seen.add(key)
        checked.append(key)
        if cand.is_file() and _python_has_modules(cand, required_modules):
            return cand

    raise FileNotFoundError(
        f"No Python interpreter found with modules {required_modules}. Checked: {checked}"
    )


def resolve_locust_command() -> list[str]:
    """Resolve a cross-platform Locust CLI command without hardcoding Windows Paths."""
    if importlib.util.find_spec("locust") is not None:
        return [sys.executable, "-m", "locust"]

    exe_name = "locust.exe" if sys.platform == "win32" else "locust"
    sibling = Path(sys.executable).parent / exe_name
    if sibling.is_file():
        return [str(sibling)]

    on_path = shutil.which("locust")
    if on_path:
        return [on_path]

    raise FileNotFoundError("Locust executable/module not found in active Python environment or PATH.")

import gevent
from gevent.event import Event
from locust import HttpUser, constant, task
from locust.env import Environment

from qa_testing.common.catalog_load import build_load_cases
from qa_testing.common.xlsx_reporter import TestCaseRecord, summarize_xlsx_report, write_xlsx_report

REPORT_PATH = REPO_ROOT / "qa_testing" / "reports" / "SkinGlow_Load_Testing_Report.xlsx"


def _load_synthetic_image_cache(python_exe: Path | None = None) -> dict[str, bytes]:
    """Build deterministic fixture images cleanly without hardcoding Windows venv paths."""
    if python_exe is None:
        python_exe = resolve_backend_python(("cv2", "numpy", "PIL"))
    script = (
        "import base64, json, sys; sys.path.insert(0, '.'); "
        "from qa_testing.common.synthetic_fixtures import make_synthetic_face_bytes as f; "
        "imgs = {"
        "'face_300': f(300,300,0.60),"
        "'face_512': f(512,512,0.60),"
        "'face_landscape_800x600': f(800,600,0.60),"
        "'face_png_600x800': f(600,800,0.45,img_format='PNG'),"
        "'face_closeup_640': f(640,640,0.85),"
        "'small_face_reject': f(720,720,0.12),"
        "'blurry_reject': f(480,480,0.60,blur=True),"
        "'dark_reject': f(480,480,0.60,dark=True),"
        "'bright_reject': f(480,480,0.60,bright=True),"
        "'nonface_reject': f(400,400,checkerboard=True),"
        "'upload_validate_512': f(512,512,0.60)"
        "}; "
        "print(json.dumps({k: base64.b64encode(v).decode() for k,v in imgs.items()}))"
    )
    raw = subprocess.check_output([str(python_exe), "-c", script], cwd=str(REPO_ROOT), text=True)
    decoded = json.loads(raw)
    return {k: base64.b64decode(v) for k, v in decoded.items()}


_IMG_CACHE: dict[str, bytes] = {}


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _wait_for_server(base_url: str, timeout_s: float = 20.0) -> None:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(f"{base_url}/health", timeout=1.5) as resp:
                if resp.status == 200:
                    return
        except Exception:
            time.sleep(0.25)
    raise RuntimeError(f"Ephemeral FastAPI backend failed to start at {base_url}")


def _safe_json(resp: Any) -> dict[str, Any]:
    """Safely parse JSON response bodies without raising on non-JSON payloads."""
    try:
        data = resp.json()
        return data if isinstance(data, dict) else {}
    except (ValueError, TypeError):
        return {}


def _aggregate_stats(env: Environment, case_id: str) -> tuple[int, int, float, float, float]:
    reqs = 0
    fails = 0
    total_time = 0.0
    max_p95 = 0.0
    total_rps = 0.0
    for (_, _), entry in env.stats.entries.items():
        if entry.name == case_id:
            reqs += entry.num_requests
            fails += entry.num_failures
            total_time += entry.total_response_time
            max_p95 = max(max_p95, float(entry.get_response_time_percentile(0.95) or 0.0))
            total_rps += float(entry.current_rps or 0.0)
    avg_ms = (total_time / reqs) if reqs > 0 else 0.0
    return reqs, fails, avg_ms, max_p95, total_rps


_HEAVY_OP_KEYS = frozenset({
    "register_unique",
    "auth_login",
    "login_bcrypt",
    "auth_token",
    "change_pw_rotate",
    "wrong_pw_login",
})
_HEAVY_JOURNEYS = frozenset({"auth_lifecycle", "scan_e2e"})
_JOURNEY_REQS_PER_ITER = {
    "read_heavy": 5,
    "auth_lifecycle": 5,
    "history_drill": 3,
    "scan_e2e": 4,
    "multi_client": 2,
}


@dataclass
class CaseExecutionPlan:
    user_count: int
    spawn_rate: int
    use_sync_barrier: bool
    min_samples: int
    reqs_per_iter: int
    reps_per_user: int
    planned_iterations: int
    planned_requests: int
    case_timeout_s: float


def resolve_case_execution_plan(case: TestCaseRecord) -> CaseExecutionPlan:
    """Compute isolated per-case concurrency, spawn rate, arrival mode, and p95 sample budget."""
    meta = case.extra
    user_count = max(1, int(meta.get("users", 1)))
    spawn_raw = int(meta.get("spawn_rate", user_count))
    spawn_rate = max(1, min(user_count, spawn_raw))
    use_sync_barrier = user_count > 1 and spawn_rate >= user_count

    mode = meta.get("mode")
    reqs_per_iter = _JOURNEY_REQS_PER_ITER.get(meta.get("journey", ""), 1) if mode == "locust_journey" else 1
    is_heavy = (
        (mode == "locust_op" and meta.get("op") in _HEAVY_OP_KEYS)
        or (mode == "locust_journey" and meta.get("journey") in _HEAVY_JOURNEYS)
        or (
            mode == "locust_image"
            and int(meta.get("expect_status", 200)) == 200
            and meta.get("image_key") != "upload_validate_512"
        )
    )
    default_min = os.environ.get("LOAD_HEAVY_MIN_SAMPLES", "10") if is_heavy else os.environ.get("LOAD_MIN_SAMPLES", "20")
    min_samples = max(1, int(default_min))
    target_iters = max(user_count, math.ceil(min_samples / max(1, reqs_per_iter)))
    reps_per_user = max(1, math.ceil(target_iters / user_count))
    planned_iterations = user_count * reps_per_user
    planned_requests = planned_iterations * reqs_per_iter
    spawn_seconds = (user_count / spawn_rate) if spawn_rate > 0 else 0.0
    case_timeout_s = max(float(os.environ.get("LOAD_CASE_TIMEOUT_S", "120.0")), spawn_seconds + 30.0)
    return CaseExecutionPlan(
        user_count=user_count,
        spawn_rate=spawn_rate,
        use_sync_barrier=use_sync_barrier,
        min_samples=min_samples,
        reqs_per_iter=reqs_per_iter,
        reps_per_user=reps_per_user,
        planned_iterations=planned_iterations,
        planned_requests=planned_requests,
        case_timeout_s=case_timeout_s,
    )


def _seed_worker_pool(base_url: str, pool_size: int, password: str) -> list[dict]:
    """Provision distinct authenticated synthetic users + profiles + seeded scans."""
    import requests

    pool: list[dict] = []
    sess = requests.Session()
    for i in range(pool_size):
        email = f"pool.{i}.{uuid.uuid4().hex[:8]}@example.com"
        reg = sess.post(f"{base_url}/api/v1/auth/register", json={"email": email, "password": password, "full_name": f"Pool User {i}"})
        if reg.status_code != 201:
            raise RuntimeError(f"Failed seeding worker user {i} register: HTTP {reg.status_code} {reg.text[:160]}")
        lg = sess.post(f"{base_url}/api/v1/auth/login", json={"email": email, "password": password})
        if lg.status_code != 200:
            raise RuntimeError(f"Failed seeding worker user {i} login: HTTP {lg.status_code} {lg.text[:160]}")
        tok = lg.json()
        hdr = {"Authorization": f"Bearer {tok['access_token']}"}
        prof = sess.post(
            f"{base_url}/api/v1/profile",
            headers=hdr,
            json={"age": 25, "gender": "Female", "height_cm": 165.0, "weight_kg": 56.0, "skin_type": "Combination", "allergies": "None"},
        )
        if prof.status_code != 201:
            raise RuntimeError(f"Failed seeding worker user {i} profile: HTTP {prof.status_code} {prof.text[:160]}")
        sc = sess.post(
            f"{base_url}/api/v1/analysis/scan",
            headers=hdr,
            files={"file": ("seed.jpg", _IMG_CACHE["face_300"], "image/jpeg")},
        )
        scan_id = sc.json().get("id") if sc.status_code == 200 else None
        if not scan_id:
            raise RuntimeError(f"Failed seeding worker user {i} scan: HTTP {sc.status_code} {sc.text[:160]}")
        pool.append({
            "email": email,
            "password": password,
            "access": tok["access_token"],
            "refresh": tok["refresh_token"],
            "scan_id": scan_id,
        })
    return pool


def _run_case_isolated(
    base_url: str,
    case: TestCaseRecord,
    seed_pool: list[dict],
) -> tuple[CaseExecutionPlan, tuple[int, int, float, float, float]]:
    """Run a single TestCaseRecord in an isolated Locust Environment at its exact user concurrency."""
    plan = resolve_case_execution_plan(case)
    user_count = plan.user_count
    if len(seed_pool) < user_count:
        raise RuntimeError(f"Seed pool size {len(seed_pool)} < required users {user_count} for {case.id}")

    slot_creds: dict[int, dict] = {i: dict(seed_pool[i]) for i in range(user_count)}
    slot_iter = iter(range(user_count))
    all_spawned = Event()
    all_done = Event()
    spawned_count = 0
    completed_users = 0

    class IsolatedCaseUser(HttpUser):
        host = base_url
        wait_time = constant(0)

        def on_start(self) -> None:
            nonlocal spawned_count
            from requests.adapters import HTTPAdapter

            adapter = HTTPAdapter(pool_connections=64, pool_maxsize=64)
            self.client.mount("http://", adapter)
            self.client.mount("https://", adapter)
            slot_idx = next(slot_iter, None)
            if slot_idx is None:
                self._slot_idx = None
                self._reps_remaining = 0
                return
            self._slot_idx = slot_idx
            cred = slot_creds[slot_idx]
            self.email = cred["email"]
            self.password = cred["password"]
            self.access = cred["access"]
            self.refresh = cred["refresh"]
            self.scan_id = cred["scan_id"]
            self._reps_remaining = plan.reps_per_user
            spawned_count += 1
            if spawned_count >= user_count:
                all_spawned.set()

        @property
        def _hdr(self) -> dict[str, str]:
            return {"Authorization": f"Bearer {self.access}"} if self.access else {}

        def _sync_slot_creds(self) -> None:
            if self._slot_idx is not None:
                slot_creds[self._slot_idx] = {
                    "email": self.email,
                    "password": self.password,
                    "access": self.access,
                    "refresh": self.refresh,
                    "scan_id": self.scan_id,
                }

        def _exec_op(self, c: TestCaseRecord) -> None:
            meta = c.extra
            mode = meta.get("mode")
            cid = c.id
            exp = int(meta.get("expect_status", 200))

            if mode == "locust_op":
                op = meta["op"]
                if op in ("health", "recovery_probe"):
                    with self.client.get("/health", catch_response=True, name=cid) as r:
                        if r.status_code == exp and _safe_json(r).get("database") == "healthy":
                            r.success()
                        else:
                            r.failure(f"Expected {exp} healthy DB, got HTTP {r.status_code}")
                elif op == "quality_criteria":
                    with self.client.get("/api/v1/analysis/quality-criteria", catch_response=True, name=cid) as r:
                        if r.status_code == exp and "allowed_formats" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"Expected {exp}, got {r.status_code}")
                elif op == "auth_me":
                    with self.client.get("/api/v1/auth/me", headers=self._hdr, catch_response=True, name=cid) as r:
                        if r.status_code == exp:
                            r.success()
                        else:
                            r.failure(f"Expected {exp}, got {r.status_code}")
                elif op == "profile_get":
                    with self.client.get("/api/v1/profile/me", headers=self._hdr, catch_response=True, name=cid) as r:
                        if r.status_code == exp:
                            r.success()
                        else:
                            r.failure(f"Expected {exp}, got {r.status_code}")
                elif op == "profile_put":
                    with self.client.put("/api/v1/profile/me", headers=self._hdr, json={"skin_type": "Oily"}, catch_response=True, name=cid) as r:
                        if r.status_code == exp and _safe_json(r).get("skin_type") == "Oily":
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with skin_type=Oily, got {r.status_code}")
                elif op in ("auth_login", "login_bcrypt"):
                    with self.client.post("/api/v1/auth/login", json={"email": self.email, "password": self.password}, catch_response=True, name=cid) as r:
                        if r.status_code == exp and "access_token" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with token, got {r.status_code}")
                elif op == "auth_token":
                    with self.client.post("/api/v1/auth/token", data={"username": self.email, "password": self.password}, catch_response=True, name=cid) as r:
                        if r.status_code == exp and "access_token" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with token, got {r.status_code}")
                elif op in ("auth_refresh", "refresh_rotate"):
                    with self.client.post("/api/v1/auth/refresh", json={"refresh_token": self.refresh}, catch_response=True, name=cid) as r:
                        b = _safe_json(r)
                        if r.status_code == exp and "access_token" in b and "refresh_token" in b:
                            self.access = b["access_token"]
                            self.refresh = b["refresh_token"]
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with rotated tokens, got {r.status_code}")
                elif op == "analysis_latest":
                    with self.client.get("/api/v1/analysis/latest", headers=self._hdr, catch_response=True, name=cid) as r:
                        if r.status_code == exp and "id" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} analysis payload, got {r.status_code}")
                elif op == "analysis_history":
                    with self.client.get("/api/v1/analysis/history?offset=0&limit=10", headers=self._hdr, catch_response=True, name=cid) as r:
                        if r.status_code == exp and isinstance(_safe_json(r).get("items"), list):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} history payload, got {r.status_code}")
                elif op == "scan_detail":
                    target_id = self.scan_id or "missing-seeded-scan-id"
                    with self.client.get(f"/api/v1/analysis/{target_id}", headers=self._hdr, catch_response=True, name=cid) as r:
                        if self.scan_id and r.status_code == exp and _safe_json(r).get("id") == self.scan_id:
                            r.success()
                        else:
                            r.failure(f"Expected {exp} for scan_id={self.scan_id}, got {r.status_code}")
                elif op == "image_stream":
                    target_id = self.scan_id or "missing-seeded-scan-id"
                    with self.client.get(f"/api/v1/analysis/{target_id}/image", headers=self._hdr, catch_response=True, name=cid) as r:
                        ct = r.headers.get("content-type", "")
                        if self.scan_id and r.status_code == exp and len(r.content) > 0 and ct.startswith("image/"):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} image bytes for scan_id={self.scan_id}, got {r.status_code}")
                elif op == "register_unique":
                    with self.client.post(
                        "/api/v1/auth/register",
                        json={"email": f"u.{uuid.uuid4().hex[:10]}@example.com", "password": self.password, "full_name": "Load Unique"},
                        catch_response=True,
                        name=cid,
                    ) as r:
                        if r.status_code == exp and "id" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"Expected {exp}, got {r.status_code}")
                elif op == "change_pw_rotate":
                    next_pw = f"LoadRot_{uuid.uuid4().hex[:8]}!"
                    with self.client.post(
                        "/api/v1/auth/change-password",
                        headers=self._hdr,
                        json={"current_password": self.password, "new_password": next_pw},
                        catch_response=True,
                        name=cid,
                    ) as r:
                        b = _safe_json(r)
                        if r.status_code == exp and "access_token" in b and "refresh_token" in b:
                            self.password = next_pw
                            self.access = b["access_token"]
                            self.refresh = b["refresh_token"]
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with rotated tokens, got {r.status_code}")
                elif op == "profile_boundary":
                    text_val = ("IngredientX, " * 80)[: meta["allergies_len"]]
                    with self.client.put(
                        "/api/v1/profile/me",
                        headers=self._hdr,
                        json={"allergies": text_val},
                        catch_response=True,
                        name=cid,
                    ) as r:
                        persisted = _safe_json(r).get("allergies") if r.status_code == 200 else None
                        if r.status_code == exp and persisted is not None and len(persisted) == len(text_val.strip()):
                            r.success()
                        else:
                            r.failure(f"Expected {exp} with len={len(text_val.strip())}, got {r.status_code}")
                elif op == "cors_preflight":
                    with self.client.options(
                        "/api/v1/auth/login",
                        headers={
                            "Origin": meta["origin"],
                            "Access-Control-Request-Method": "POST",
                            "Access-Control-Request-Headers": "content-type",
                        },
                        catch_response=True,
                        name=cid,
                    ) as r:
                        if r.status_code == exp and "access-control-allow-origin" in {k.lower() for k in r.headers.keys()}:
                            r.success()
                        else:
                            r.failure(f"Expected {exp} CORS preflight, got {r.status_code}")
                elif op in ("bad_jwt_me", "bad_email_register", "wrong_pw_login", "bad_scan_id", "bad_mime_scan", "empty_body_login"):
                    if op == "bad_jwt_me":
                        cm = self.client.get("/api/v1/auth/me", headers={"Authorization": "Bearer invalid.jwt.token"}, catch_response=True, name=cid)
                    elif op == "bad_email_register":
                        cm = self.client.post("/api/v1/auth/register", json={"email": "not-an-email", "password": "Password123!", "full_name": "Bad"}, catch_response=True, name=cid)
                    elif op == "wrong_pw_login":
                        cm = self.client.post("/api/v1/auth/login", json={"email": self.email, "password": "WrongPassword999!"}, catch_response=True, name=cid)
                    elif op == "bad_scan_id":
                        cm = self.client.get(f"/api/v1/analysis/{uuid.uuid4()}", headers=self._hdr, catch_response=True, name=cid)
                    elif op == "bad_mime_scan":
                        cm = self.client.post("/api/v1/analysis/scan", headers=self._hdr, files={"file": ("note.txt", b"hello", "text/plain")}, catch_response=True, name=cid)
                    else:
                        cm = self.client.post("/api/v1/auth/login", json={}, catch_response=True, name=cid)
                    with cm as r:
                        if r.status_code == exp:
                            r.success()
                        else:
                            r.failure(f"Expected {exp}, got {r.status_code}")

            elif mode == "locust_journey":
                j = meta["journey"]
                if j == "read_heavy":
                    for ep in ("/health", "/api/v1/auth/me", "/api/v1/profile/me", "/api/v1/analysis/latest", "/api/v1/analysis/history?offset=0&limit=10"):
                        hdrs = {} if ep == "/health" else self._hdr
                        with self.client.get(ep, headers=hdrs, catch_response=True, name=cid) as r:
                            if r.status_code == 200:
                                r.success()
                            else:
                                r.failure(f"{ep} HTTP {r.status_code}")
                elif j == "auth_lifecycle":
                    em = f"jrn.{uuid.uuid4().hex[:10]}@example.com"
                    with self.client.post("/api/v1/auth/register", json={"email": em, "password": self.password, "full_name": "Journey User"}, catch_response=True, name=cid) as reg_r:
                        if reg_r.status_code == 201:
                            reg_r.success()
                        else:
                            reg_r.failure(f"register HTTP {reg_r.status_code}")
                    with self.client.post("/api/v1/auth/login", json={"email": em, "password": self.password}, catch_response=True, name=cid) as lg:
                        lg_body = _safe_json(lg)
                        if lg.status_code == 200 and "access_token" in lg_body and "refresh_token" in lg_body:
                            lg.success()
                            tk = lg_body
                        else:
                            lg.failure(f"login HTTP {lg.status_code}")
                            tk = None
                    if tk:
                        hdr = {"Authorization": f"Bearer {tk['access_token']}"}
                        with self.client.get("/api/v1/auth/me", headers=hdr, catch_response=True, name=cid) as me_r:
                            if me_r.status_code == 200:
                                me_r.success()
                            else:
                                me_r.failure(f"me HTTP {me_r.status_code}")
                        with self.client.post("/api/v1/auth/refresh", json={"refresh_token": tk["refresh_token"]}, catch_response=True, name=cid) as rf:
                            rf_body = _safe_json(rf)
                            if rf.status_code == 200 and "access_token" in rf_body and "refresh_token" in rf_body:
                                rf.success()
                                tk2 = rf_body
                            else:
                                rf.failure(f"refresh HTTP {rf.status_code}")
                                tk2 = None
                        if tk2:
                            with self.client.post(
                                "/api/v1/auth/logout",
                                headers={"Authorization": f"Bearer {tk2['access_token']}"},
                                json={"refresh_token": tk2["refresh_token"]},
                                catch_response=True,
                                name=cid,
                            ) as lo:
                                if lo.status_code == 200:
                                    lo.success()
                                else:
                                    lo.failure(f"logout HTTP {lo.status_code}")
                elif j == "history_drill":
                    with self.client.get("/api/v1/analysis/history?offset=0&limit=5", headers=self._hdr, catch_response=True, name=cid) as r:
                        if r.status_code == 200 and isinstance(_safe_json(r).get("items"), list):
                            r.success()
                        else:
                            r.failure(f"history HTTP {r.status_code}")
                    target_id = self.scan_id or "missing-seeded-scan-id"
                    with self.client.get(f"/api/v1/analysis/{target_id}", headers=self._hdr, catch_response=True, name=cid) as r:
                        if self.scan_id and r.status_code == 200 and _safe_json(r).get("id") == self.scan_id:
                            r.success()
                        else:
                            r.failure(f"detail HTTP {r.status_code}")
                    with self.client.get(f"/api/v1/analysis/{target_id}/image", headers=self._hdr, catch_response=True, name=cid) as r:
                        ct = r.headers.get("content-type", "")
                        if self.scan_id and r.status_code == 200 and len(r.content) > 0 and ct.startswith("image/"):
                            r.success()
                        else:
                            r.failure(f"image HTTP {r.status_code} (ct={ct})")
                elif j == "scan_e2e":
                    with self.client.get("/api/v1/analysis/quality-criteria", catch_response=True, name=cid) as r:
                        if r.status_code == 200 and "allowed_formats" in _safe_json(r):
                            r.success()
                        else:
                            r.failure(f"criteria HTTP {r.status_code}")
                    created_scan_id = None
                    with self.client.post("/api/v1/analysis/scan", headers=self._hdr, files={"file": ("e2e.jpg", _IMG_CACHE["face_300"], "image/jpeg")}, catch_response=True, name=cid) as r:
                        scan_body = _safe_json(r)
                        if r.status_code == 200 and scan_body.get("id") and scan_body.get("overall_score") is not None:
                            created_scan_id = scan_body.get("id")
                            r.success()
                        else:
                            r.failure(f"scan HTTP {r.status_code}")
                    with self.client.get("/api/v1/analysis/latest", headers=self._hdr, catch_response=True, name=cid) as r:
                        latest_body = _safe_json(r)
                        if r.status_code == 200 and latest_body.get("id") and (created_scan_id is None or latest_body.get("id") == created_scan_id):
                            r.success()
                        else:
                            r.failure(f"latest HTTP {r.status_code}")
                    with self.client.get("/api/v1/analysis/history?offset=0&limit=10", headers=self._hdr, catch_response=True, name=cid) as r:
                        hist_body = _safe_json(r)
                        if r.status_code == 200 and isinstance(hist_body.get("items"), list) and int(hist_body.get("total", 0)) >= 1:
                            r.success()
                        else:
                            r.failure(f"history HTTP {r.status_code}")
                else:  # multi_client
                    with self.client.options("/api/v1/analysis/history", headers={"Origin": "http://localhost:8080", "Access-Control-Request-Method": "GET"}, catch_response=True, name=cid) as r:
                        if r.status_code == 200:
                            r.success()
                        else:
                            r.failure(f"OPTIONS HTTP {r.status_code}")
                    with self.client.get("/api/v1/analysis/history", headers={"Authorization": f"Bearer {self.access}", "User-Agent": "SkinGlow-Android-Dev/1.0"}, catch_response=True, name=cid) as r:
                        if r.status_code == 200 and isinstance(_safe_json(r).get("items"), list):
                            r.success()
                        else:
                            r.failure(f"history HTTP {r.status_code}")

            elif mode == "locust_image":
                img_key = meta["image_key"]
                is_upload_only = img_key == "upload_validate_512"
                endpoint = "/api/v1/analysis/upload" if is_upload_only else "/api/v1/analysis/scan"
                ext = "png" if "png" in img_key else "jpg"
                mime = "image/png" if ext == "png" else "image/jpeg"
                payload = _IMG_CACHE[img_key]
                with self.client.post(
                    endpoint,
                    headers=self._hdr,
                    files={"file": (f"{img_key}.{ext}", payload, mime)},
                    catch_response=True,
                    name=cid,
                ) as r:
                    body = _safe_json(r)
                    if r.status_code != exp:
                        r.failure(f"Expected {exp}, got {r.status_code} ({r.text[:100]})")
                    elif exp == 200 and is_upload_only:
                        if body.get("status") == "success" and body.get("image_id") and isinstance(body.get("quality_report"), dict):
                            r.success()
                        else:
                            r.failure(f"Upload response missing expected fields: {list(body.keys())}")
                    elif exp == 200:
                        if body.get("id") and body.get("overall_score") is not None and body.get("quality_status") == "PASSED":
                            r.success()
                        else:
                            r.failure(f"Scan response missing expected fields: {list(body.keys())}")
                    else:
                        detail = body.get("detail")
                        if isinstance(detail, dict) and detail.get("error_code"):
                            r.success()
                        else:
                            r.failure(f"Rejection missing detail.error_code: {body}")

            elif mode == "locust_history_page":
                off = meta["offset"]
                lim = meta["limit"]
                with self.client.get(f"/api/v1/analysis/history?offset={off}&limit={lim}", headers=self._hdr, catch_response=True, name=cid) as r:
                    body = _safe_json(r) if r.status_code == 200 else {}
                    if r.status_code == 200 and len(body.get("items", [])) <= lim and "total" in body:
                        r.success()
                    else:
                        r.failure(f"HTTP {r.status_code}")

        @task
        def run_case_task(self) -> None:
            nonlocal completed_users
            if plan.use_sync_barrier:
                spawn_wait_s = max(10.0, (user_count / float(plan.spawn_rate)) + 10.0)
                if not all_spawned.wait(timeout=spawn_wait_s):
                    all_spawned.set()
            if self._reps_remaining <= 0:
                gevent.sleep(0.05)
                return
            try:
                self._exec_op(case)
            finally:
                self._reps_remaining -= 1
                self._sync_slot_creds()
                if self._reps_remaining <= 0:
                    completed_users += 1
                    if completed_users >= user_count:
                        all_done.set()

    env = Environment(user_classes=[IsolatedCaseUser])
    runner = env.create_local_runner()
    try:
        runner.start(user_count=user_count, spawn_rate=plan.spawn_rate)
        all_done.wait(timeout=plan.case_timeout_s)
    finally:
        try:
            runner.quit()
        finally:
            for i in range(user_count):
                seed_pool[i] = dict(slot_creds[i])

    return plan, _aggregate_stats(env, case.id)


def execute_all_load_cases() -> list[TestCaseRecord]:
    global _IMG_CACHE
    backend_py = resolve_backend_python(("fastapi", "uvicorn", "cv2", "PIL"))
    locust_cmd = resolve_locust_command()
    print(f"[LOAD] Using backend Python: {backend_py}", flush=True)
    print(f"[LOAD] Using Locust command: {' '.join(locust_cmd)}", flush=True)
    _IMG_CACHE = _load_synthetic_image_cache(backend_py)
    cases = build_load_cases()

    temp_root = Path(tempfile.mkdtemp(prefix="skinglow_load_env_"))
    db_file = temp_root / "load_test.db"
    storage_dir = temp_root / "storage"
    upload_dir = storage_dir / "uploads"
    upload_dir.mkdir(parents=True, exist_ok=True)
    port = _find_free_port()
    base_url = f"http://127.0.0.1:{port}"

    env_vars = os.environ.copy()
    env_vars["ENVIRONMENT"] = "testing"
    env_vars["DATABASE_URL"] = f"sqlite+aiosqlite:///{db_file.as_posix()}"
    env_vars["STORAGE_DIR"] = str(storage_dir)
    env_vars["UPLOAD_DIR"] = str(upload_dir)
    for smtp_var in ("SMTP_HOST", "SMTP_USERNAME", "SMTP_USER", "SMTP_PASSWORD", "SMTP_FROM_EMAIL"):
        env_vars[smtp_var] = ""

    server_log_file = open(temp_root / "uvicorn_server.log", "w+", encoding="utf-8")
    server_cmd = [
        str(backend_py),
        "-m",
        "uvicorn",
        "app.main:app",
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--log-level",
        "warning",
        "--no-access-log",
    ]
    if _python_has_modules(backend_py, ("httptools",)):
        server_cmd.extend(["--http", "httptools"])
    server_proc = subprocess.Popen(
        server_cmd,
        cwd=str(BACKEND_DIR),
        env=env_vars,
        stdout=server_log_file,
        stderr=subprocess.STDOUT,
        text=True,
    )

    try:
        _wait_for_server(base_url, timeout_s=25.0)
        print(f"[LOAD] Isolated FastAPI server ready at {base_url}", flush=True)

        # 1. Verify official Locust CLI headless run against qa_testing/load/locustfile.py
        cli_fixtures = temp_root / "cli_fixtures"
        cli_fixtures.mkdir(parents=True, exist_ok=True)
        (cli_fixtures / "face.jpg").write_bytes(_IMG_CACHE["face_300"])
        (cli_fixtures / "checker.jpg").write_bytes(_IMG_CACHE["nonface_reject"])
        cli_env = os.environ.copy()
        cli_env["SKINGLOW_LOCUST_FIXTURES_DIR"] = str(cli_fixtures)

        cli_csv = temp_root / "cli_stats"
        cli_res = subprocess.run(
            [
                *locust_cmd,
                "-f",
                str(REPO_ROOT / "qa_testing" / "load" / "locustfile.py"),
                "--headless",
                "--host",
                base_url,
                "-u",
                "8",
                "-r",
                "4",
                "-t",
                "5s",
                "--only-summary",
                "--csv",
                str(cli_csv),
            ],
            cwd=str(REPO_ROOT),
            env=cli_env,
            capture_output=True,
            text=True,
            timeout=30,
        )
        print(f"[LOAD] Locust CLI headless baseline exit={cli_res.returncode}", flush=True)
        if cli_res.stdout:
            print(cli_res.stdout.strip().splitlines()[-12:], flush=True)
        if cli_res.returncode != 0:
            raise RuntimeError(
                f"Locust CLI headless baseline failed with exit={cli_res.returncode}: "
                f"{(cli_res.stderr or cli_res.stdout)[-500:]}"
            )

        # Now patch sockets via gevent cleanly for programmatic Locust Environment concurrency
        from gevent import monkey
        monkey.patch_socket()
        monkey.patch_select()

        # 2. Seed max_users distinct workers (supporting up to 25 concurrent users without sharing credentials)
        max_users = max(int(c.extra.get("users", 1)) for c in cases)
        seed_pool = _seed_worker_pool(base_url, max_users, "LocustPass123!")
        print(f"[LOAD] Seeded {len(seed_pool)} isolated worker users cleanly", flush=True)

        # 3. Execute every LOAD case in its own isolated Locust Environment at its exact users & spawn_rate
        for idx, c in enumerate(cases, start=1):
            plan, (reqs, fails, avg_ms, p95_ms, rps) = _run_case_isolated(base_url, c, seed_pool)
            sla_ms = float(c.extra.get("sla_ms", 1000))
            if idx % 25 == 0 or plan.user_count >= 15:
                print(
                    f"[LOAD] {c.id} u={plan.user_count} r={plan.spawn_rate}/s "
                    f"reqs={reqs} fails={fails} avg={avg_ms:.1f}ms p95={p95_ms:.1f}ms (SLA<={sla_ms:.0f}ms)",
                    flush=True,
                )
            if reqs == 0:
                c.status = "BLOCKED"
                c.actual_result = f"Zero Locust samples recorded (users={plan.user_count}, spawn_rate={plan.spawn_rate}/s)."
            elif fails > 0:
                c.status = "FAILED"
                c.actual_result = (
                    f"users={plan.user_count}, spawn_rate={plan.spawn_rate}/s, reqs={reqs}, "
                    f"failures={fails}, avg={avg_ms:.1f}ms, p95={p95_ms:.1f}ms (SLA<={sla_ms:.0f}ms)"
                )
            elif reqs < plan.planned_requests:
                c.status = "FAILED"
                c.actual_result = (
                    f"Incomplete sample count: reqs={reqs} < planned={plan.planned_requests}, "
                    f"users={plan.user_count}, spawn_rate={plan.spawn_rate}/s, fails={fails}, p95={p95_ms:.1f}ms"
                )
            elif p95_ms > sla_ms:
                c.status = "FAILED"
                c.actual_result = (
                    f"p95 {p95_ms:.1f}ms exceeded SLA {sla_ms:.0f}ms "
                    f"(users={plan.user_count}, spawn_rate={plan.spawn_rate}/s, reqs={reqs}, avg={avg_ms:.1f}ms, rps={rps:.1f})"
                )
            else:
                c.status = "PASSED"
                c.actual_result = (
                    f"users={plan.user_count}, spawn_rate={plan.spawn_rate}/s, reqs={reqs}, "
                    f"fails=0, avg={avg_ms:.1f}ms, p95={p95_ms:.1f}ms (<= {sla_ms:.0f}ms)"
                )

    finally:
        server_proc.terminate()
        try:
            server_proc.wait(timeout=5)
        except Exception:
            server_proc.kill()
        server_log_file.close()
        shutil.rmtree(temp_root, ignore_errors=True)

    notes = (
        f"Executed Locust CLI baseline plus isolated per-case Locust Environment workloads across all 300 LOAD cases "
        f"(1 to {max_users} concurrent users per scenario with dedicated non-overlapping worker credentials and seeded scan IDs) "
        f"against an ephemeral local FastAPI + isolated SQLite instance (0 interference with skinglow_dev.db). "
        f"Exact per-case avg/p95 latency and failure counts are reported directly from Locust stats."
    )
    write_xlsx_report(
        REPORT_PATH,
        "Load Testing Report (Locust)",
        "300 Locust load, concurrency, image pipeline throughput, pagination, auth-rotation & error-flood cases (LOAD-001 to LOAD-300).",
        notes,
        cases,
    )
    return cases


if __name__ == "__main__":
    results = execute_all_load_cases()
    print(summarize_xlsx_report(REPORT_PATH), flush=True)
    if any(c.status in ("FAILED", "BLOCKED") for c in results):
        raise SystemExit(1)
