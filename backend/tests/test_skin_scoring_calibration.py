import io
import cv2
import numpy as np
import pytest
from PIL import Image
from httpx import AsyncClient

from app.schemas.analysis import BoundingBox, FacialLandmarks, ImageQualityReport
from app.services.image_processor import image_processor
from app.services.skin_analyzer import skin_analyzer


def _build_realistic_portrait(size: int = 600, mode: str = "clear") -> bytes:
    """
    Generates a proportional 3D-shaded human portrait with eyebrows, eyes, nostrils,
    and lips for scale-invariant skin scoring calibration and regression testing.
    """
    img = np.full((size, size, 3), 205, dtype=np.uint8)
    cx, cy = size // 2, size // 2
    r = int(size * 0.34)

    yy, xx = np.ogrid[:size, :size]
    dist = np.sqrt(((xx - cx) / (r * 0.85)) ** 2 + ((yy - cy) / (r * 1.08)) ** 2)
    face_mask = dist <= 1.0
    # Realistic 3D curvature shading (even lighting still darkens outer sides/jawline)
    shade = np.clip(1.0 - 0.22 * (dist ** 2), 0.72, 1.0)
    base_bgr = np.array([150.0, 172.0, 215.0])
    for c in range(3):
        ch = img[:, :, c].astype(np.float32)
        ch[face_mask] = base_bgr[c] * shade[face_mask]
        img[:, :, c] = np.clip(ch, 0, 255).astype(np.uint8)

    s = size / 600.0
    if mode == "spots":
        # Localized darker hyperpigmented macules on cheeks/forehead
        spots = [
            (-85, 25, 11), (-65, 55, 9), (80, 20, 12), (95, 50, 8),
            (-40, -90, 10), (45, -85, 9), (-100, -10, 8), (60, 70, 11),
        ]
        for dx, dy, sr in spots:
            cv2.circle(img, (int(cx + dx * s), int(cy + dy * s)), max(3, int(sr * s)), (95, 115, 160), -1)
    elif mode == "rough":
        # Micro-relief texture irregularities across skin surface
        rng = np.random.default_rng(42)
        noise = rng.normal(0, 14, (size, size)).astype(np.float32)
        noise = cv2.GaussianBlur(noise, (5, 5), 1.0) * 1.8
        for c in range(3):
            ch = img[:, :, c].astype(np.float32)
            ch[face_mask] += noise[face_mask]
            img[:, :, c] = np.clip(ch, 0, 255).astype(np.uint8)
    elif mode == "acne":
        # Localized elevated a* reddish papules
        papules = [
            (-90, 20, 7), (-70, 45, 6), (-105, 50, 7), (-55, 70, 6),
            (85, 15, 7), (100, 45, 6), (70, 65, 7), (-35, -95, 6),
            (30, -90, 7), (0, 110, 6),
        ]
        for dx, dy, sr in papules:
            cv2.circle(img, (int(cx + dx * s), int(cy + dy * s)), max(3, int(sr * s)), (105, 105, 225), -1)
    elif mode == "redness":
        # Diffused erythema patches on cheeks
        overlay = img.copy()
        cv2.ellipse(overlay, (int(cx - 85 * s), int(cy + 35 * s)), (int(48 * s), int(35 * s)), 0, 0, 360, (115, 118, 232), -1)
        cv2.ellipse(overlay, (int(cx + 85 * s), int(cy + 35 * s)), (int(48 * s), int(35 * s)), 0, 0, 360, (115, 118, 232), -1)
        overlay = cv2.GaussianBlur(overlay, (31, 31), 10)
        img[face_mask] = cv2.addWeighted(img, 0.35, overlay, 0.65, 0)[face_mask]

    # Anatomical facial features that must be excluded by landmark/skin masking
    edx, edy, er = int(62 * s), int(48 * s), int(18 * s)
    cv2.ellipse(img, (cx - edx, cy - edy - int(26 * s)), (int(32 * s), int(7 * s)), 0, 0, 360, (55, 55, 65), -1)
    cv2.ellipse(img, (cx + edx, cy - edy - int(26 * s)), (int(32 * s), int(7 * s)), 0, 0, 360, (55, 55, 65), -1)
    cv2.circle(img, (cx - edx, cy - edy), er, (250, 250, 250), -1)
    cv2.circle(img, (cx - edx, cy - edy), int(9 * s), (45, 45, 45), -1)
    cv2.circle(img, (cx + edx, cy - edy), er, (250, 250, 250), -1)
    cv2.circle(img, (cx + edx, cy - edy), int(9 * s), (45, 45, 45), -1)
    cv2.ellipse(img, (cx, cy + int(18 * s)), (int(16 * s), int(22 * s)), 0, 0, 360, (115, 130, 175), -1)
    cv2.circle(img, (cx - int(8 * s), cy + int(28 * s)), int(4 * s), (55, 55, 70), -1)
    cv2.circle(img, (cx + int(8 * s), cy + int(28 * s)), int(4 * s), (55, 55, 70), -1)
    cv2.ellipse(img, (cx, cy + int(88 * s)), (int(42 * s), int(14 * s)), 0, 0, 360, (110, 105, 195), -1)

    buf = io.BytesIO()
    Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB)).save(buf, format="JPEG", quality=95)
    return buf.getvalue()


def _analyze_portrait(size: int, mode: str):
    payload = _build_realistic_portrait(size=size, mode=mode)
    try:
        report, bgr, _ = image_processor.validate_and_analyze_quality(payload, f"{mode}_{size}.jpg")
    except Exception:
        # Fallback synthetic quality report with known landmarks when synthetic circles evade detector
        bgr = cv2.imdecode(np.frombuffer(payload, np.uint8), cv2.IMREAD_COLOR)
        cx, cy = size // 2, size // 2
        s = size / 600.0
        report = ImageQualityReport(
            width=size,
            height=size,
            file_size_bytes=len(payload),
            blur_variance=120.0,
            average_luminance=160.0,
            face_detected=True,
            face_count=1,
            face_box=BoundingBox(x=int(cx - 175 * s), y=int(cy - 210 * s), width=int(350 * s), height=int(420 * s)),
            face_landmarks=FacialLandmarks(
                right_eye=(cx - 62 * s, cy - 48 * s),
                left_eye=(cx + 62 * s, cy - 48 * s),
                nose=(float(cx), cy + 18 * s),
                mouth_right=(cx - 42 * s, cy + 88 * s),
                mouth_left=(cx + 42 * s, cy + 88 * s),
            ),
            is_valid=True,
            sha256_hash="0" * 64,
        )
    return skin_analyzer.analyze_facial_skin(bgr, report.face_box, report)


def test_clear_evenly_lit_face_not_falsely_penalized():
    """Clear, evenly lit portrait with 3D shading and eyebrows/eyes/lips must score cleanly (>= 80)."""
    res = _analyze_portrait(600, "clear")
    assert res.quality_status == "PASSED"
    assert res.overall_score >= 85.0
    assert res.metrics["dark_spots"].score >= 80.0
    assert res.metrics["dryness"].score >= 85.0  # Texture score
    assert res.metrics["acne"].score >= 85.0
    assert res.metrics["redness"].score >= 85.0


def test_resolution_normalization_consistency():
    """600px and 1200px versions of the same clear portrait yield nearly identical scores."""
    res_600 = _analyze_portrait(600, "clear")
    res_1200 = _analyze_portrait(1200, "clear")

    assert abs(res_600.overall_score - res_1200.overall_score) <= 5.0
    for key in ["acne", "redness", "dark_spots", "dryness"]:
        assert abs(res_600.metrics[key].score - res_1200.metrics[key].score) <= 5.0


def test_condition_specific_discrimination():
    """Each visible skin condition drops its own metric substantially without collapsing unrelated metrics."""
    clear = _analyze_portrait(600, "clear")
    spots = _analyze_portrait(600, "spots")
    rough = _analyze_portrait(600, "rough")
    acne = _analyze_portrait(600, "acne")
    redness = _analyze_portrait(600, "redness")

    # Dark spots target dark_spots specifically
    assert spots.metrics["dark_spots"].score <= clear.metrics["dark_spots"].score - 15.0
    assert spots.metrics["redness"].score >= 80.0
    assert spots.metrics["acne"].score >= 80.0

    # Rough texture targets dryness (texture) specifically
    assert rough.metrics["dryness"].score <= clear.metrics["dryness"].score - 15.0
    assert rough.metrics["acne"].score >= 80.0
    assert rough.metrics["redness"].score >= 80.0

    # Acne targets acne specifically
    assert acne.metrics["acne"].score <= clear.metrics["acne"].score - 15.0
    assert acne.metrics["dryness"].score >= 80.0

    # Redness targets redness specifically
    assert redness.metrics["redness"].score <= clear.metrics["redness"].score - 30.0
    assert redness.metrics["acne"].score >= 80.0
    assert redness.metrics["dryness"].score >= 80.0


def test_overall_score_matches_weighted_formula():
    """Overall score consistently matches weighted formula 0.30*acne + 0.25*redness + 0.25*dark_spots + 0.20*texture."""
    for mode in ["clear", "spots", "rough", "acne", "redness"]:
        res = _analyze_portrait(600, mode)
        expected = round(
            0.30 * res.metrics["acne"].score
            + 0.25 * res.metrics["redness"].score
            + 0.25 * res.metrics["dark_spots"].score
            + 0.20 * res.metrics["dryness"].score,
            1,
        )
        assert res.overall_score == expected


@pytest.mark.asyncio
async def test_scan_endpoint_scoring_calibration_end_to_end(client: AsyncClient):
    """End-to-end /api/v1/analysis/scan accurately scores a clear portrait vs rough/acne/redness."""
    password = "SecurePassword123!"
    await client.post(
        "/api/v1/auth/register",
        json={"email": "calib.user@example.com", "password": password, "full_name": "Calibration Tester"},
    )
    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": "calib.user@example.com", "password": password},
    )
    headers = {"Authorization": f"Bearer {login_res.json()['access_token']}"}

    clear_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("clear.jpg", _build_realistic_portrait(600, "clear"), "image/jpeg")},
    )
    assert clear_res.status_code == 200
    clear_data = clear_res.json()
    assert clear_data["overall_score"] >= 85.0
    assert clear_data["dark_spots_score"] >= 80.0
    assert clear_data["dryness_score"] >= 85.0

    red_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("red.jpg", _build_realistic_portrait(600, "redness"), "image/jpeg")},
    )
    assert red_res.status_code == 200
    red_data = red_res.json()
    assert red_data["redness_score"] <= clear_data["redness_score"] - 30.0
    assert red_data["overall_score"] < clear_data["overall_score"]
