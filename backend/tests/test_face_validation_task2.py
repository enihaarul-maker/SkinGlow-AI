import io
import os
import cv2
import numpy as np
import pytest
from PIL import Image
from httpx import AsyncClient
from sqlalchemy import func, select

from app.core.config import settings
from app.core.database import get_db
from app.main import app
from app.models.analysis import Analysis, AnalysisMetric, ImageMetadata, Recommendation
from app.services.image_processor import image_processor


def _draw_human_face(
    img: np.ndarray,
    cx: int,
    cy: int,
    radius: int,
    bgr_skin: tuple[int, int, int] = (160, 175, 220),
) -> None:
    """Draws a proportional skin-toned facial stimulus detectable by YuNet CNN."""
    cv2.circle(img, (cx, cy), radius, bgr_skin, -1)
    edx = max(6, int(radius * 0.32))
    edy = max(5, int(radius * 0.22))
    er = max(3, int(radius * 0.13))
    # Eyes (sclera + dark iris)
    cv2.circle(img, (cx - edx, cy - edy), er, (255, 255, 255), -1)
    cv2.circle(img, (cx - edx, cy - edy), max(1, er // 2), (35, 35, 35), -1)
    cv2.circle(img, (cx + edx, cy - edy), er, (255, 255, 255), -1)
    cv2.circle(img, (cx + edx, cy - edy), max(1, er // 2), (35, 35, 35), -1)
    # Nose
    cv2.ellipse(
        img,
        (cx, cy + int(radius * 0.08)),
        (max(2, int(radius * 0.08)), max(3, int(radius * 0.14))),
        0,
        0,
        360,
        (120, 130, 170),
        -1,
    )
    # Mouth
    cv2.ellipse(
        img,
        (cx, cy + int(radius * 0.45)),
        (max(5, int(radius * 0.32)), max(3, int(radius * 0.13))),
        0,
        0,
        180,
        (80, 80, 180),
        -1,
    )


def _encode_jpeg(img: np.ndarray) -> bytes:
    pil = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    buf = io.BytesIO()
    pil.save(buf, format="JPEG", quality=95)
    return buf.getvalue()


def make_valid_face_bytes(width: int = 400, height: int = 400) -> bytes:
    img = np.full((height, width, 3), 185, dtype=np.uint8)
    _draw_human_face(img, width // 2, height // 2, int(min(width, height) * 0.28))
    return _encode_jpeg(img)


def make_non_face_object_bytes() -> bytes:
    """Sharp geometric building/product silhouette without a face."""
    img = np.full((400, 400, 3), 210, dtype=np.uint8)
    cv2.rectangle(img, (120, 80), (280, 340), (70, 110, 160), -1)
    cv2.rectangle(img, (150, 120), (250, 190), (230, 230, 240), -1)
    for y in range(210, 320, 20):
        cv2.line(img, (140, y), (260, y), (40, 60, 80), 3)
    return _encode_jpeg(img)


def make_grayscale_drawing_bytes() -> bytes:
    """Monochrome sketch/drawing of a face (should be rejected due to zero skin chrominance)."""
    img = np.full((400, 400, 3), 220, dtype=np.uint8)
    _draw_human_face(img, 200, 200, 110, bgr_skin=(200, 200, 200))
    gray = cv2.cvtColor(cv2.cvtColor(img, cv2.COLOR_BGR2GRAY), cv2.COLOR_GRAY2BGR)
    return _encode_jpeg(gray)


def make_animal_bytes() -> bytes:
    """Synthetic cat/animal face stimulus (non-human geometry + green eyes + whiskers)."""
    cat = np.full((400, 400, 3), 180, dtype=np.uint8)
    cv2.fillPoly(cat, [np.array([[100, 150], [120, 60], [170, 120]])], (90, 90, 90))
    cv2.fillPoly(cat, [np.array([[300, 150], [280, 60], [230, 120]])], (90, 90, 90))
    cv2.circle(cat, (200, 200), 90, (110, 110, 110), -1)
    cv2.circle(cat, (165, 180), 14, (60, 220, 220), -1)
    cv2.circle(cat, (165, 180), 5, (10, 10, 10), -1)
    cv2.circle(cat, (235, 180), 14, (60, 220, 220), -1)
    cv2.circle(cat, (235, 180), 5, (10, 10, 10), -1)
    cv2.fillPoly(cat, [np.array([[190, 215], [210, 215], [200, 228]])], (150, 130, 180))
    for dy in (-10, 0, 10):
        cv2.line(cat, (130, 225 + dy), (70, 220 + dy * 2), (50, 50, 50), 2)
        cv2.line(cat, (270, 225 + dy), (330, 220 + dy * 2), (50, 50, 50), 2)
    return _encode_jpeg(cat)


def make_small_face_bytes() -> bytes:
    """Distant face (< 4% frame area) against crisp textured architectural background."""
    img = np.full((1200, 1200, 3), 180, dtype=np.uint8)
    for k in range(0, 1200, 40):
        cv2.line(img, (k, 0), (k, 1200), (135, 135, 135), 2)
        cv2.line(img, (0, k), (1200, k), (135, 135, 135), 2)
    cv2.rectangle(img, (450, 450), (750, 750), (190, 190, 190), -1)
    _draw_human_face(img, 600, 600, 85)
    return _encode_jpeg(img)


def make_multiple_faces_bytes() -> bytes:
    """Frame containing 2 valid human faces: smaller left face + larger centered primary face."""
    img = np.full((500, 800, 3), 180, dtype=np.uint8)
    _draw_human_face(img, 200, 250, 95)
    _draw_human_face(img, 430, 250, 130)
    return _encode_jpeg(img)


async def _auth_headers(client: AsyncClient, email: str) -> dict:
    password = "SecurePassword123!"
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": password, "full_name": "Validation Tester"},
    )
    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    await client.post(
        "/api/v1/profile",
        headers=headers,
        json={
            "age": 26,
            "gender": "Female",
            "height_cm": 165.0,
            "weight_kg": 56.0,
            "skin_type": "Combination",
            "allergies": "None",
        },
    )
    return headers


@pytest.mark.asyncio
async def test_yunet_valid_face_upload_and_scan(client: AsyncClient):
    """Valid human face passes YuNet CNN detection, succeeds in /upload and /scan, and saves to history."""
    headers = await _auth_headers(client, "task2.valid@example.com")
    face_bytes = make_valid_face_bytes()

    up_res = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("portrait.jpg", face_bytes, "image/jpeg")},
    )
    assert up_res.status_code == 200
    report = up_res.json()["quality_report"]
    assert report["face_detected"] is True
    assert report["face_count"] == 1
    assert report["detector_used"] == "OpenCV YuNet CNN"
    assert report["face_box"] is not None

    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("portrait.jpg", face_bytes, "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_data = scan_res.json()
    assert 0 <= scan_data["overall_score"] <= 100

    history_res = await client.get("/api/v1/analysis/history", headers=headers)
    assert history_res.status_code == 200
    assert history_res.json()["total"] == 1


@pytest.mark.asyncio
async def test_reject_object_and_drawing_without_face(client: AsyncClient):
    """Inanimate objects/products and monochrome drawings are rejected with NO_FACE_DETECTED."""
    headers = await _auth_headers(client, "task2.nonface@example.com")

    for name, payload in [
        ("product_box.jpg", make_non_face_object_bytes()),
        ("sketch.jpg", make_grayscale_drawing_bytes()),
    ]:
        res = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": (name, payload, "image/jpeg")},
        )
        assert res.status_code == 400
        detail = res.json()["detail"]
        assert detail["error_code"] == "NO_FACE_DETECTED"
        assert "no human face" in detail["message"].lower()


@pytest.mark.asyncio
async def test_reject_animal_images(client: AsyncClient, monkeypatch):
    """Animal/pet photos are rejected cleanly and trigger ANIMAL_IMAGE_REJECTED when cat/pet cascade fires."""
    headers = await _auth_headers(client, "task2.animal@example.com")

    # 1. Synthetic animal image fails human face validation cleanly
    res1 = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("cat.jpg", make_animal_bytes(), "image/jpeg")},
    )
    assert res1.status_code == 400
    assert res1.json()["detail"]["error_code"] in ["ANIMAL_IMAGE_REJECTED", "NO_FACE_DETECTED"]

    # 2. Verify explicit ANIMAL_IMAGE_REJECTED branch when animal cascade detects a pet
    monkeypatch.setattr(image_processor, "_detect_animal", lambda _gray: True)
    res2 = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("pet_cat.jpg", make_animal_bytes(), "image/jpeg")},
    )
    assert res2.status_code == 400
    assert res2.json()["detail"]["error_code"] == "ANIMAL_IMAGE_REJECTED"
    assert "animal" in res2.json()["detail"]["message"].lower()


@pytest.mark.asyncio
async def test_reject_blurry_dark_corrupted_and_small_face(client: AsyncClient):
    """Blurry, dark, corrupted, and distant small-face photos are rejected with specific error codes."""
    headers = await _auth_headers(client, "task2.quality@example.com")

    # Blurry face
    img = cv2.imdecode(np.frombuffer(make_valid_face_bytes(), np.uint8), cv2.IMREAD_COLOR)
    blur_bytes = _encode_jpeg(cv2.GaussianBlur(img, (41, 41), 0))
    res_blur = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("blurry.jpg", blur_bytes, "image/jpeg")},
    )
    assert res_blur.status_code == 400
    assert res_blur.json()["detail"]["error_code"] == "IMAGE_BLURRY"

    # Dark face
    dark_bytes = _encode_jpeg((img * 0.1).astype(np.uint8))
    res_dark = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("dark.jpg", dark_bytes, "image/jpeg")},
    )
    assert res_dark.status_code == 400
    assert res_dark.json()["detail"]["error_code"] == "IMAGE_TOO_DARK"

    # Corrupted JPEG
    corrupt_bytes = b"\xFF\xD8\xFF\xE0" + os.urandom(2048)
    res_corrupt = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("corrupt.jpg", corrupt_bytes, "image/jpeg")},
    )
    assert res_corrupt.status_code == 400
    assert res_corrupt.json()["detail"]["error_code"] == "CORRUPTED_IMAGE"

    # Small / distant face
    res_small = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("distant.jpg", make_small_face_bytes(), "image/jpeg")},
    )
    assert res_small.status_code == 400
    assert res_small.json()["detail"]["error_code"] == "FACE_TOO_SMALL"


@pytest.mark.asyncio
async def test_multiple_faces_selects_primary_and_explains_selection(client: AsyncClient):
    """When multiple faces are present, the prominent primary face is analyzed and noted clearly."""
    headers = await _auth_headers(client, "task2.multi@example.com")
    multi_bytes = make_multiple_faces_bytes()

    up_res = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("group.jpg", multi_bytes, "image/jpeg")},
    )
    assert up_res.status_code == 200
    report = up_res.json()["quality_report"]
    assert report["face_count"] == 2
    assert report["face_selection_note"] is not None
    assert "multiple faces detected (2)" in report["face_selection_note"].lower()
    # Primary centered/larger face is around x=300..560, not left face around x=105..295
    assert report["face_box"]["x"] >= 260

    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("group.jpg", multi_bytes, "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_data = scan_res.json()
    assert scan_data["comparison_notes"] is not None
    assert "multiple faces detected (2)" in scan_data["comparison_notes"].lower()


@pytest.mark.asyncio
async def test_rejected_scans_never_persist_to_db_or_history(client: AsyncClient):
    """Verify failed validation prevents Analysis/Metric/Recommendation/Storage creation."""
    headers = await _auth_headers(client, "task2.nodb@example.com")

    before_files = set(settings.UPLOAD_DIR.iterdir()) if settings.UPLOAD_DIR.exists() else set()

    invalid_inputs = [
        ("object.jpg", make_non_face_object_bytes()),
        ("cat.jpg", make_animal_bytes()),
        ("small.jpg", make_small_face_bytes()),
        ("corrupt.jpg", b"\xFF\xD8\xFF\xE0" + os.urandom(2048)),
    ]

    for fname, payload in invalid_inputs:
        res = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": (fname, payload, "image/jpeg")},
        )
        assert res.status_code == 400

    # Verify history and latest remain empty
    hist_res = await client.get("/api/v1/analysis/history", headers=headers)
    assert hist_res.status_code == 200
    assert hist_res.json()["total"] == 0
    assert hist_res.json()["items"] == []

    latest_res = await client.get("/api/v1/analysis/latest", headers=headers)
    assert latest_res.status_code == 404

    # Verify zero rows created in any analysis table
    db_gen = app.dependency_overrides[get_db]()
    db_session = await db_gen.__anext__()
    try:
        assert (await db_session.scalar(select(func.count(Analysis.id)))) == 0
        assert (await db_session.scalar(select(func.count(AnalysisMetric.id)))) == 0
        assert (await db_session.scalar(select(func.count(Recommendation.id)))) == 0
        assert (await db_session.scalar(select(func.count(ImageMetadata.id)))) == 0
    finally:
        await db_gen.aclose()

    after_files = set(settings.UPLOAD_DIR.iterdir()) if settings.UPLOAD_DIR.exists() else set()
    assert after_files == before_files


def make_tiger_bytes(size: int = 600) -> bytes:
    """Golden-orange tiger face pattern matching skin YCrCb chrominance with black stripes."""
    img = np.full((size, size, 3), 75, dtype=np.uint8)
    cx, cy = size // 2, size // 2
    r = int(size * 0.34)
    cv2.fillPoly(img, [np.array([[cx - int(r * 0.8), cy - int(r * 0.35)], [cx - int(r * 0.95), cy - int(r * 1.05)], [cx - int(r * 0.25), cy - int(r * 0.75)]])], (45, 130, 215))
    cv2.fillPoly(img, [np.array([[cx + int(r * 0.8), cy - int(r * 0.35)], [cx + int(r * 0.95), cy - int(r * 1.05)], [cx + int(r * 0.25), cy - int(r * 0.75)]])], (45, 130, 215))
    cv2.ellipse(img, (cx, cy), (int(r * 0.95), int(r * 0.92)), 0, 0, 360, (45, 132, 222), -1)
    for sx in (-1, 1):
        cv2.ellipse(img, (cx + sx * int(r * 0.22), cy + int(r * 0.32)), (int(r * 0.28), int(r * 0.22)), 0, 0, 360, (220, 232, 240), -1)
    for dy in (-int(r * 0.58), -int(r * 0.42), -int(r * 0.28)):
        cv2.line(img, (cx - int(r * 0.45), cy + dy), (cx - int(r * 0.08), cy + dy + 10), (20, 20, 22), max(4, size // 80))
        cv2.line(img, (cx + int(r * 0.45), cy + dy), (cx + int(r * 0.08), cy + dy + 10), (20, 20, 22), max(4, size // 80))
    for k in range(3):
        yy = cy + int(r * (0.05 + k * 0.18))
        cv2.line(img, (cx - int(r * 0.88), yy), (cx - int(r * 0.45), yy + 14), (20, 20, 22), max(5, size // 70))
        cv2.line(img, (cx + int(r * 0.88), yy), (cx + int(r * 0.45), yy + 14), (20, 20, 22), max(5, size // 70))
    for sx in (-1, 1):
        ex, ey = cx + sx * int(r * 0.38), cy - int(r * 0.12)
        cv2.circle(img, (ex, ey), int(r * 0.12), (60, 200, 230), -1)
        cv2.ellipse(img, (ex, ey), (int(r * 0.04), int(r * 0.09)), 0, 0, 360, (15, 15, 15), -1)
    cv2.fillPoly(img, [np.array([[cx - int(r * 0.15), cy + int(r * 0.14)], [cx + int(r * 0.15), cy + int(r * 0.14)], [cx, cy + int(r * 0.30)]])], (95, 105, 175))
    return _encode_jpeg(img)


@pytest.mark.asyncio
async def test_animal_vs_human_arbitration_across_tiger_cat_object_and_portraits(client: AsyncClient, monkeypatch):
    """
    Verifies tiger/cat images reject as ANIMAL_IMAGE_REJECTED (or NO_FACE_DETECTED on uncorroborated
    fur patterns, never FACE_TOO_SMALL), objects reject as NO_FACE_DETECTED, low-confidence animal hits
    cannot override confident humans, and close-ups / small human faces still validate accurately.
    """
    headers = await _auth_headers(client, "task2.arbitration@example.com")
    tiger_bytes = make_tiger_bytes()

    class _FakeHaarFurHit:
        def detectMultiScale(self, *args, **kwargs):
            return np.array([[220, 210, 75, 75]], dtype=np.int32)

    # 1. Tiger with uncorroborated Haar fur-patch hit -> still caught by tiger coat pattern as ANIMAL_IMAGE_REJECTED (never FACE_TOO_SMALL)
    with monkeypatch.context() as m:
        m.setattr(image_processor, "face_cascade", _FakeHaarFurHit())
        res_tiger_no_cat = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": ("tiger_side.jpg", tiger_bytes, "image/jpeg")},
        )
    assert res_tiger_no_cat.status_code == 400
    assert res_tiger_no_cat.json()["detail"]["error_code"] == "ANIMAL_IMAGE_REJECTED"

    # 1b. Non-tiger textured object with uncorroborated Haar hit -> NO_FACE_DETECTED (never FACE_TOO_SMALL)
    with monkeypatch.context() as m:
        m.setattr(image_processor, "face_cascade", _FakeHaarFurHit())
        res_uncorroborated = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": ("textured_obj.jpg", make_non_face_object_bytes(), "image/jpeg")},
        )
    assert res_uncorroborated.status_code == 400
    assert res_uncorroborated.json()["detail"]["error_code"] == "NO_FACE_DETECTED"

    # 2. Tiger recognized by animal classifier even alongside spurious Haar fur hit -> ANIMAL_IMAGE_REJECTED
    with monkeypatch.context() as m:
        m.setattr(image_processor, "face_cascade", _FakeHaarFurHit())
        m.setattr(image_processor, "_detect_animal", lambda _gray: True)
        res_tiger_cat = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": ("tiger.jpg", tiger_bytes, "image/jpeg")},
        )
    assert res_tiger_cat.status_code == 400
    assert res_tiger_cat.json()["detail"]["error_code"] == "ANIMAL_IMAGE_REJECTED"
    assert "animal" in res_tiger_cat.json()["detail"]["message"].lower()

    # 3. Cat recognized -> ANIMAL_IMAGE_REJECTED
    with monkeypatch.context() as m:
        m.setattr(image_processor, "_detect_animal", lambda _gray: True)
        res_cat = await client.post(
            "/api/v1/analysis/scan",
            headers=headers,
            files={"file": ("cat.jpg", make_animal_bytes(), "image/jpeg")},
        )
    assert res_cat.status_code == 400
    assert res_cat.json()["detail"]["error_code"] == "ANIMAL_IMAGE_REJECTED"

    # 4. Object / geometric image -> NO_FACE_DETECTED (never classified as animal)
    res_obj = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("box.jpg", make_non_face_object_bytes(), "image/jpeg")},
    )
    assert res_obj.status_code == 400
    assert res_obj.json()["detail"]["error_code"] == "NO_FACE_DETECTED"

    # 5. Confident human portrait is NOT overridden even if animal cascade fires on hair/shadow noise
    with monkeypatch.context() as m:
        m.setattr(image_processor, "_detect_animal", lambda _gray: True)
        res_human = await client.post(
            "/api/v1/analysis/upload",
            headers=headers,
            files={"file": ("human.jpg", make_valid_face_bytes(), "image/jpeg")},
        )
    assert res_human.status_code == 200
    assert res_human.json()["quality_report"]["face_detected"] is True

    # 6. Genuine distant/small human face -> still rejects cleanly as FACE_TOO_SMALL
    res_small = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("small_human.jpg", make_small_face_bytes(), "image/jpeg")},
    )
    assert res_small.status_code == 400
    assert res_small.json()["detail"]["error_code"] == "FACE_TOO_SMALL"

    # Verify rejected tiger/cat scans persisted zero DB rows
    db_gen = app.dependency_overrides[get_db]()
    db_session = await db_gen.__anext__()
    try:
        assert (await db_session.scalar(select(func.count(Analysis.id)))) == 0
    finally:
        await db_gen.aclose()


def make_realistic_tiger_bytes(size: int = 800, bokeh_bg: bool = False) -> bytes:
    """Create an unmocked synthetic Bengal tiger head photograph with stripes, muzzle, and feline eyes."""
    img = np.zeros((size, size, 3), dtype=np.uint8)
    cx, cy = size // 2, size // 2
    if bokeh_bg:
        img[:] = (45, 75, 40)
        head_r = int(size * 0.26)
        cv2.circle(img, (cx, cy), head_r, (30, 130, 225), -1)
    else:
        img[:] = (32, 130, 225)
        head_r = int(size * 0.42)

    # White muzzle and inner cheeks
    cv2.ellipse(img, (cx, cy + int(head_r * 0.34)), (int(head_r * 0.36), int(head_r * 0.25)), 0, 0, 360, (232, 236, 240), -1)

    # Bilateral cheek/forehead tiger stripes on orange fur
    stripe_t = max(5, head_r // 16)
    for dy in (-0.55, -0.35, -0.15, 0.05, 0.25):
        y = cy + int(head_r * dy)
        cv2.line(img, (cx - int(head_r * 0.80), y), (cx - int(head_r * 0.22), y + stripe_t), (18, 18, 22), stripe_t)
        cv2.line(img, (cx + int(head_r * 0.80), y), (cx + int(head_r * 0.22), y + stripe_t), (18, 18, 22), stripe_t)
    for idx in range(-2, 3):
        x_off = idx * max(12, head_r // 10)
        cv2.line(
            img,
            (cx + x_off, cy - int(head_r * 0.86)),
            (cx + int(x_off * 0.6), cy - int(head_r * 0.34)),
            (18, 18, 22),
            max(4, head_r // 18),
        )

    # Amber irises, pupils, and nose pad
    eye_dx = int(head_r * 0.32)
    eye_y = cy - int(head_r * 0.12)
    eye_r = max(8, int(head_r * 0.10))
    cv2.circle(img, (cx - eye_dx, eye_y), eye_r, (35, 165, 215), -1)
    cv2.circle(img, (cx - eye_dx, eye_y), max(4, eye_r // 2), (14, 14, 14), -1)
    cv2.circle(img, (cx + eye_dx, eye_y), eye_r, (35, 165, 215), -1)
    cv2.circle(img, (cx + eye_dx, eye_y), max(4, eye_r // 2), (14, 14, 14), -1)
    cv2.circle(img, (cx, cy + int(head_r * 0.18)), max(10, int(head_r * 0.11)), (80, 90, 190), -1)

    _, enc = cv2.imencode(".jpg", img, [int(cv2.IMWRITE_JPEG_QUALITY), 95])
    return enc.tobytes()


@pytest.mark.asyncio
async def test_unmocked_tiger_photos_return_animal_image_rejected(client: AsyncClient, monkeypatch):
    """
    Unmocked tiger fixtures (simple, close-up Bengal, bokeh wildlife, and YuNet snout false-hit)
    must all return ANIMAL_IMAGE_REJECTED instead of falling through to FACE_TOO_SMALL.
    """
    headers = await _auth_headers(client, "tiger_unmocked@example.com")

    for label, img_bytes in (
        ("tiger_simple.jpg", make_tiger_bytes(600)),
        ("tiger_full.jpg", make_realistic_tiger_bytes(800, bokeh_bg=False)),
        ("tiger_bokeh.jpg", make_realistic_tiger_bytes(800, bokeh_bg=True)),
    ):
        for endpoint in ("/api/v1/analysis/upload", "/api/v1/analysis/scan"):
            res = await client.post(
                endpoint,
                headers=headers,
                files={"file": (label, img_bytes, "image/jpeg")},
            )
            assert res.status_code == 400, f"{label} on {endpoint} returned {res.status_code}: {res.text}"
            detail = res.json()["detail"]
            assert detail["error_code"] == "ANIMAL_IMAGE_REJECTED", f"{label} on {endpoint} gave {detail}"
            assert "Animal Image Detected" in detail["message"]

    # Even if YuNet detects a small >=0.64 snout/nose patch inside a tiger head, ANIMAL_IMAGE_REJECTED
    # must override FACE_TOO_SMALL.
    from app.services.image_processor import BoundingBox, image_processor

    with monkeypatch.context() as m:
        m.setattr(
            image_processor,
            "_run_yunet_scale",
            lambda *_a, **_kw: [
                {
                    "box": BoundingBox(x=345, y=340, width=110, height=115),
                    "confidence": 0.72,
                    "detector": "OpenCV YuNet CNN",
                    "area": 110 * 115,
                    "landmarks": None,
                }
            ],
        )
        res_snout = await client.post(
            "/api/v1/analysis/upload",
            headers=headers,
            files={"file": ("tiger_snout_hit.jpg", make_realistic_tiger_bytes(800, bokeh_bg=True), "image/jpeg")},
        )
        assert res_snout.status_code == 400
        assert res_snout.json()["detail"]["error_code"] == "ANIMAL_IMAGE_REJECTED"

    # Rejected unmocked tiger scans must persist zero records
    db_gen = app.dependency_overrides[get_db]()
    db_session = await db_gen.__anext__()
    try:
        assert (await db_session.scalar(select(func.count(Analysis.id)))) == 0
    finally:
        await db_gen.aclose()


@pytest.mark.asyncio
async def test_unmocked_human_and_orange_object_preservation(client: AsyncClient):
    """Warm-tinted human portraits still pass; non-striped orange objects return NO_FACE_DETECTED."""
    headers = await _auth_headers(client, "tiger_preserve@example.com")

    # Warm-tinted portrait derived from valid human face fixture must still pass
    base_bytes = make_valid_face_bytes()
    human_bgr = cv2.imdecode(np.frombuffer(base_bytes, np.uint8), cv2.IMREAD_COLOR)
    warm_bgr = np.clip(human_bgr.astype(np.float32) * np.array([0.82, 1.0, 1.15]), 0, 255).astype(np.uint8)
    _, warm_enc = cv2.imencode(".jpg", warm_bgr, [int(cv2.IMWRITE_JPEG_QUALITY), 95])

    res_warm = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("warm_human.jpg", warm_enc.tobytes(), "image/jpeg")},
    )
    assert res_warm.status_code == 200
    assert res_warm.json()["quality_report"]["face_detected"] is True

    # Non-striped solid orange object with dark pedestal -> NO_FACE_DETECTED (not tiger)
    obj = np.full((500, 500, 3), (220, 220, 220), dtype=np.uint8)
    cv2.circle(obj, (250, 230), 130, (25, 130, 245), -1)
    cv2.rectangle(obj, (170, 370), (330, 440), (20, 20, 25), -1)
    _, obj_enc = cv2.imencode(".jpg", obj, [int(cv2.IMWRITE_JPEG_QUALITY), 95])
    res_obj = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("orange_cone.jpg", obj_enc.tobytes(), "image/jpeg")},
    )
    assert res_obj.status_code == 400
    assert res_obj.json()["detail"]["error_code"] == "NO_FACE_DETECTED"

    # Distant small human face still fails with FACE_TOO_SMALL
    res_small = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("small_human.jpg", make_small_face_bytes(), "image/jpeg")},
    )
    assert res_small.status_code == 400
    assert res_small.json()["detail"]["error_code"] == "FACE_TOO_SMALL"
