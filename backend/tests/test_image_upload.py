import io
import os
import cv2
import numpy as np
import pytest
from PIL import Image
from httpx import AsyncClient

from app.core.config import settings


def generate_synthetic_image(
    width: int = 400,
    height: int = 400,
    has_face: bool = True,
    blur: bool = False,
    dark: bool = False,
    overexposed: bool = False,
    format: str = "JPEG",
) -> bytes:
    """Helper to generate deterministic synthetic images for test cases."""
    img = np.full((height, width, 3), 180, dtype=np.uint8)

    if has_face:
        # Draw recognizable skin-toned facial structure (sclera, pupils, nose, mouth)
        cx, cy = width // 2, height // 2
        radius = int(min(width, height) * 0.28)
        # Skin-toned head contour (BGR)
        cv2.circle(img, (cx, cy), radius, (160, 175, 220), -1)
        # Left & right eyes (white sclera + dark iris)
        eye_dx = max(12, int(radius * 0.32))
        eye_dy = max(10, int(radius * 0.22))
        eye_r = max(4, int(radius * 0.13))
        cv2.circle(img, (cx - eye_dx, cy - eye_dy), eye_r, (255, 255, 255), -1)
        cv2.circle(img, (cx - eye_dx, cy - eye_dy), max(2, eye_r // 2), (40, 40, 40), -1)
        cv2.circle(img, (cx + eye_dx, cy - eye_dy), eye_r, (255, 255, 255), -1)
        cv2.circle(img, (cx + eye_dx, cy - eye_dy), max(2, eye_r // 2), (40, 40, 40), -1)
        # Nose
        cv2.ellipse(img, (cx, cy + int(radius * 0.08)), (max(3, int(radius * 0.08)), max(5, int(radius * 0.14))), 0, 0, 360, (120, 130, 170), -1)
        # Mouth
        cv2.ellipse(img, (cx, cy + int(radius * 0.45)), (max(8, int(radius * 0.32)), max(4, int(radius * 0.13))), 0, 0, 180, (80, 80, 180), -1)
    else:
        # Sharp high-contrast checkerboard (sharp, but zero facial features)
        for i in range(0, height, 20):
            for j in range(0, width, 20):
                if (i // 20 + j // 20) % 2 == 0:
                    img[i : i + 20, j : j + 20] = 200
                else:
                    img[i : i + 20, j : j + 20] = 80

    if dark:
        img = (img * 0.1).astype(np.uint8)
    elif overexposed:
        img = np.clip(img.astype(np.int32) + 100, 0, 255).astype(np.uint8)
    elif blur:
        img = cv2.GaussianBlur(img, (41, 41), 0)

    pil_img = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    buf = io.BytesIO()
    pil_img.save(buf, format=format, quality=95)
    return buf.getvalue()


async def get_test_auth_token(client: AsyncClient, email: str = "upload.tester@example.com") -> str:
    """Helper to register and login a user for authenticated upload tests."""
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": "SecurePassword123!", "full_name": "Upload Tester"},
    )
    res = await client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": "SecurePassword123!"},
    )
    return res.json()["access_token"]


@pytest.mark.asyncio
async def test_quality_criteria_endpoint(client: AsyncClient):
    """Verify criteria endpoint returns validation guidelines."""
    response = await client.get("/api/v1/analysis/quality-criteria")
    assert response.status_code == 200
    data = response.json()
    assert data["max_file_size_mb"] == 10
    assert "JPEG" in data["allowed_formats"]
    assert data["blur_threshold_variance"] == 60.0
    assert data["face_detection_required"] is True


@pytest.mark.asyncio
async def test_upload_unauthenticated_fails(client: AsyncClient):
    """Verify unauthenticated uploads are rejected with 401."""
    image_bytes = generate_synthetic_image()
    files = {"file": ("face.jpg", image_bytes, "image/jpeg")}
    response = await client.post("/api/v1/analysis/upload", files=files)
    assert response.status_code == 401


@pytest.mark.asyncio
async def test_upload_valid_facial_image(client: AsyncClient):
    """Verify valid facial image passes quality checks and stores privately."""
    token = await get_test_auth_token(client, "valid.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    image_bytes = generate_synthetic_image()
    files = {"file": ("my_face.jpg", image_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 200
    data = response.json()

    assert data["status"] == "success"
    assert "image_id" in data
    assert "storage_key" in data

    report = data["quality_report"]
    assert report["is_valid"] is True
    assert report["face_detected"] is True
    assert report["face_count"] == 1
    assert report["face_box"] is not None
    assert report["blur_variance"] >= 60.0
    assert 40.0 <= report["average_luminance"] <= 230.0

    # Verify physical file existence in private storage directory
    saved_path = settings.STORAGE_DIR / data["storage_key"]
    assert saved_path.exists()
    assert saved_path.stat().st_size == len(image_bytes)

    # Clean up test file
    if saved_path.exists():
        saved_path.unlink()


@pytest.mark.asyncio
async def test_upload_invalid_format_fails(client: AsyncClient):
    """Verify non-image formats are rejected."""
    token = await get_test_auth_token(client, "format.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    text_bytes = b"Hello world, this is a plain text file, not a photo. " * 50
    files = {"file": ("notes.txt", text_bytes, "text/plain")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] in ["CORRUPTED_IMAGE", "UNSUPPORTED_FORMAT"]


@pytest.mark.asyncio
async def test_upload_corrupted_image_fails(client: AsyncClient):
    """Verify corrupted bytes masquerading as JPEG are rejected."""
    token = await get_test_auth_token(client, "corrupt.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    corrupt_bytes = b"\xFF\xD8\xFF\xE0" + os.urandom(2048)  # fake header followed by noise
    files = {"file": ("corrupt.jpg", corrupt_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    assert response.json()["detail"]["error_code"] == "CORRUPTED_IMAGE"


@pytest.mark.asyncio
async def test_upload_blurry_image_rejected(client: AsyncClient):
    """Verify excessively blurry image is rejected with actionable error."""
    token = await get_test_auth_token(client, "blur.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    blurry_bytes = generate_synthetic_image(blur=True)
    files = {"file": ("blurry.jpg", blurry_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] == "IMAGE_BLURRY"
    assert "blurry" in data["detail"]["message"].lower()


@pytest.mark.asyncio
async def test_upload_dark_image_rejected(client: AsyncClient):
    """Verify underexposed image is rejected with lighting guidance."""
    token = await get_test_auth_token(client, "dark.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    dark_bytes = generate_synthetic_image(dark=True)
    files = {"file": ("dark.jpg", dark_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] == "IMAGE_TOO_DARK"
    assert "dark" in data["detail"]["message"].lower()


@pytest.mark.asyncio
async def test_upload_overexposed_image_rejected(client: AsyncClient):
    """Verify overexposed/washed out image is rejected."""
    token = await get_test_auth_token(client, "over.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    over_bytes = generate_synthetic_image(overexposed=True)
    files = {"file": ("bright.jpg", over_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] == "IMAGE_OVEREXPOSED"


@pytest.mark.asyncio
async def test_upload_no_face_rejected(client: AsyncClient):
    """Verify sharp non-facial images are rejected because no face is detected."""
    token = await get_test_auth_token(client, "noface.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    no_face_bytes = generate_synthetic_image(has_face=False)
    files = {"file": ("checkerboard.jpg", no_face_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] == "NO_FACE_DETECTED"


@pytest.mark.asyncio
async def test_upload_low_resolution_rejected(client: AsyncClient):
    """Verify images below minimum dimension threshold (200x200) are rejected."""
    token = await get_test_auth_token(client, "lowres.user@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    tiny_bytes = generate_synthetic_image(width=100, height=100)
    files = {"file": ("tiny.jpg", tiny_bytes, "image/jpeg")}

    response = await client.post("/api/v1/analysis/upload", headers=headers, files=files)
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["error_code"] == "RESOLUTION_TOO_LOW"
