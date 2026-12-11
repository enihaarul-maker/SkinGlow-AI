import io
import cv2
import numpy as np
import pytest
from PIL import Image

from app.schemas.analysis import BoundingBox, FacialLandmarks, ImageQualityReport
from app.services.image_processor import image_processor
from app.services.skin_analyzer import skin_analyzer


def _generate_face_with_features(
    size: int = 600,
    base_bgr: tuple[float, float, float] = (148.0, 170.0, 215.0),
    hairline: bool = False,
    thick_brows: bool = False,
    heavy_nose_jaw_shadows: bool = False,
    under_eye_chin_shadows: bool = False,
    spot_specs: list[tuple[int, int, int]] | None = None,
) -> bytes:
    """
    Deterministic portrait builder isolating hairline, eyebrow, under-eye, nose,
    jawline shadows, Fitzpatrick skin tones, and genuine pigmentation spots.
    """
    img = np.full((size, size, 3), 205, dtype=np.uint8)
    cx, cy = size // 2, size // 2
    r = int(size * 0.34)
    yy, xx = np.ogrid[:size, :size]
    dist = np.sqrt(((xx - cx) / (r * 0.85)) ** 2 + ((yy - cy) / (r * 1.08)) ** 2)
    face_mask = dist <= 1.0

    # Natural 3D contour gradient
    shade = np.clip(1.0 - 0.24 * (dist ** 2), 0.68, 1.0)
    base = np.array(base_bgr, dtype=np.float32)
    for c in range(3):
        ch = img[:, :, c].astype(np.float32)
        ch[face_mask] = base[c] * shade[face_mask]
        img[:, :, c] = np.clip(ch, 0, 255).astype(np.uint8)

    s = size / 600.0
    scale_l = float(np.mean(base) / 178.0)
    shade_layer = np.zeros((size, size), dtype=np.float32)

    if under_eye_chin_shadows:
        cv2.ellipse(shade_layer, (int(cx - 60 * s), int(cy - 22 * s)), (int(36 * s), int(12 * s)), -8, 0, 180, -24.0 * scale_l, 6)
        cv2.ellipse(shade_layer, (int(cx + 60 * s), int(cy - 22 * s)), (int(36 * s), int(12 * s)), 8, 0, 180, -24.0 * scale_l, 6)
        cv2.ellipse(shade_layer, (cx, int(cy + 114 * s)), (int(34 * s), int(8 * s)), 0, 0, 180, -25.0 * scale_l, max(2, int(6 * s)))

    if heavy_nose_jaw_shadows:
        # Deep nasal alar wing / nasolabial fold + outer jawline shadow band
        cv2.ellipse(shade_layer, (cx, cy + int(22 * s)), (int(26 * s), int(24 * s)), 0, 0, 360, -28.0 * scale_l, max(3, int(8 * s)))
        cv2.line(shade_layer, (int(cx - 24 * s), int(cy + 20 * s)), (int(cx - 56 * s), int(cy + 78 * s)), -22.0 * scale_l, max(2, int(6 * s)))
        cv2.line(shade_layer, (int(cx + 24 * s), int(cy + 20 * s)), (int(cx + 56 * s), int(cy + 78 * s)), -22.0 * scale_l, max(2, int(6 * s)))
        cv2.ellipse(shade_layer, (cx, cy), (int(r * 0.84), int(r * 1.07)), 0, 0, 360, -32.0 * scale_l, max(6, int(18 * s)))

    shade_layer = cv2.GaussianBlur(shade_layer, (15, 15), 4.0)
    for c in range(3):
        ch = img[:, :, c].astype(np.float32)
        ch[face_mask] += shade_layer[face_mask]
        img[:, :, c] = np.clip(ch, 0, 255).astype(np.uint8)

    if spot_specs:
        # Realistic hyperpigmentation (moderate local melanin darkening, proportional to skin tone)
        spot_col = tuple(int(max(10, ch * 0.62)) for ch in base_bgr)
        for dx, dy, sr in spot_specs:
            cv2.circle(img, (int(cx + dx * s), int(cy + dy * s)), max(3, int(sr * s)), spot_col, -1)

    if hairline:
        for hx in range(int(cx - 120 * s), int(cx + 125 * s), int(16 * s)):
            cv2.line(img, (hx, int(cy - 208 * s)), (hx + int(8 * s), int(cy - 150 * s)), (48, 45, 48), max(2, int(5 * s)))

    edx, edy, er = int(62 * s), int(48 * s), int(18 * s)
    brow_rx = int((46 if thick_brows else 36) * s)
    brow_ry = int((10 if thick_brows else 7) * s)
    cv2.ellipse(img, (cx - edx - int(6 * s), cy - edy - int(28 * s)), (brow_rx, brow_ry), -8, 0, 360, (52, 48, 54), -1)
    cv2.ellipse(img, (cx + edx + int(6 * s), cy - edy - int(28 * s)), (brow_rx, brow_ry), 8, 0, 360, (52, 48, 54), -1)

    cv2.circle(img, (cx - edx, cy - edy), er, (250, 250, 250), -1)
    cv2.circle(img, (cx - edx, cy - edy), int(9 * s), (45, 45, 45), -1)
    cv2.circle(img, (cx + edx, cy - edy), er, (250, 250, 250), -1)
    cv2.circle(img, (cx + edx, cy - edy), int(9 * s), (45, 45, 45), -1)

    nose_col = tuple(int(c * 0.78) for c in base_bgr)
    cv2.ellipse(img, (cx, cy + int(18 * s)), (int(18 * s), int(24 * s)), 0, 0, 360, nose_col, -1)
    cv2.circle(img, (cx - int(11 * s), cy + int(28 * s)), int(5 * s), (45, 45, 55), -1)
    cv2.circle(img, (cx + int(11 * s), cy + int(28 * s)), int(5 * s), (45, 45, 55), -1)
    cv2.ellipse(img, (cx, cy + int(88 * s)), (int(46 * s), int(15 * s)), 0, 0, 360, (110, 105, 195), -1)

    buf = io.BytesIO()
    Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB)).save(buf, format="JPEG", quality=92)
    return buf.getvalue()


def _run_skin_analysis(payload: bytes):
    try:
        rep, bgr, _ = image_processor.validate_and_analyze_quality(payload, "test.jpg")
    except Exception:
        bgr = cv2.imdecode(np.frombuffer(payload, np.uint8), cv2.IMREAD_COLOR)
        h, w = bgr.shape[:2]
        rep = ImageQualityReport(
            width=w,
            height=h,
            file_size_bytes=len(payload),
            blur_variance=120.0,
            average_luminance=float(np.mean(cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY))),
            face_detected=True,
            face_count=1,
            face_box=BoundingBox(x=125, y=90, width=350, height=420),
            face_landmarks=FacialLandmarks(
                right_eye=(238.0, 252.0),
                left_eye=(362.0, 252.0),
                nose=(300.0, 318.0),
                mouth_right=(258.0, 388.0),
                mouth_left=(342.0, 388.0),
            ),
            is_valid=True,
            sha256_hash="0" * 64,
        )
    return skin_analyzer.analyze_facial_skin(bgr, rep.face_box, rep)


def test_clear_skin_with_natural_facial_shadows():
    """Clear skin with natural under-eye, chin, and 3D lighting contours does not get penalized."""
    payload = _generate_face_with_features(under_eye_chin_shadows=True)
    res = _run_skin_analysis(payload)
    assert res.metrics["dark_spots"].score >= 85.0
    assert res.metrics["acne"].score >= 85.0
    assert res.metrics["redness"].score >= 85.0
    assert res.metrics["dryness"].score >= 85.0


def test_hairline_and_eyebrow_shadows_excluded():
    """Forehead hairline strands and wide arched eyebrow tails do not create Dark Spots false positives."""
    payload = _generate_face_with_features(hairline=True, thick_brows=True)
    res = _run_skin_analysis(payload)
    assert res.metrics["dark_spots"].score >= 85.0


def test_nose_and_jawline_shadows_excluded():
    """Nostril/alar shadows, nasolabial folds, and outer jawline shading do not score as pigmentation."""
    payload = _generate_face_with_features(heavy_nose_jaw_shadows=True)
    res = _run_skin_analysis(payload)
    assert res.metrics["dark_spots"].score >= 85.0


def test_genuine_small_and_medium_pigmentation_spots_detected():
    """Genuine small freckles (6-7px) and medium macules (10-13px) drop Dark Spots accurately."""
    small_spots = [(-85, 25, 6), (-65, 55, 6), (80, 20, 6), (95, 50, 7), (-35, -90, 6), (40, -85, 6)]
    medium_spots = [
        (-85, 25, 11), (-65, 55, 10), (80, 20, 12), (95, 50, 10),
        (-40, -90, 10), (45, -85, 10), (-100, -10, 11), (60, 65, 12),
    ]

    clear_res = _run_skin_analysis(_generate_face_with_features(under_eye_chin_shadows=True))
    small_res = _run_skin_analysis(_generate_face_with_features(spot_specs=small_spots))
    medium_res = _run_skin_analysis(_generate_face_with_features(spot_specs=medium_spots))

    assert small_res.metrics["dark_spots"].score <= clear_res.metrics["dark_spots"].score - 15.0
    assert medium_res.metrics["dark_spots"].score <= 55.0
    # Unrelated metrics stay stable
    assert small_res.metrics["acne"].score >= 85.0
    assert medium_res.metrics["redness"].score >= 85.0


@pytest.mark.parametrize(
    "skin_name,bgr_tone",
    [
        ("Fair I-II", (185.0, 205.0, 240.0)),
        ("Medium III", (148.0, 170.0, 215.0)),
        ("Olive IV", (108.0, 145.0, 195.0)),
        ("Brown V", (72.0, 105.0, 148.0)),
        ("Deep VI", (50.0, 74.0, 112.0)),
    ],
)
def test_different_skin_tones_fairly_scored_and_sensitive(skin_name, bgr_tone):
    """
    Clear skin scores cleanly across Fitzpatrick I-VI without dark-skin bias, and genuine
    spots remain detectable even on darker skin tones (no fixed L* cutoff rejecting dark skin).
    """
    spots = [(-85, 25, 10), (-65, 55, 9), (80, 20, 11), (95, 50, 9), (-40, -90, 10), (45, -85, 9)]

    clear_res = _run_skin_analysis(
        _generate_face_with_features(
            base_bgr=bgr_tone,
            hairline=True,
            thick_brows=True,
            heavy_nose_jaw_shadows=True,
            under_eye_chin_shadows=True,
        )
    )
    spotted_res = _run_skin_analysis(
        _generate_face_with_features(
            base_bgr=bgr_tone,
            under_eye_chin_shadows=True,
            spot_specs=spots,
        )
    )

    assert clear_res.metrics["dark_spots"].score >= 85.0, f"{skin_name} clear failed: {clear_res.metrics['dark_spots'].score}"
    assert spotted_res.metrics["dark_spots"].score <= 70.0, f"{skin_name} spot detection failed: {spotted_res.metrics['dark_spots'].score}"
    assert spotted_res.metrics["dark_spots"].score <= clear_res.metrics["dark_spots"].score - 20.0


def test_specular_highlights_and_nasolabial_pores_not_classified_as_dark_spots():
    """
    Specular highlights on forehead/cheeks, strong nasolabial folds, and fine surface pores
    on clear skin must not inflate local bg_l or trigger false-positive dark spots.
    """
    payload = _generate_face_with_features(heavy_nose_jaw_shadows=True, under_eye_chin_shadows=True)
    bgr = cv2.imdecode(np.frombuffer(payload, np.uint8), cv2.IMREAD_COLOR)
    cx, cy = 300, 300

    # Add glossy forehead & cheekbone specular highlights
    highlight_layer = np.zeros((600, 600), dtype=np.float32)
    cv2.ellipse(highlight_layer, (cx, cy - 115), (42, 18), 0, 0, 360, 48.0, -1)
    cv2.ellipse(highlight_layer, (cx - 72, cy + 12), (24, 14), -12, 0, 360, 42.0, -1)
    cv2.ellipse(highlight_layer, (cx + 72, cy + 12), (24, 14), 12, 0, 360, 42.0, -1)
    highlight_layer = cv2.GaussianBlur(highlight_layer, (19, 19), 5.0)
    bgr_f = bgr.astype(np.float32)
    for c in range(3):
        bgr_f[:, :, c] = np.clip(bgr_f[:, :, c] + highlight_layer, 0, 255)

    # Add subtle natural 1-2px micro-pores across cheek skin
    rng = np.random.default_rng(7)
    for _ in range(90):
        px = int(cx + rng.choice([-1, 1]) * rng.integers(55, 115))
        py = int(cy + rng.integers(5, 85))
        pore_color = tuple(float(v) for v in (bgr_f[py, px] * 0.86))
        cv2.circle(bgr_f, (px, py), 1, pore_color, -1)

    buf = io.BytesIO()
    Image.fromarray(cv2.cvtColor(bgr_f.astype(np.uint8), cv2.COLOR_BGR2RGB)).save(buf, format="JPEG", quality=92)
    res = _run_skin_analysis(buf.getvalue())

    assert res.metrics["dark_spots"].score >= 85.0
    assert res.metrics["dark_spots"].severity_level <= 0.15


def test_partial_skin_mask_occlusion_does_not_saturate_dark_spots_to_floor():
    """
    When facial hair/shadows trim ds_skin_pixels down (~5,000 px), effective denominator
    stabilization and contrast weighting prevent moderate variance from hitting score = 25.0.
    """
    # Simulate dense lower-face beard/stubble shading reducing valid segmented skin pixels
    payload = _generate_face_with_features(heavy_nose_jaw_shadows=True)
    bgr = cv2.imdecode(np.frombuffer(payload, np.uint8), cv2.IMREAD_COLOR)
    cx, cy = 300, 300
    cv2.ellipse(bgr, (cx, cy + 105), (125, 78), 0, 0, 180, (48, 44, 46), -1)
    # Add 2 mild borderline tonal patches on upper cheeks (subtle anatomical shadow variation)
    cv2.ellipse(bgr, (cx - 82, cy + 32), (10, 7), 10, 0, 360, (124, 144, 186), -1)
    cv2.ellipse(bgr, (cx + 82, cy + 32), (10, 7), -10, 0, 360, (124, 144, 186), -1)

    buf = io.BytesIO()
    Image.fromarray(cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)).save(buf, format="JPEG", quality=92)
    res = _run_skin_analysis(buf.getvalue())

    assert res.metrics["dark_spots"].score >= 70.0
    assert res.metrics["dark_spots"].severity_level < 0.5


def test_dark_spots_score_formula_bounds_and_acne_redness_texture_untouched():
    """
    Verifies effective Dark Spots score bounds [25.0, 95.0] (severity 0 -> 95.0, severity 1 -> 25.0)
    and ensures unrelated clear-skin scores remain stable.
    """
    clear_res = _run_skin_analysis(_generate_face_with_features())
    assert clear_res.metrics["dark_spots"].score == 95.0
    assert clear_res.metrics["dark_spots"].severity_level == 0.0

    # Extreme dense hyperpigmentation macules must drive score toward floor without crossing 25.0
    dense_spots = [
        (-105, -20, 14), (-75, -15, 14), (-45, -90, 14), (45, -90, 14),
        (-95, 20, 15), (-68, 48, 15), (-95, 70, 14), (80, 15, 15),
        (105, 45, 15), (72, 65, 15), (0, -105, 14), (-22, -70, 13),
        (25, -68, 13), (-55, 85, 13), (52, 85, 13), (112, -15, 13),
        (-112, 10, 13), (90, -25, 13),
    ]
    heavy_res = _run_skin_analysis(_generate_face_with_features(spot_specs=dense_spots))
    ds = heavy_res.metrics["dark_spots"]
    assert 25.0 <= ds.score <= 45.0
    assert 0.0 <= ds.severity_level <= 1.0
    assert ds.score == round(95.0 - (ds.severity_level * 70.0), 1) or abs(
        ds.score - round(95.0 - (ds.severity_level * 70.0), 1)
    ) <= 0.1
    assert clear_res.metrics["acne"].score >= 85.0
    assert clear_res.metrics["redness"].score >= 85.0
    assert clear_res.metrics["dryness"].score >= 85.0

