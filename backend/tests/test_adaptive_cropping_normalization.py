import io
import cv2
import numpy as np
import pytest
from PIL import Image
from httpx import AsyncClient
from sqlalchemy import func, select

from app.core.database import get_db
from app.main import app
from app.models.analysis import Analysis
from app.services.image_processor import ImageQualityError, image_processor
from app.services.skin_analyzer import skin_analyzer
from tests.test_dark_spots_regression import _generate_face_with_features
from tests.test_skin_scoring_calibration import _build_realistic_portrait


def _encode_jpeg(img: np.ndarray, quality: int = 95) -> bytes:
    buf = io.BytesIO()
    Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB)).save(buf, format="JPEG", quality=quality)
    return buf.getvalue()


async def _auth_headers(client: AsyncClient, email: str) -> dict:
    pw = "SecurePassword123!"
    await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": pw, "full_name": "Adaptive Tester"},
    )
    login = await client.post("/api/v1/auth/login", json={"email": email, "password": pw})
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def test_large_closeup_and_wide_offcenter_small_face_accepted():
    """
    Both large close-ups (~60%+ area) and smaller crisp faces photographed from farther away
    off-center (~2.1% area in 16:9/4:3 wide image) pass cleanly with adaptive square padding.
    """
    b600 = _generate_face_with_features(size=600, under_eye_chin_shadows=True)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)

    # 1. Large close-up (cropped moderately to full head ~500x500)
    closeup = cv2.resize(img600[70:530, 70:530], (500, 500), interpolation=cv2.INTER_LINEAR)
    rep_close, bgr_close, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(closeup), "closeup.jpg")
    res_close = skin_analyzer.analyze_facial_skin(bgr_close, rep_close.face_box, rep_close)
    assert rep_close.face_box.width >= 320
    assert rep_close.face_crop_box is not None
    assert res_close.quality_status == "PASSED"
    assert res_close.overall_score >= 85.0

    # 2. Crisp distant off-center face in 1600x900 (16:9) frame (~2.8% of total image area)
    wide = np.full((900, 1600, 3), 185, dtype=np.uint8)
    patch = cv2.resize(img600, (340, 340), interpolation=cv2.INTER_AREA)
    wide[120:460, 1080:1420] = patch  # placed far right (not centered in any guide!)
    rep_wide, bgr_wide, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(wide), "wide_offcenter.jpg")
    res_wide = skin_analyzer.analyze_facial_skin(bgr_wide, rep_wide.face_box, rep_wide)
    assert rep_wide.face_box.width >= 165
    assert (rep_wide.face_box.width * rep_wide.face_box.height) / (1600 * 900) < 0.04
    assert res_wide.quality_status == "PASSED"
    assert res_wide.overall_score >= 85.0


def test_different_aspect_ratios_preserve_geometry_without_stretching():
    """Tall portrait (450x900) and wide landscape (1400x700) preserve face aspect ratio into 256x256."""
    b600 = _generate_face_with_features(size=600, under_eye_chin_shadows=True)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)
    face_patch = cv2.resize(img600, (360, 360), interpolation=cv2.INTER_AREA)

    tall = np.full((900, 450, 3), 180, dtype=np.uint8)
    tall[240:600, 45:405] = face_patch
    rep_tall, bgr_tall, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(tall), "tall.jpg")
    res_tall = skin_analyzer.analyze_facial_skin(bgr_tall, rep_tall.face_box, rep_tall)

    wide = np.full((700, 1400, 3), 180, dtype=np.uint8)
    wide[170:530, 520:880] = face_patch
    rep_wide, bgr_wide, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(wide), "landscape.jpg")
    res_wide = skin_analyzer.analyze_facial_skin(bgr_wide, rep_wide.face_box, rep_wide)

    # Adaptive crop should keep near 1:1 square proportion & consistent metric scores
    assert abs(rep_tall.face_crop_box.width - rep_tall.face_crop_box.height) <= 2
    assert abs(rep_wide.face_crop_box.width - rep_wide.face_crop_box.height) <= 2
    assert abs(res_tall.overall_score - res_wide.overall_score) <= 3.0


def test_soft_smooth_skin_not_falsely_rejected_as_blurry():
    """Smooth-skinned portrait in soft diffused studio light (low global variance) passes validly."""
    soft = np.full((1000, 1000, 3), 175, dtype=np.uint8)
    cv2.ellipse(soft, (500, 500), (200, 260), 0, 0, 360, (152, 174, 218), -1)
    cv2.ellipse(soft, (420, 420), (38, 8), -6, 0, 360, (68, 65, 70), -1)
    cv2.ellipse(soft, (580, 420), (38, 8), 6, 0, 360, (68, 65, 70), -1)
    cv2.circle(soft, (420, 460), 18, (245, 245, 245), -1)
    cv2.circle(soft, (420, 460), 9, (48, 48, 48), -1)
    cv2.circle(soft, (580, 460), 18, (245, 245, 245), -1)
    cv2.circle(soft, (580, 460), 9, (48, 48, 48), -1)
    cv2.ellipse(soft, (500, 530), (18, 22), 0, 0, 360, (132, 148, 190), -1)
    cv2.ellipse(soft, (500, 610), (46, 15), 0, 0, 360, (118, 112, 192), -1)
    soft = cv2.GaussianBlur(soft, (5, 5), 1.0)

    # Global variance on soft studio background is near zero, yet face ROI features are resolved
    global_var = float(cv2.Laplacian(cv2.cvtColor(soft, cv2.COLOR_BGR2GRAY), cv2.CV_64F).var())
    assert global_var < 60.0

    rep, bgr, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(soft), "soft_smooth.jpg")
    res = skin_analyzer.analyze_facial_skin(bgr, rep.face_box, rep)
    assert rep.face_detected is True
    assert res.overall_score >= 85.0


@pytest.mark.parametrize(
    "bgr_tone",
    [
        (185.0, 205.0, 240.0),  # Fair I-II (bright)
        (135.0, 155.0, 198.0),  # Medium III (softer indoor light)
        (72.0, 105.0, 148.0),   # Brown V
        (50.0, 74.0, 112.0),    # Deep VI
    ],
)
def test_adaptive_normalization_across_lighting_and_skin_tones(bgr_tone):
    """Clear off-center faces across varied lighting & Fitzpatrick skin tones normalize and score cleanly."""
    b600 = _generate_face_with_features(size=600, base_bgr=bgr_tone, under_eye_chin_shadows=True)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)
    canvas = np.full((800, 1100, 3), 170, dtype=np.uint8)
    canvas[100:700, 350:950] = img600

    rep, bgr, _ = image_processor.validate_and_analyze_quality(_encode_jpeg(canvas), "tone.jpg")
    res = skin_analyzer.analyze_facial_skin(bgr, rep.face_box, rep)
    assert res.metrics["dark_spots"].score >= 85.0
    assert res.overall_score >= 85.0


def test_enlarged_low_res_face_and_genuine_blur_rejected():
    """Enlarged 96px/130px low-resolution thumbnails and defocused blur fail before analysis."""
    b600 = _generate_face_with_features(size=600)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)

    for low_sz in (96, 130):
        tiny = cv2.resize(img600, (low_sz, low_sz), interpolation=cv2.INTER_AREA)
        enlarged = cv2.resize(tiny, (1000, 1000), interpolation=cv2.INTER_LANCZOS4)
        with pytest.raises(ImageQualityError) as exc:
            image_processor.validate_and_analyze_quality(_encode_jpeg(enlarged), f"up_{low_sz}.jpg")
        assert exc.value.error_code == "IMAGE_BLURRY"

    defocus = cv2.GaussianBlur(img600, (15, 15), 4.0)
    with pytest.raises(ImageQualityError) as exc2:
        image_processor.validate_and_analyze_quality(_encode_jpeg(defocus), "defocus.jpg")
    assert exc2.value.error_code == "IMAGE_BLURRY"


def test_incomplete_cropped_forehead_chin_and_side_rejected_separately():
    """Cropped forehead, cropped chin, and cropped side faces raise distinct FACE_INCOMPLETE."""
    b600 = _generate_face_with_features(size=600)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)

    for label, sliced in [
        ("crop_forehead", img600[235:600, :]),
        ("crop_chin", img600[0:395, :]),
        ("crop_side", img600[:, 260:600]),
    ]:
        with pytest.raises(ImageQualityError) as exc:
            image_processor.validate_and_analyze_quality(_encode_jpeg(sliced), f"{label}.jpg")
        assert exc.value.error_code == "FACE_INCOMPLETE", f"{label} raised {exc.value.error_code}"


@pytest.mark.asyncio
async def test_upload_and_webcam_parity_overlays_and_db_protection(client: AsyncClient):
    """
    Verifies uploaded and camera-captured photos follow identical validation, adaptive cropping,
    overlay projection on off-center spotted faces, and rejected images never persist to DB.
    """
    headers = await _auth_headers(client, "adaptive.parity@example.com")
    b600 = _generate_face_with_features(size=600)
    img600 = cv2.imdecode(np.frombuffer(b600, np.uint8), cv2.IMREAD_COLOR)

    # 1. Invalid cropped chin scan fails 400 with FACE_INCOMPLETE and persists 0 records
    bad_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("webcam_bad.jpg", _encode_jpeg(img600[0:395, :]), "image/jpeg")},
    )
    assert bad_res.status_code == 400
    assert bad_res.json()["detail"]["error_code"] == "FACE_INCOMPLETE"

    hist_empty = await client.get("/api/v1/analysis/history", headers=headers)
    assert hist_empty.json()["total"] == 0

    db_gen = app.dependency_overrides[get_db]()
    db = await db_gen.__anext__()
    try:
        assert (await db.scalar(select(func.count(Analysis.id)))) == 0
    finally:
        await db_gen.aclose()

    # 2. Off-center wide spotted portrait (1200x800, face shifted right) preserves explainability overlays
    spots = [(-85, 25, 11), (-65, 55, 10), (80, 20, 12), (95, 50, 10)]
    b_spot = _generate_face_with_features(size=600, spot_specs=spots, under_eye_chin_shadows=True)
    spot_patch = cv2.resize(cv2.imdecode(np.frombuffer(b_spot, np.uint8), cv2.IMREAD_COLOR), (420, 420), interpolation=cv2.INTER_AREA)
    wide_spot = np.full((800, 1200, 3), 185, dtype=np.uint8)
    wide_spot[180:600, 680:1100] = spot_patch  # right half (x in 0.56..0.92 normalized)

    # Test with webcam-style filename as sent by Flutter Web camera capture
    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("webcam_1733000000.jpg", _encode_jpeg(wide_spot), "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_data = scan_res.json()
    expl = scan_data["explanation"]
    assert expl is not None

    # Normalized face box & Dark Spot overlays must stay accurately localized inside right half (x >= 0.50)
    face_norm = expl["image_quality"]["face_box_normalized"]
    assert face_norm["x"] >= 0.55

    ds_expl = next(m for m in expl["metrics"] if m["metric_key"] == "dark_spots")
    assert len(ds_expl["candidate_regions"]) >= 1
    for box in ds_expl["candidate_regions"]:
        assert 0.55 <= box["x"] <= 0.95
        assert 0.15 <= box["y"] <= 0.85

    # Verify history and formula consistency
    recomputed = round(sum(c["weight"] * c["score"] for c in expl["overall"]["contributions"]), 1)
    assert recomputed == scan_data["overall_score"]


@pytest.mark.asyncio
async def test_closeup_normal_distant_and_nonface_upload_validation(client: AsyncClient):
    """
    Ensures high-res/oversized close-ups filling most of the frame and EXIF-rotated portraits
    pass /upload with accurate decoded coords, while genuinely distant small faces reject as
    FACE_TOO_SMALL and non-faces reject as NO_FACE_DETECTED.
    """
    headers = await _auth_headers(client, "closeup.validation@example.com")
    rng = np.random.default_rng(11)

    b1600 = _build_realistic_portrait(size=1600, mode="clear")
    img1600 = cv2.imdecode(np.frombuffer(b1600, np.uint8), cv2.IMREAD_COLOR)
    # Subtle natural skin texture so crisp close-ups exceed blur thresholds reliably
    textured1600 = np.clip(img1600.astype(np.float32) + rng.normal(0, 3.0, img1600.shape), 0, 255).astype(np.uint8)

    # 1. Normal full-face portrait (600x800)
    normal_patch = cv2.resize(textured1600, (600, 600), interpolation=cv2.INTER_AREA)
    normal_portrait = np.full((800, 600, 3), 185, dtype=np.uint8)
    normal_portrait[100:700, 0:600] = normal_patch
    r_norm = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("normal.jpg", _encode_jpeg(normal_portrait), "image/jpeg")},
    )
    assert r_norm.status_code == 200
    qr_norm = r_norm.json()["quality_report"]
    assert qr_norm["width"] == 600 and qr_norm["height"] == 800
    assert qr_norm["face_box"]["width"] >= 220

    # 2. Oversized close-up portrait where the face fills most of the frame (~1280x1400 crop)
    closeup = textured1600[140:1420, 200:1400]  # 1200x1280 tight close-up
    r_close = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("closeup.jpg", _encode_jpeg(closeup), "image/jpeg")},
    )
    assert r_close.status_code == 200, r_close.text
    qr_close = r_close.json()["quality_report"]
    assert qr_close["detector_used"] == "OpenCV YuNet CNN"
    assert (qr_close["face_box"]["width"] * qr_close["face_box"]["height"]) / (qr_close["width"] * qr_close["height"]) >= 0.40

    # 3. EXIF-rotated close-up (Orientation=6 -> 900x1280 vertical decoded coords)
    rot_arr = cv2.rotate(textured1600[160:1440, 250:1150], cv2.ROTATE_90_COUNTERCLOCKWISE)
    pil_rot = Image.fromarray(cv2.cvtColor(rot_arr, cv2.COLOR_BGR2RGB))
    exif = pil_rot.getexif()
    exif[0x0112] = 6
    buf_exif = io.BytesIO()
    pil_rot.save(buf_exif, format="JPEG", quality=95, exif=exif)
    r_exif = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("exif_closeup.jpg", buf_exif.getvalue(), "image/jpeg")},
    )
    assert r_exif.status_code == 200, r_exif.text
    qr_exif = r_exif.json()["quality_report"]
    assert qr_exif["width"] == 900 and qr_exif["height"] == 1280
    assert qr_exif["face_box"]["width"] >= 500

    # 4. Genuinely distant small face in 2000x1500 frame -> still rejects as FACE_TOO_SMALL
    distant = np.full((1500, 2000, 3), 185, dtype=np.uint8)
    distant[640:860, 890:1110] = cv2.resize(img1600, (220, 220), interpolation=cv2.INTER_AREA)
    distant = np.clip(distant.astype(np.float32) + rng.normal(0, 3.5, distant.shape), 0, 255).astype(np.uint8)
    r_dist = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("distant.jpg", _encode_jpeg(distant), "image/jpeg")},
    )
    assert r_dist.status_code == 400
    assert r_dist.json()["detail"]["error_code"] == "FACE_TOO_SMALL"

    # 5. Non-face geometric image -> rejects as NO_FACE_DETECTED
    obj = np.full((600, 600, 3), 185, dtype=np.uint8)
    cv2.rectangle(obj, (150, 150), (450, 450), (70, 120, 175), -1)
    obj = np.clip(obj.astype(np.float32) + rng.normal(0, 4.0, obj.shape), 0, 255).astype(np.uint8)
    r_obj = await client.post(
        "/api/v1/analysis/upload",
        headers=headers,
        files={"file": ("object.jpg", _encode_jpeg(obj), "image/jpeg")},
    )
    assert r_obj.status_code == 400
    assert r_obj.json()["detail"]["error_code"] == "NO_FACE_DETECTED"


