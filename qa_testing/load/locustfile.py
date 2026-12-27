"""Locust load-test definition for SkinGlow AI FastAPI endpoints."""

from __future__ import annotations

import os
from pathlib import Path
import sys
import uuid

from locust import HttpUser, between, task

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))


def _load_cli_fixtures() -> tuple[bytes, bytes]:
    fixtures_dir = os.environ.get("SKINGLOW_LOCUST_FIXTURES_DIR", "").strip()
    if fixtures_dir:
        base = Path(fixtures_dir)
        face_path = base / "face.jpg"
        checker_path = base / "checker.jpg"
        if face_path.exists() and checker_path.exists():
            return face_path.read_bytes(), checker_path.read_bytes()

    from qa_testing.common.synthetic_fixtures import make_synthetic_face_bytes

    return (
        make_synthetic_face_bytes(400, 400, face_scale=0.60, img_format="JPEG"),
        make_synthetic_face_bytes(320, 320, checkerboard=True, img_format="JPEG"),
    )


_VALID_FACE_BYTES, _CHECKER_BYTES = _load_cli_fixtures()


class SkinGlowApiUser(HttpUser):
    """Simulates realistic mixed API usage against an isolated SkinGlow FastAPI server."""

    wait_time = between(0.05, 0.20)

    def on_start(self) -> None:
        self.email = f"locust.{uuid.uuid4().hex[:10]}@example.com"
        self.password = "LocustPass123!"
        self.access_token = ""
        self.refresh_token = ""
        self.latest_scan_id = None

        self.client.post(
            "/api/v1/auth/register",
            json={"email": self.email, "password": self.password, "full_name": "Locust Studio User"},
            name="/api/v1/auth/register",
        )
        login_res = self.client.post(
            "/api/v1/auth/login",
            json={"email": self.email, "password": self.password},
            name="/api/v1/auth/login",
        )
        if login_res.status_code == 200:
            data = login_res.json()
            self.access_token = data["access_token"]
            self.refresh_token = data["refresh_token"]
            self.client.post(
                "/api/v1/profile",
                headers=self._auth_headers,
                json={
                    "age": 26,
                    "gender": "Female",
                    "height_cm": 166.0,
                    "weight_kg": 58.0,
                    "skin_type": "Combination",
                    "allergies": "Fragrance",
                },
                name="/api/v1/profile [setup]",
            )

    @property
    def _auth_headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {self.access_token}"} if self.access_token else {}

    @task(4)
    def get_health(self) -> None:
        self.client.get("/health", name="/health")

    @task(3)
    def get_quality_criteria(self) -> None:
        self.client.get("/api/v1/analysis/quality-criteria", name="/api/v1/analysis/quality-criteria")

    @task(4)
    def get_me_and_profile(self) -> None:
        if not self.access_token:
            return
        self.client.get("/api/v1/auth/me", headers=self._auth_headers, name="/api/v1/auth/me")
        self.client.get("/api/v1/profile/me", headers=self._auth_headers, name="/api/v1/profile/me")

    @task(3)
    def get_history_paginated(self) -> None:
        if not self.access_token:
            return
        self.client.get(
            "/api/v1/analysis/history?offset=0&limit=10",
            headers=self._auth_headers,
            name="/api/v1/analysis/history",
        )

    @task(2)
    def upload_and_scan_synthetic_face(self) -> None:
        if not self.access_token:
            return
        res = self.client.post(
            "/api/v1/analysis/scan",
            headers=self._auth_headers,
            files={"file": ("locust_face.jpg", _VALID_FACE_BYTES, "image/jpeg")},
            name="/api/v1/analysis/scan",
        )
        if res.status_code == 200:
            self.latest_scan_id = res.json().get("id")
            self.client.get("/api/v1/analysis/latest", headers=self._auth_headers, name="/api/v1/analysis/latest")

    @task(1)
    def reject_invalid_nonface_expected_400(self) -> None:
        if not self.access_token:
            return
        with self.client.post(
            "/api/v1/analysis/upload",
            headers=self._auth_headers,
            files={"file": ("checker.jpg", _CHECKER_BYTES, "image/jpeg")},
            catch_response=True,
            name="/api/v1/analysis/upload [expected_reject]",
        ) as resp:
            if resp.status_code == 400:
                resp.success()
            else:
                resp.failure(f"Expected 400 rejection, got {resp.status_code}")

    @task(1)
    def rotate_refresh_token(self) -> None:
        if not self.refresh_token:
            return
        res = self.client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": self.refresh_token},
            name="/api/v1/auth/refresh",
        )
        if res.status_code == 200:
            body = res.json()
            self.access_token = body["access_token"]
            self.refresh_token = body["refresh_token"]
