import io
import json
import os
import cv2
import numpy as np
import pytest
from PIL import Image
from pathlib import Path
from httpx import AsyncClient
from sqlalchemy import select

from app.core.config import settings
from app.models.analysis import Analysis, AnalysisMetric, ImageMetadata, Recommendation


def make_test_face_image(blur: bool = False, dark: bool = False) -> bytes:
    """Helper to generate a deterministic facial photograph for skin analysis tests."""
    width, height = 400, 400
    img = np.full((height, width, 3), 130, dtype=np.uint8)
    cx, cy = width // 2, height // 2

    # Face contour with standard skin tone in BGR
    cv2.circle(img, (cx, cy), 120, (140, 160, 215), -1)
    # Eyes
    cv2.circle(img, (cx - 40, cy - 40), 18, (40, 40, 40), -1)
    cv2.circle(img, (cx + 40, cy - 40), 18, (40, 40, 40), -1)
    # Nose
    cv2.line(img, (cx, cy - 20), (cx, cy + 20), (70, 70, 70), 4)
    # Mouth
    cv2.ellipse(img, (cx, cy + 55), (45, 18), 0, 0, 180, (40, 40, 40), -1)

    if blur:
        img = cv2.GaussianBlur(img, (41, 41), 0)
    elif dark:
        img = (img * 0.1).astype(np.uint8)

    pil = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    buf = io.BytesIO()
    pil.save(buf, format="JPEG", quality=95)
    return buf.getvalue()


async def get_authenticated_user(
    client: AsyncClient,
    email: str,
    allergies: str = "None",
    skin_type: str = "Combination",
) -> tuple[str, dict]:
    """Helper to register user, create profile, and return JWT token and headers."""
    password = "SecurePassword123!"
    reg_res = await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": password, "full_name": "Test User"},
    )
    assert reg_res.status_code == 201

    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login_res.status_code == 200
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # Setup profile
    await client.post(
        "/api/v1/profile",
        headers=headers,
        json={
            "age": 24,
            "gender": "Female",
            "height_cm": 165.0,
            "weight_kg": 55.0,
            "skin_type": skin_type,
            "allergies": allergies,
        },
    )

    return token, headers


@pytest.mark.asyncio
async def test_scan_valid_image_success(client: AsyncClient):
    """Test full skin scan pipeline, metric extraction, and relational database persistence."""
    _, headers = await get_authenticated_user(client, "scan.user@example.com")

    image_bytes = make_test_face_image()
    files = {"file": ("face.jpg", image_bytes, "image/jpeg")}

    res = await client.post("/api/v1/analysis/scan", headers=headers, files=files)
    assert res.status_code == 200
    data = res.json()

    # Verify top-level Flutter-compatible fields
    assert "id" in data
    assert "user_id" in data
    assert "image_path" in data
    assert "overall_score" in data
    assert "acne_score" in data
    assert "redness_score" in data
    assert "dryness_score" in data
    assert "dark_spots_score" in data
    assert "recommendations" in data
    assert "comparison_notes" in data
    assert "confidence_score" in data
    assert data["quality_status"] in ["PASSED", "LOW_CONFIDENCE"]
    assert "disclaimer" in data

    # Verify scores are valid numeric range
    for score_key in ["overall_score", "acne_score", "redness_score", "dryness_score", "dark_spots_score"]:
        assert 0.0 <= data[score_key] <= 100.0

    # Verify measurable confidence
    assert 0.1 <= data["confidence_score"] <= 1.0

    # Verify recommendations JSON string is parseable as a list
    rec_list = json.loads(data["recommendations"])
    assert isinstance(rec_list, list)
    assert len(rec_list) >= 4

    # Verify metrics breakdown has all 4 indicators
    metrics_map = {m["condition_name"]: m for m in data["metrics_breakdown"]}
    assert "acne" in metrics_map
    assert "redness" in metrics_map
    assert "dark_spots" in metrics_map
    assert "dryness" in metrics_map

    # Verify recommendations detail has 5 categories
    rec_categories = {r["category"] for r in data["recommendations_detail"]}
    assert "cleanser" in rec_categories
    assert "treatment" in rec_categories
    assert "moisturizer" in rec_categories
    assert "sunscreen" in rec_categories
    assert "lifestyle" in rec_categories


@pytest.mark.asyncio
async def test_scan_allergy_filtering(client: AsyncClient):
    """Verify recommendation engine excludes allergens recorded in the user profile."""
    _, headers = await get_authenticated_user(
        client,
        "allergy.user@example.com",
        allergies="Salicylic acid, Fragrance",
        skin_type="Oily",
    )

    image_bytes = make_test_face_image()
    files = {"file": ("face.jpg", image_bytes, "image/jpeg")}

    res = await client.post("/api/v1/analysis/scan", headers=headers, files=files)
    assert res.status_code == 200
    data = res.json()

    recs_detail = data["recommendations_detail"]
    cleanser_item = next(r for r in recs_detail if r["category"] == "cleanser")

    # Salicylic acid must not be in title and must be noted in contraindications
    assert "Salicylic Acid 1-2%" not in cleanser_item["title"]
    assert cleanser_item["contraindications"] is not None
    assert "salicylic acid" in cleanser_item["contraindications"].lower()


@pytest.mark.asyncio
async def test_scan_comparative_progress_delta(client: AsyncClient):
    """Verify successive scans generate comparative delta notes against prior scan."""
    _, headers = await get_authenticated_user(client, "tracking.user@example.com")

    image_bytes = make_test_face_image()

    # First scan -> Baseline established
    res1 = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("face1.jpg", image_bytes, "image/jpeg")},
    )
    assert res1.status_code == 200
    notes1 = res1.json()["comparison_notes"]
    assert "baseline" in notes1.lower()

    # Second scan -> Comparative progress delta
    res2 = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("face2.jpg", image_bytes, "image/jpeg")},
    )
    assert res2.status_code == 200
    notes2 = res2.json()["comparison_notes"]
    assert "shifted by" in notes2.lower()


@pytest.mark.asyncio
async def test_scan_unauthenticated_fails(client: AsyncClient):
    """Verify unauthenticated scan requests are rejected with 401."""
    image_bytes = make_test_face_image()
    files = {"file": ("face.jpg", image_bytes, "image/jpeg")}
    res = await client.post("/api/v1/analysis/scan", files=files)
    assert res.status_code == 401


@pytest.mark.asyncio
async def test_scan_blurry_image_rejected(client: AsyncClient):
    """Verify poor quality images are rejected with 400 Bad Request."""
    _, headers = await get_authenticated_user(client, "blur.test@example.com")
    blurry_bytes = make_test_face_image(blur=True)
    files = {"file": ("blur.jpg", blurry_bytes, "image/jpeg")}

    res = await client.post("/api/v1/analysis/scan", headers=headers, files=files)
    assert res.status_code == 400
    assert res.json()["detail"]["error_code"] == "IMAGE_BLURRY"


@pytest.mark.asyncio
async def test_user_data_isolation(client: AsyncClient):
    """Verify that users can only access their own scans and cannot inspect other users' data."""
    # User A runs a scan
    _, headers_a = await get_authenticated_user(client, "user.a@example.com")
    scan_res_a = await client.post(
        "/api/v1/analysis/scan",
        headers=headers_a,
        files={"file": ("face.jpg", make_test_face_image(), "image/jpeg")},
    )
    assert scan_res_a.status_code == 200
    scan_id_a = scan_res_a.json()["id"]

    # User B registers
    _, headers_b = await get_authenticated_user(client, "user.b@example.com")

    # 1. User B tries to fetch User A's scan by ID -> 404 Not Found
    get_res_b = await client.get(f"/api/v1/analysis/{scan_id_a}", headers=headers_b)
    assert get_res_b.status_code == 404

    # 2. User B checks latest scan -> 404 (has no scans)
    latest_res_b = await client.get("/api/v1/analysis/latest", headers=headers_b)
    assert latest_res_b.status_code == 404

    # 3. User B checks history -> 0 items
    history_res_b = await client.get("/api/v1/analysis/history", headers=headers_b)
    assert history_res_b.status_code == 200
    assert history_res_b.json()["total"] == 0
    assert len(history_res_b.json()["items"]) == 0

    # 4. User A can access own scan by ID -> 200 OK
    get_res_a = await client.get(f"/api/v1/analysis/{scan_id_a}", headers=headers_a)
    assert get_res_a.status_code == 200
    assert get_res_a.json()["id"] == scan_id_a

    # 5. User A can access latest scan -> 200 OK
    latest_res_a = await client.get("/api/v1/analysis/latest", headers=headers_a)
    assert latest_res_a.status_code == 200
    assert latest_res_a.json()["id"] == scan_id_a

    # 6. User A checks history -> 1 item
    history_res_a = await client.get("/api/v1/analysis/history", headers=headers_a)
    assert history_res_a.status_code == 200
    assert history_res_a.json()["total"] == 1
    assert history_res_a.json()["items"][0]["id"] == scan_id_a


@pytest.mark.asyncio
async def test_get_history_pagination(client: AsyncClient):
    """Verify history endpoint supports limit and offset pagination."""
    _, headers = await get_authenticated_user(client, "page.user@example.com")
    img_bytes = make_test_face_image()

    # Run 3 scans
    for i in range(3):
        await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": (f"face_{i}.jpg", img_bytes, "image/jpeg")},
        )

    # Page 1 (limit 2, offset 0)
    p1_res = await client.get("/api/v1/analysis/history?limit=2&offset=0", headers=headers)
    assert p1_res.status_code == 200
    p1_data = p1_res.json()
    assert p1_data["total"] == 3
    assert len(p1_data["items"]) == 2

    # Page 2 (limit 2, offset 2)
    p2_res = await client.get("/api/v1/analysis/history?limit=2&offset=2", headers=headers)
    assert p2_res.status_code == 200
    p2_data = p2_res.json()
    assert p2_data["total"] == 3
    assert len(p2_data["items"]) == 1


# ==============================================================================
# SECURE IMAGE RETRIEVAL TESTS (Requirement 3)
# ==============================================================================

@pytest.mark.asyncio
async def test_get_analysis_image_success(client: AsyncClient):
    """Verify authenticated user can retrieve their own scan image."""
    _, headers = await get_authenticated_user(client, "img.success@example.com")
    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("face.jpg", make_test_face_image(), "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_id = scan_res.json()["id"]

    img_res = await client.get(f"/api/v1/analysis/{scan_id}/image", headers=headers)
    assert img_res.status_code == 200
    assert img_res.headers["content-type"].startswith("image/jpeg")
    assert len(img_res.content) > 0


@pytest.mark.asyncio
async def test_get_analysis_image_unauthorized(client: AsyncClient):
    """Verify unauthenticated request is rejected with 401 Unauthorized.

    The 401 check fires at the authentication dependency before any DB lookup,
    so a valid-format fake UUID is sufficient — no real scan is needed.
    """
    fake_id = "11111111-1111-1111-1111-111111111111"
    # No Authorization header
    img_res = await client.get(f"/api/v1/analysis/{fake_id}/image")
    assert img_res.status_code == 401


@pytest.mark.asyncio
async def test_get_analysis_image_forbidden_other_user(client: AsyncClient):
    """Verify user cannot access another user's scan image (403 Forbidden)."""
    # User A creates a scan
    _, headers_a = await get_authenticated_user(client, "owner.user@example.com")
    scan_res_a = await client.post(
        "/api/v1/analysis/scan",
        headers=headers_a,
        files={"file": ("face.jpg", make_test_face_image(), "image/jpeg")},
    )
    assert scan_res_a.status_code == 200
    scan_id_a = scan_res_a.json()["id"]

    # User B registers and attempts to access User A's image
    _, headers_b = await get_authenticated_user(client, "stranger.user@example.com")
    img_res_b = await client.get(f"/api/v1/analysis/{scan_id_a}/image", headers=headers_b)
    assert img_res_b.status_code == 403
    assert "Access denied" in img_res_b.json()["detail"]


@pytest.mark.asyncio
async def test_get_analysis_image_nonexistent_scan(client: AsyncClient):
    """Verify request for non-existent scan ID returns 404 Not Found."""
    _, headers = await get_authenticated_user(client, "img.notfound@example.com")
    fake_id = "00000000-0000-0000-0000-000000000000"
    img_res = await client.get(f"/api/v1/analysis/{fake_id}/image", headers=headers)
    assert img_res.status_code == 404
    assert "Analysis record not found" in img_res.json()["detail"]


@pytest.mark.asyncio
async def test_get_analysis_image_missing_disk_file(client: AsyncClient):
    """Verify request returns 404 if the image file is missing on storage."""
    _, headers = await get_authenticated_user(client, "img.diskmissing@example.com")
    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("face.jpg", make_test_face_image(), "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_data = scan_res.json()
    scan_id = scan_data["id"]
    image_rel_path = scan_data["image_path"]

    # Temporarily remove or rename the disk file to simulate missing storage
    file_name = Path(image_rel_path).name
    disk_file = settings.UPLOAD_DIR / file_name
    backup_file = settings.UPLOAD_DIR / f"{file_name}.bak"

    assert disk_file.is_file()
    disk_file.rename(backup_file)

    try:
        img_res = await client.get(f"/api/v1/analysis/{scan_id}/image", headers=headers)
        assert img_res.status_code == 404
        assert "not found on server storage" in img_res.json()["detail"].lower()
    finally:
        # Restore the backup file
        if backup_file.exists():
            backup_file.rename(disk_file)


