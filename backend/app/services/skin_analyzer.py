from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple
import cv2
import numpy as np

from app.core.config import settings
from app.schemas.analysis import (
    AnalysisExplanation,
    BoundingBox,
    FacialLandmarks,
    ImageQualityExplanation,
    ImageQualityReport,
    MetricExplanation,
    NormalizedRegionBox,
    OverallScoreExplanation,
)

CANONICAL_FACE_SIZE = 256
METRIC_WEIGHTS = {
    "acne": 0.30,
    "redness": 0.25,
    "dark_spots": 0.25,
    "dryness": 0.20,
}


@dataclass
class ConditionMetricResult:
    condition_name: str
    score: float             # 0.0 to 100.0 (Higher represents clearer/smoother/calmer skin)
    severity_level: float    # 0.0 to 1.0 (Estimated relative anomaly intensity)
    confidence: float        # 0.0 to 1.0 (Measurable confidence)


@dataclass
class SkinAnalysisResult:
    overall_score: float
    confidence_score: float
    quality_status: str       # "PASSED" or "LOW_CONFIDENCE"
    metrics: Dict[str, ConditionMetricResult]
    advisory_notes: Optional[str] = None
    explanation: Optional[AnalysisExplanation] = None
    disclaimer: str = (
        "Educational and cosmetic indicators only. These experimental image-processing "
        "heuristics do not measure clinical disease severity or stratum corneum hydration, "
        "and do not constitute medical diagnosis or advice."
    )


class SkinAnalyzer:
    """
    Explainable, lightweight computer vision service for extracting cosmetic skin indicators.
    Normalizes detected faces to a canonical resolution, excludes non-skin facial features
    (eyes, eyebrows, nostrils, lips, hairline) via landmark geometry, and applies localized
    contrast & texture filtering.
    """

    def analyze_facial_skin(
        self,
        bgr_image: np.ndarray,
        face_box: Optional[BoundingBox],
        quality_report: ImageQualityReport,
    ) -> SkinAnalysisResult:
        """
        Analyzes the facial skin region for four experimental cosmetic indicators.
        """
        img_h, img_w = bgr_image.shape[:2]

        # 1. Isolate Adaptive Padded Face Region (forehead, cheeks, chin, jawline wherever visible)
        if face_box is not None:
            crop_box = getattr(quality_report, "face_crop_box", None)
            if crop_box is None:
                crop_box = self._compute_adaptive_crop_box(face_box, img_w, img_h)
            x1 = max(0, crop_box.x)
            y1 = max(0, crop_box.y)
            x2 = min(img_w, crop_box.x + crop_box.width)
            y2 = min(img_h, crop_box.y + crop_box.height)
            face_roi = bgr_image[y1:y2, x1:x2].copy()
            orig_face_area = face_box.width * face_box.height
            min_face_dim = min(face_box.width, face_box.height)
        else:
            x1, y1 = 0, 0
            x2, y2 = img_w, img_h
            face_roi = bgr_image.copy()
            orig_face_area = img_h * img_w
            min_face_dim = min(img_w, img_h)

        src_h, src_w = face_roi.shape[:2]

        # 2. Aspect-Ratio-Preserving Resize to 256x256 Canonical Analysis Canvas
        scale = CANONICAL_FACE_SIZE / float(max(1, max(src_w, src_h)))
        new_w = max(1, min(CANONICAL_FACE_SIZE, int(round(src_w * scale))))
        new_h = max(1, min(CANONICAL_FACE_SIZE, int(round(src_h * scale))))
        interp = cv2.INTER_AREA if scale < 1.0 else cv2.INTER_LINEAR
        resized_roi = cv2.resize(face_roi, (new_w, new_h), interpolation=interp)

        pad_x_c = (CANONICAL_FACE_SIZE - new_w) // 2
        pad_y_c = (CANONICAL_FACE_SIZE - new_h) // 2
        canonical_roi = np.zeros((CANONICAL_FACE_SIZE, CANONICAL_FACE_SIZE, 3), dtype=np.uint8)
        canonical_roi[pad_y_c : pad_y_c + new_h, pad_x_c : pad_x_c + new_w] = resized_roi

        valid_crop_mask = np.zeros((CANONICAL_FACE_SIZE, CANONICAL_FACE_SIZE), dtype=np.uint8)
        valid_crop_mask[pad_y_c : pad_y_c + new_h, pad_x_c : pad_x_c + new_w] = 255

        scaled_face_box: Optional[Tuple[float, float, float, float]] = None
        if face_box is not None and scale > 0:
            scaled_face_box = (
                pad_x_c + (face_box.x - x1) * scale,
                pad_y_c + (face_box.y - y1) * scale,
                face_box.width * scale,
                face_box.height * scale,
            )

        # Project 5-point landmarks uniformly into canonical 256x256 coordinates
        scaled_landmarks = self._scale_landmarks(
            getattr(quality_report, "face_landmarks", None),
            x1,
            y1,
            scale,
            pad_x_c,
            pad_y_c,
        )

        # 3. Mild bounded lighting color-constancy normalization (computed strictly over valid crop pixels)
        normalized_roi = self._apply_bounded_white_balance(canonical_roi, valid_crop_mask)

        # 4. Feature-exclusion mask (excludes eyebrows, eyes, nostrils, lips, hairline)
        exclusion_mask = self._build_feature_exclusion_mask(
            CANONICAL_FACE_SIZE,
            CANONICAL_FACE_SIZE,
            scaled_landmarks,
            scaled_face_box,
        )

        # 5. Adaptive Multi-Space Skin Segmentation (YCbCr + HSV) intersected with valid face zones
        raw_skin_mask = self._segment_skin_multispace(normalized_roi)
        skin_mask = cv2.bitwise_and(cv2.bitwise_and(raw_skin_mask, exclusion_mask), valid_crop_mask)
        skin_pixel_count = int(np.count_nonzero(skin_mask))

        # Interior skin mask (eroded 2 px) prevents residual feature/hairline boundary edges
        erode_kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
        interior_mask = cv2.erode(skin_mask, erode_kernel, iterations=1)
        interior_pixel_count = int(np.count_nonzero(interior_mask))
        if interior_pixel_count < 500:
            interior_mask = skin_mask
            interior_pixel_count = skin_pixel_count

        # 6. Measurable Confidence & Suitability Evaluation
        total_img_area = img_h * img_w
        valid_canvas_area = max(1, new_w * new_h)
        face_coverage_ratio = float(orig_face_area / max(1, total_img_area))
        skin_coverage_ratio = float(skin_pixel_count / valid_canvas_area)

        sharpness_factor = float(min(1.0, quality_report.blur_variance / 150.0))
        illum_deviation = abs(quality_report.average_luminance - 128.0)
        illum_factor = float(max(0.0, 1.0 - (illum_deviation / 100.0)))

        # Scale-independent face detail factor: full 1.0 once detected face >= 180 px
        face_detail_factor = float(min(1.0, max(face_coverage_ratio * 4.0, min_face_dim / 180.0)))

        measurable_confidence = round(
            float(
                0.35 * min(1.0, skin_coverage_ratio * 2.5)
                + 0.25 * face_detail_factor
                + 0.20 * sharpness_factor
                + 0.20 * illum_factor
            ),
            2,
        )
        measurable_confidence = max(0.15, min(0.98, measurable_confidence))

        is_low_confidence = (
            skin_coverage_ratio < 0.12
            or skin_pixel_count < 1500
            or (face_coverage_ratio < 0.015 and min_face_dim < 180)
            or sharpness_factor < 0.15
        )

        quality_status = "LOW_CONFIDENCE" if is_low_confidence else "PASSED"
        advisory_notes = None
        if is_low_confidence:
            advisory_notes = (
                "Skin segmentation coverage was limited due to challenging ambient lighting, "
                "face angle, or facial obstruction. Scores are low-confidence experimental estimates."
            )

        roi_ctx = (x1, y1, scale, pad_x_c, pad_y_c, img_w, img_h)

        # 7. Extract the Four Scale-Invariant Cosmetic Indicators + Explainability Telemetry
        acne_metric, acne_expl = self._analyze_acne_lesions(
            normalized_roi, interior_mask, interior_pixel_count, measurable_confidence, roi_ctx
        )
        redness_metric, redness_expl = self._analyze_facial_redness(
            normalized_roi, interior_mask, interior_pixel_count, measurable_confidence, roi_ctx
        )
        dark_spots_metric, dark_spots_expl = self._analyze_dark_spots(
            normalized_roi,
            interior_mask,
            interior_pixel_count,
            measurable_confidence,
            scaled_landmarks,
            roi_ctx,
            scaled_face_box,
        )
        texture_metric, texture_expl = self._analyze_texture_roughness(
            normalized_roi, interior_mask, interior_pixel_count, measurable_confidence
        )

        # 8. Overall Composite Score (Weighted average)
        raw_weighted_sum = round(
            METRIC_WEIGHTS["acne"] * acne_metric.score
            + METRIC_WEIGHTS["redness"] * redness_metric.score
            + METRIC_WEIGHTS["dark_spots"] * dark_spots_metric.score
            + METRIC_WEIGHTS["dryness"] * texture_metric.score,
            2,
        )
        overall_score = round(
            0.30 * acne_metric.score
            + 0.25 * redness_metric.score
            + 0.25 * dark_spots_metric.score
            + 0.20 * texture_metric.score,
            1,
        )

        metrics = {
            "acne": acne_metric,
            "redness": redness_metric,
            "dark_spots": dark_spots_metric,
            "dryness": texture_metric,
        }

        face_box_norm = None
        if face_box is not None and img_w > 0 and img_h > 0:
            face_box_norm = NormalizedRegionBox(
                x=round(max(0.0, face_box.x / float(img_w)), 4),
                y=round(max(0.0, face_box.y / float(img_h)), 4),
                width=round(min(1.0, face_box.width / float(img_w)), 4),
                height=round(min(1.0, face_box.height / float(img_h)), 4),
                metric="face_roi",
                note=f"Detected primary face ROI ({face_box.width}x{face_box.height} px)",
            )

        overall_expl = OverallScoreExplanation(
            overall_score=overall_score,
            formula="0.30 × Acne + 0.25 × Redness + 0.25 × Dark Spots + 0.20 × Texture",
            contributions=[
                {
                    "metric_key": "acne",
                    "display_name": "Acne",
                    "weight": 0.30,
                    "score": acne_metric.score,
                    "weighted_contribution": round(0.30 * acne_metric.score, 2),
                },
                {
                    "metric_key": "redness",
                    "display_name": "Redness",
                    "weight": 0.25,
                    "score": redness_metric.score,
                    "weighted_contribution": round(0.25 * redness_metric.score, 2),
                },
                {
                    "metric_key": "dark_spots",
                    "display_name": "Dark Spots",
                    "weight": 0.25,
                    "score": dark_spots_metric.score,
                    "weighted_contribution": round(0.25 * dark_spots_metric.score, 2),
                },
                {
                    "metric_key": "dryness",
                    "display_name": "Texture",
                    "weight": 0.20,
                    "score": texture_metric.score,
                    "weighted_contribution": round(0.20 * texture_metric.score, 2),
                },
            ],
            raw_weighted_sum=raw_weighted_sum,
            methodology_note=(
                "Each indicator starts from a 95.0 baseline and decreases proportionally to normalized "
                "optical severity (effective score range 25.0–95.0). Overall Score combines all four "
                "scores using fixed heuristic domain weights summing to 1.00."
            ),
        )

        quality_expl = ImageQualityExplanation(
            image_width=img_w,
            image_height=img_h,
            canonical_face_size=CANONICAL_FACE_SIZE,
            blur_variance=round(float(quality_report.blur_variance), 2),
            blur_threshold=float(settings.BLUR_THRESHOLD),
            average_luminance=round(float(quality_report.average_luminance), 2),
            luminance_bounds=[float(settings.MIN_BRIGHTNESS), float(settings.MAX_BRIGHTNESS)],
            face_detected=bool(quality_report.face_detected),
            face_count=int(quality_report.face_count),
            detector_used=getattr(quality_report, "detector_used", None),
            face_selection_note=getattr(quality_report, "face_selection_note", None),
            face_box_normalized=face_box_norm,
            face_coverage_ratio=round(face_coverage_ratio, 4),
            skin_pixel_count=skin_pixel_count,
            interior_skin_pixel_count=interior_pixel_count,
            skin_coverage_ratio=round(skin_coverage_ratio, 4),
            sharpness_factor=round(sharpness_factor, 4),
            illumination_factor=round(illum_factor, 4),
            confidence_score=measurable_confidence,
            confidence_formula=(
                "clip(0.35*min(1, skin_cov*2.5) + 0.25*min(1, face_cov*4.0) + "
                "0.20*sharpness_factor + 0.20*illum_factor, 0.15, 0.98)"
            ),
            quality_status=quality_status,
        )

        explanation = AnalysisExplanation(
            is_heuristic=True,
            is_legacy_fallback=False,
            overall=overall_expl,
            metrics=[acne_expl, redness_expl, dark_spots_expl, texture_expl],
            image_quality=quality_expl,
            limitations=[
                "Experimental OpenCV image-processing heuristics only — not a clinically validated or trained medical diagnosis model.",
                "Texture ('dryness') measures optical surface micro-relief in CIELAB L*, not physiological hydration or TEWL.",
                "Harsh directional lighting, heavy makeup/sunscreen cast, facial hair/stubble, eyeglasses, or extreme camera ISP sharpening can influence heuristic readings.",
                "Visual region overlays highlight optical candidates matching algorithmic thresholds, not confirmed dermatological lesions.",
            ],
        )

        return SkinAnalysisResult(
            overall_score=overall_score,
            confidence_score=measurable_confidence,
            quality_status=quality_status,
            metrics=metrics,
            advisory_notes=advisory_notes,
            explanation=explanation,
        )

    def _compute_adaptive_crop_box(
        self,
        face_box: BoundingBox,
        img_w: int,
        img_h: int,
    ) -> BoundingBox:
        fx, fy, fw, fh = face_box.x, face_box.y, face_box.width, face_box.height
        x1 = max(0, fx - int(fw * 0.14))
        y1 = max(0, fy - int(fh * 0.18))
        x2 = min(img_w, fx + fw + int(fw * 0.14))
        y2 = min(img_h, fy + fh + int(fh * 0.12))

        cw = x2 - x1
        ch = y2 - y1
        if cw < ch:
            diff = ch - cw
            add_left = min(x1, diff // 2)
            x1 -= add_left
            rem = diff - add_left
            add_right = min(img_w - x2, rem)
            x2 += add_right
            rem -= add_right
            if rem > 0 and x1 > 0:
                x1 -= min(x1, rem)
        elif ch < cw:
            diff = cw - ch
            add_top = min(y1, diff // 2)
            y1 -= add_top
            rem = diff - add_top
            add_bottom = min(img_h - y2, rem)
            y2 += add_bottom
            rem -= add_bottom
            if rem > 0 and y1 > 0:
                y1 -= min(y1, rem)

        return BoundingBox(x=int(x1), y=int(y1), width=int(max(1, x2 - x1)), height=int(max(1, y2 - y1)))

    def _scale_landmarks(
        self,
        landmarks: Optional[FacialLandmarks],
        x1: int,
        y1: int,
        scale: float,
        pad_x_c: int,
        pad_y_c: int,
    ) -> Optional[FacialLandmarks]:
        if landmarks is None or scale <= 0:
            return None

        def _pt(p: tuple[float, float]) -> tuple[float, float]:
            return (pad_x_c + (p[0] - x1) * scale, pad_y_c + (p[1] - y1) * scale)

        return FacialLandmarks(
            right_eye=_pt(landmarks.right_eye),
            left_eye=_pt(landmarks.left_eye),
            nose=_pt(landmarks.nose),
            mouth_right=_pt(landmarks.mouth_right),
            mouth_left=_pt(landmarks.mouth_left),
        )

    def _apply_bounded_white_balance(
        self,
        bgr: np.ndarray,
        valid_mask: Optional[np.ndarray] = None,
    ) -> np.ndarray:
        """
        Softly adjusts extreme ambient illumination color casts with tightly bounded gains
        and a 20% blend so natural skin tones remain intact. Computes means over valid_mask
        when letterboxed padding is present.
        """
        if valid_mask is not None and np.any(valid_mask > 0):
            valid_px = bgr[valid_mask > 0]
            b_mean = float(np.mean(valid_px[:, 0]))
            g_mean = float(np.mean(valid_px[:, 1]))
            r_mean = float(np.mean(valid_px[:, 2]))
        else:
            b_mean = float(np.mean(bgr[:, :, 0]))
            g_mean = float(np.mean(bgr[:, :, 1]))
            r_mean = float(np.mean(bgr[:, :, 2]))
        avg_gray = (b_mean + g_mean + r_mean) / 3.0

        if b_mean > 15 and g_mean > 15 and r_mean > 15:
            scale_b = min(1.15, max(0.85, avg_gray / b_mean))
            scale_g = min(1.15, max(0.85, avg_gray / g_mean))
            scale_r = min(1.15, max(0.85, avg_gray / r_mean))
            balanced = cv2.merge([
                np.clip(bgr[:, :, 0] * scale_b, 0, 255).astype(np.uint8),
                np.clip(bgr[:, :, 1] * scale_g, 0, 255).astype(np.uint8),
                np.clip(bgr[:, :, 2] * scale_r, 0, 255).astype(np.uint8),
            ])
            return cv2.addWeighted(balanced, 0.20, bgr, 0.80, 0)
        return bgr

    def _build_feature_exclusion_mask(
        self,
        width: int,
        height: int,
        landmarks: Optional[FacialLandmarks],
        scaled_face_box: Optional[Tuple[float, float, float, float]] = None,
    ) -> np.ndarray:
        """
        Builds a binary mask (255 = valid skin zone, 0 = excluded feature) that keeps the
        central facial oval anchored to the projected face box while excluding eyebrows,
        eyes, nostrils, lips, and hairline border.
        """
        mask = np.zeros((height, width), dtype=np.uint8)

        if scaled_face_box is not None:
            fb_x, fb_y, fb_w, fb_h = scaled_face_box
            ov_cx = int(round(fb_x + fb_w * 0.50))
            ov_cy = int(round(fb_y + fb_h * 0.52))
            ov_rx = max(20, int(round(min(width * 0.43, fb_w * 0.48))))
            ov_ry = max(20, int(round(min(height * 0.45, fb_h * 0.45))))
        else:
            fb_x, fb_y, fb_w, fb_h = 0.0, 0.0, float(width), float(height)
            ov_cx = int(width * 0.50)
            ov_cy = int(height * 0.52)
            ov_rx = int(width * 0.43)
            ov_ry = int(height * 0.45)

        # Keep central elliptical face region (excludes ears, hairline corners, background edges)
        cv2.ellipse(
            mask,
            (ov_cx, ov_cy),
            (ov_rx, ov_ry),
            0,
            0,
            360,
            255,
            -1,
        )

        if landmarks is not None:
            rx_pt = landmarks.right_eye
            lx_pt = landmarks.left_eye
            nose_pt = landmarks.nose
            mr_pt = landmarks.mouth_right
            ml_pt = landmarks.mouth_left

            eye_dist = float(np.hypot(lx_pt[0] - rx_pt[0], lx_pt[1] - rx_pt[1]))
            eye_dist = max(45.0, min(140.0, eye_dist))

            # Exclude left & right eyes (including eyelids and lower lash shadows)
            eye_rx = max(12, int(eye_dist * 0.30))
            eye_ry = max(10, int(eye_dist * 0.22))
            cv2.ellipse(mask, (int(round(rx_pt[0])), int(round(rx_pt[1]))), (eye_rx, eye_ry), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(lx_pt[0])), int(round(lx_pt[1]))), (eye_rx, eye_ry), 0, 0, 360, 0, -1)

            # Exclude eyebrows directly above each eye
            brow_dy = int(eye_dist * 0.27)
            brow_rx = max(14, int(eye_dist * 0.35))
            brow_ry = max(7, int(eye_dist * 0.14))
            cv2.ellipse(mask, (int(round(rx_pt[0])), int(round(rx_pt[1] - brow_dy))), (brow_rx, brow_ry), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(lx_pt[0])), int(round(lx_pt[1] - brow_dy))), (brow_rx, brow_ry), 0, 0, 360, 0, -1)

            # Exclude nostril bases and deep nasal alar crease
            nose_rx = max(10, int(eye_dist * 0.23))
            nose_ry = max(8, int(eye_dist * 0.16))
            cv2.ellipse(
                mask,
                (int(round(nose_pt[0])), int(round(nose_pt[1] + eye_dist * 0.06))),
                (nose_rx, nose_ry),
                0,
                0,
                360,
                0,
                -1,
            )

            # Exclude lips & mouth corners
            mouth_cx = int(round((mr_pt[0] + ml_pt[0]) / 2.0))
            mouth_cy = int(round((mr_pt[1] + ml_pt[1]) / 2.0))
            mouth_w = float(np.hypot(ml_pt[0] - mr_pt[0], ml_pt[1] - mr_pt[1]))
            mouth_rx = max(18, int(mouth_w * 0.62))
            mouth_ry = max(11, int(eye_dist * 0.20))
            cv2.ellipse(mask, (mouth_cx, mouth_cy), (mouth_rx, mouth_ry), 0, 0, 360, 0, -1)
        else:
            # Proportional feature exclusions anchored to projected face_box when landmarks are unavailable
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.34)), int(round(fb_y + fb_h * 0.38))), (max(8, int(round(fb_w * 0.14))), max(6, int(round(fb_h * 0.08)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.66)), int(round(fb_y + fb_h * 0.38))), (max(8, int(round(fb_w * 0.14))), max(6, int(round(fb_h * 0.08)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.34)), int(round(fb_y + fb_h * 0.28))), (max(8, int(round(fb_w * 0.15))), max(4, int(round(fb_h * 0.05)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.66)), int(round(fb_y + fb_h * 0.28))), (max(8, int(round(fb_w * 0.15))), max(4, int(round(fb_h * 0.05)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.50)), int(round(fb_y + fb_h * 0.56))), (max(6, int(round(fb_w * 0.10))), max(5, int(round(fb_h * 0.06)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.50)), int(round(fb_y + fb_h * 0.74))), (max(12, int(round(fb_w * 0.20))), max(6, int(round(fb_h * 0.08)))), 0, 0, 360, 0, -1)

        return mask

    def _segment_skin_multispace(self, bgr: np.ndarray) -> np.ndarray:
        """
        Segments skin pixels using combined YCrCb and HSV thresholds to accommodate
        diverse skin phototypes across fair, medium, and deep tones (Fitzpatrick I-VI).
        """
        ycrcb = cv2.cvtColor(bgr, cv2.COLOR_BGR2YCrCb)
        _, cr, cb = cv2.split(ycrcb)
        skin_ycrcb = (cr >= 130) & (cr <= 180) & (cb >= 75) & (cb <= 135)

        hsv = cv2.cvtColor(bgr, cv2.COLOR_BGR2HSV)
        h, s, v = cv2.split(hsv)
        skin_hsv = ((h <= 35) | (h >= 165)) & (s >= 15) & (v >= 30)

        combined = (skin_ycrcb & skin_hsv).astype(np.uint8) * 255

        kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
        cleaned = cv2.morphologyEx(combined, cv2.MORPH_CLOSE, kernel, iterations=2)
        cleaned = cv2.morphologyEx(cleaned, cv2.MORPH_OPEN, kernel, iterations=1)

        gray = cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
        cleaned[gray < 30] = 0

        return cleaned

    def _local_skin_background(self, channel: np.ndarray, skin_mask: np.ndarray, sigma: float = 12.0) -> np.ndarray:
        """
        Computes normalized-convolution local background surface using only masked skin pixels
        so non-skin pixels (eyes, hair, borders) never bleed into surrounding illumination estimates.
        """
        mask_f = (skin_mask > 0).astype(np.float32)
        ksize = int(max(15, (int(sigma * 4) | 1)))
        weighted_sum = cv2.GaussianBlur(channel.astype(np.float32) * mask_f, (ksize, ksize), sigma)
        weight_sum = cv2.GaussianBlur(mask_f, (ksize, ksize), sigma)
        safe_weights = np.where(weight_sum > 1e-4, weight_sum, 1.0)
        bg = weighted_sum / safe_weights
        fallback = float(np.median(channel[skin_mask > 0])) if np.any(skin_mask > 0) else 128.0
        return np.where(weight_sum > 1e-4, bg, fallback)

    def _canonical_to_normalized_box(
        self,
        bx: int,
        by: int,
        bw: int,
        bh: int,
        roi_ctx: Optional[Tuple[int, int, float, int, int, int, int]],
        metric: str,
        note: str,
    ) -> Optional[NormalizedRegionBox]:
        if roi_ctx is None:
            return None
        x1, y1, scale, pad_x_c, pad_y_c, img_w, img_h = roi_ctx
        if scale <= 0 or img_w <= 0 or img_h <= 0:
            return None
        nx = (x1 + (bx - pad_x_c) / scale) / float(img_w)
        ny = (y1 + (by - pad_y_c) / scale) / float(img_h)
        nw = (bw / scale) / float(img_w)
        nh = (bh / scale) / float(img_h)
        return NormalizedRegionBox(
            x=round(max(0.0, min(1.0, nx)), 4),
            y=round(max(0.0, min(1.0, ny)), 4),
            width=round(max(0.002, min(1.0, nw)), 4),
            height=round(max(0.002, min(1.0, nh)), 4),
            metric=metric,
            note=note,
        )

    def _analyze_acne_lesions(
        self,
        bgr: np.ndarray,
        skin_mask: np.ndarray,
        skin_pixels: int,
        confidence: float,
        roi_ctx: Optional[Tuple[int, int, int, int, int, int]] = None,
    ) -> Tuple[ConditionMetricResult, MetricExplanation]:
        """
        Detects localized reddish contrast papules/blemishes on the canonical 256x256 face
        using float32 Difference-of-Gaussians on CIELAB a* with peak contrast filtering.
        """
        if skin_pixels < 500:
            metric = ConditionMetricResult(
                condition_name="acne",
                score=70.0,
                severity_level=0.3,
                confidence=confidence,
            )
            expl = MetricExplanation(
                metric_key="acne",
                display_name="Acne",
                score=70.0,
                weight=METRIC_WEIGHTS["acne"],
                weighted_contribution=round(METRIC_WEIGHTS["acne"] * 70.0, 2),
                raw_severity=0.3,
                formula="Insufficient masked skin (< 500 px); fallback baseline score = 70.0",
                measured_features={"interior_skin_pixels": skin_pixels, "fallback_applied": True},
                thresholds_and_parameters={"min_skin_pixels": 500},
                influencing_factors=["Masked interior skin area was below 500 pixels; default fallback applied."],
                summary="Insufficient segmented facial skin area for reliable DoG lesion scanning.",
                supports_spatial_overlay=False,
                overlay_limitation="Insufficient masked facial skin pixels to generate candidate overlays.",
                candidate_regions=[],
            )
            return metric, expl

        lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB)
        _, a_chan, _ = cv2.split(lab)
        a_float = a_chan.astype(np.float32)

        # Bandpass DoG tuned for 256x256 canonical face scale
        blur_small = cv2.GaussianBlur(a_float, (5, 5), 1.0)
        blur_large = cv2.GaussianBlur(a_float, (19, 19), 4.0)
        dog = np.maximum(0.0, blur_small - blur_large)

        # Mask strictly to interior skin and reject JPEG chroma noise (threshold > 5.0)
        binary = ((dog > 5.0) & (skin_mask > 0)).astype(np.uint8) * 255
        contours, _ = cv2.findContours(binary, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)

        candidate_count = 0
        raw_candidates: list[Tuple[float, float, int, int, int, int]] = []
        for cnt in contours:
            area = cv2.contourArea(cnt)
            if 6.0 <= area <= 220.0:
                x, y, w, h = cv2.boundingRect(cnt)
                patch_mask = np.zeros((h, w), dtype=np.uint8)
                shifted = cnt - np.array([[x, y]])
                cv2.drawContours(patch_mask, [shifted], -1, 255, -1)
                patch_dog = dog[y : y + h, x : x + w][patch_mask > 0]
                if len(patch_dog) > 0:
                    max_peak = float(np.max(patch_dog))
                    if max_peak >= 6.5:
                        candidate_count += 1
                        raw_candidates.append((max_peak, area, x, y, w, h))

        density = (candidate_count / max(1, skin_pixels)) * 10000.0
        severity = float(min(1.0, max(0.0, density / 9.0)))
        score = round(float(max(10.0, min(98.0, 95.0 - (severity * 70.0)))), 1)

        max_obs_dog = round(float(np.max(dog[skin_mask > 0])), 2) if np.any(skin_mask > 0) else 0.0
        raw_candidates.sort(key=lambda item: item[0], reverse=True)
        overlay_boxes: List[NormalizedRegionBox] = []
        for peak_val, area_val, bx, by, bw, bh in raw_candidates[:25]:
            box = self._canonical_to_normalized_box(
                bx, by, bw, bh, roi_ctx, "acne",
                f"Candidate DoG red peak (area={int(round(area_val))} px², max Δa*={peak_val:.1f})",
            )
            if box is not None:
                overlay_boxes.append(box)

        factors = [
            f"Evaluated {skin_pixels:,} interior facial skin pixels in 256×256 canonical space (eyes, brows, nostrils, lips, hairline excluded).",
        ]
        if candidate_count == 0:
            factors.append(f"0 localized DoG peaks exceeded thresholds (Δa* > 5.0 and peak >= 6.5; max observed Δa* = {max_obs_dog:.2f}), keeping score at 95.0 baseline.")
        else:
            factors.append(f"Detected {candidate_count} candidate red-contrast cluster(s) ({density:.2f} per 10,000 skin pixels), lowering score by {round(severity * 70.0, 1)} pts from 95.0.")

        summary = (
            "No localized red-contrast DoG clusters exceeded threshold criteria."
            if candidate_count == 0
            else f"Detected {candidate_count} localized elevated-a* DoG cluster(s) ({density:.2f} per 10k skin px), yielding severity {severity:.3f}."
        )

        metric = ConditionMetricResult(
            condition_name="acne",
            score=score,
            severity_level=round(severity, 3),
            confidence=confidence,
        )
        expl = MetricExplanation(
            metric_key="acne",
            display_name="Acne",
            score=score,
            weight=METRIC_WEIGHTS["acne"],
            weighted_contribution=round(METRIC_WEIGHTS["acne"] * score, 2),
            raw_severity=round(severity, 4),
            formula="density = (count / interior_px) * 10000; severity = clip(density / 9.0, 0, 1); score = 95.0 - 70.0 * severity",
            measured_features={
                "candidate_count": candidate_count,
                "interior_skin_pixels": skin_pixels,
                "lesion_density_per_10k": round(density, 2),
                "max_observed_dog": max_obs_dog,
            },
            thresholds_and_parameters={
                "canonical_face_size": CANONICAL_FACE_SIZE,
                "dog_sigmas": [1.0, 4.0],
                "dog_threshold": 5.0,
                "contour_peak_min": 6.5,
                "contour_area_range_px": [6, 220],
                "density_divisor": 9.0,
            },
            influencing_factors=factors,
            summary=summary,
            supports_spatial_overlay=True,
            overlay_limitation="Candidate elevated-a* DoG peaks inside masked facial skin; optical highlights only, not confirmed clinical acne.",
            candidate_regions=overlay_boxes,
        )
        return metric, expl

    def _analyze_facial_redness(
        self,
        bgr: np.ndarray,
        skin_mask: np.ndarray,
        skin_pixels: int,
        confidence: float,
        roi_ctx: Optional[Tuple[int, int, int, int, int, int]] = None,
    ) -> Tuple[ConditionMetricResult, MetricExplanation]:
        """
        Measures non-lip facial redness/erythema along CIELAB a* combining within-face
        elevated spread (P90 - median, with normal cheek warmth tolerance) and high-a* area ratio.
        """
        if skin_pixels < 500:
            metric = ConditionMetricResult(
                condition_name="redness",
                score=70.0,
                severity_level=0.3,
                confidence=confidence,
            )
            expl = MetricExplanation(
                metric_key="redness",
                display_name="Redness",
                score=70.0,
                weight=METRIC_WEIGHTS["redness"],
                weighted_contribution=round(METRIC_WEIGHTS["redness"] * 70.0, 2),
                raw_severity=0.3,
                formula="Insufficient masked skin (< 500 px); fallback baseline score = 70.0",
                measured_features={"interior_skin_pixels": skin_pixels, "fallback_applied": True},
                thresholds_and_parameters={"min_skin_pixels": 500},
                influencing_factors=["Masked interior skin area was below 500 pixels; default fallback applied."],
                summary="Insufficient segmented facial skin area for reliable CIELAB a* evaluation.",
                supports_spatial_overlay=False,
                overlay_limitation="Insufficient masked facial skin pixels to generate candidate overlays.",
                candidate_regions=[],
            )
            return metric, expl

        lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB)
        _, a_chan, _ = cv2.split(lab)
        skin_a_values = a_chan[skin_mask > 0].astype(np.float32)

        median_a = float(np.median(skin_a_values))
        p90_a = float(np.percentile(skin_a_values, 90))
        raw_spread = max(0.0, p90_a - median_a)
        # Allow up to 3.5 units of natural warm cheek-vs-forehead variation
        spread_excess = max(0.0, raw_spread - 3.5)

        # Elevated redness ratio (both relative to baseline and absolute CIELAB a* > 143)
        erythema_thresh = max(143.0, median_a + 6.0)
        erythema_count = int(np.count_nonzero(skin_a_values > erythema_thresh))
        erythema_ratio = float(erythema_count / max(1, skin_pixels))

        severity = float(min(1.0, max(0.0, 0.55 * (spread_excess / 10.0) + 0.45 * (erythema_ratio / 0.30))))
        score = round(float(max(10.0, min(98.0, 95.0 - (severity * 70.0)))), 1)

        # Extract genuine contiguous elevated-a* patches (>= 16 px^2) for overlay inspection
        ery_mask = ((a_chan.astype(np.float32) > erythema_thresh) & (skin_mask > 0)).astype(np.uint8) * 255
        n_ery, _, ery_stats, _ = cv2.connectedComponentsWithStats(ery_mask, connectivity=8)
        raw_patches: list[Tuple[int, int, int, int, int]] = []
        for idx in range(1, n_ery):
            area = int(ery_stats[idx, cv2.CC_STAT_AREA])
            if area >= 16:
                raw_patches.append((
                    area,
                    int(ery_stats[idx, cv2.CC_STAT_LEFT]),
                    int(ery_stats[idx, cv2.CC_STAT_TOP]),
                    int(ery_stats[idx, cv2.CC_STAT_WIDTH]),
                    int(ery_stats[idx, cv2.CC_STAT_HEIGHT]),
                ))
        raw_patches.sort(key=lambda item: item[0], reverse=True)
        overlay_boxes: List[NormalizedRegionBox] = []
        for area, bx, by, bw, bh in raw_patches[:15]:
            box = self._canonical_to_normalized_box(
                bx, by, bw, bh, roi_ctx, "redness",
                f"Elevated CIELAB a* > {erythema_thresh:.1f} patch (area={area} px²)",
            )
            if box is not None:
                overlay_boxes.append(box)

        factors = [
            f"Baseline median CIELAB a* = {median_a:.1f}, 90th percentile = {p90_a:.1f} (spread = {raw_spread:.1f}; warm-cheek tolerance = 3.5, excess = {spread_excess:.1f}).",
            f"{erythema_count:,} of {skin_pixels:,} interior skin pixels ({erythema_ratio * 100:.1f}%) exceeded erythema threshold a* > {erythema_thresh:.1f}.",
        ]
        if spread_excess == 0.0 and erythema_count == 0:
            factors.append("Both chromatic spread and thresholded erythema ratio are zero, keeping score at 95.0 baseline.")

        if overlay_boxes:
            overlay_limit = f"Highlights {len(overlay_boxes)} contiguous masked patch(es) exceeding a* > {erythema_thresh:.1f}. Not a clinical rosacea/erythema diagnosis."
        else:
            overlay_limit = f"No contiguous skin patch >= 16 px² exceeded a* > {erythema_thresh:.1f}; Redness reflects overall CIELAB a* distribution."

        summary = (
            "CIELAB a* distribution is even across non-lip facial skin."
            if severity == 0.0
            else f"a* spread excess ({spread_excess:.1f}) and elevated-a* coverage ({erythema_ratio * 100:.1f}%) yielded severity {severity:.3f}."
        )

        metric = ConditionMetricResult(
            condition_name="redness",
            score=score,
            severity_level=round(severity, 3),
            confidence=confidence,
        )
        expl = MetricExplanation(
            metric_key="redness",
            display_name="Redness",
            score=score,
            weight=METRIC_WEIGHTS["redness"],
            weighted_contribution=round(METRIC_WEIGHTS["redness"] * score, 2),
            raw_severity=round(severity, 4),
            formula="spread_excess = max(0, P90(a*) - median(a*) - 3.5); severity = clip(0.55*(spread_excess/10) + 0.45*(ery_ratio/0.30), 0, 1); score = 95.0 - 70.0 * severity",
            measured_features={
                "interior_skin_pixels": skin_pixels,
                "median_lab_a": round(median_a, 2),
                "p90_lab_a": round(p90_a, 2),
                "raw_a_spread": round(raw_spread, 2),
                "spread_excess": round(spread_excess, 2),
                "erythema_threshold_a": round(erythema_thresh, 2),
                "erythema_pixel_count": erythema_count,
                "erythema_pixel_ratio": round(erythema_ratio, 4),
                "localized_patch_count": len(raw_patches),
            },
            thresholds_and_parameters={
                "cheek_warmth_tolerance": 3.5,
                "spread_divisor": 10.0,
                "spread_weight": 0.55,
                "erythema_base_threshold_a": 143.0,
                "erythema_delta_over_median": 6.0,
                "erythema_ratio_divisor": 0.30,
                "erythema_ratio_weight": 0.45,
            },
            influencing_factors=factors,
            summary=summary,
            supports_spatial_overlay=len(overlay_boxes) > 0,
            overlay_limitation=overlay_limit,
            candidate_regions=overlay_boxes,
        )
        return metric, expl

    def _build_dark_spots_skin_mask(
        self,
        interior_mask: np.ndarray,
        landmarks: Optional[FacialLandmarks],
        scaled_face_box: Optional[Tuple[float, float, float, float]] = None,
    ) -> np.ndarray:
        """
        Refines the eroded interior skin mask specifically for Dark Spots to suppress
        hairline strands, arched eyebrow tails, under-eye hollows, nostril alar wings,
        mouth commissures, and jawline/chin creases without affecting other metrics.
        """
        height, width = interior_mask.shape[:2]
        mask = interior_mask.copy()

        if scaled_face_box is not None:
            fb_x, fb_y, fb_w, fb_h = scaled_face_box
            ov_cx = int(round(fb_x + fb_w * 0.50))
            ov_cy = int(round(fb_y + fb_h * 0.52))
            ov_rx = max(18, int(round(min(width * 0.38, fb_w * 0.43))))
            ov_ry = max(18, int(round(min(height * 0.37, fb_h * 0.37))))
        else:
            fb_x, fb_y, fb_w, fb_h = 0.0, 0.0, float(width), float(height)
            ov_cx = int(width * 0.50)
            ov_cy = int(height * 0.52)
            ov_rx = int(width * 0.38)
            ov_ry = int(height * 0.37)

        # Tighten outer oval relative to projected face box (strips hairline bangs, temples, jawline/neck shadow rim)
        oval = np.zeros((height, width), dtype=np.uint8)
        cv2.ellipse(
            oval,
            (ov_cx, ov_cy),
            (ov_rx, ov_ry),
            0,
            0,
            360,
            255,
            -1,
        )
        mask = cv2.bitwise_and(mask, oval)

        # Extra 3x3 erosion removes 1-2px residual border transitions around excluded zones
        rim_kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3))
        mask = cv2.erode(mask, rim_kernel, iterations=1)

        if landmarks is not None:
            rx_pt = landmarks.right_eye
            lx_pt = landmarks.left_eye
            nose_pt = landmarks.nose
            mr_pt = landmarks.mouth_right
            ml_pt = landmarks.mouth_left

            eye_dist = float(np.hypot(lx_pt[0] - rx_pt[0], lx_pt[1] - rx_pt[1]))
            eye_dist = max(45.0, min(140.0, eye_dist))

            # Under-eye tear-trough and orbital hollows
            eye_rx = max(16, int(eye_dist * 0.36))
            eye_ry = max(14, int(eye_dist * 0.28))
            cv2.ellipse(mask, (int(round(rx_pt[0])), int(round(rx_pt[1] + eye_dist * 0.08))), (eye_rx, eye_ry), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(lx_pt[0])), int(round(lx_pt[1] + eye_dist * 0.08))), (eye_rx, eye_ry), 0, 0, 360, 0, -1)

            # Wider eyebrow arches and outer tails
            brow_dy = int(eye_dist * 0.32)
            brow_rx = max(24, int(eye_dist * 0.62))
            brow_ry = max(13, int(eye_dist * 0.24))
            cv2.ellipse(mask, (int(round(rx_pt[0] - eye_dist * 0.06)), int(round(rx_pt[1] - brow_dy))), (brow_rx, brow_ry), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(lx_pt[0] + eye_dist * 0.06)), int(round(lx_pt[1] - brow_dy))), (brow_rx, brow_ry), 0, 0, 360, 0, -1)

            # Nose tip, nostril wings, alar creases, and philtrum shadow
            nose_rx = max(16, int(eye_dist * 0.36))
            nose_ry = max(14, int(eye_dist * 0.30))
            cv2.ellipse(
                mask,
                (int(round(nose_pt[0])), int(round(nose_pt[1]))),
                (nose_rx, nose_ry),
                0,
                0,
                360,
                0,
                -1,
            )

            # Mouth commissures and mentolabial chin crease below lower lip
            mouth_cx = int(round((mr_pt[0] + ml_pt[0]) / 2.0))
            mouth_cy = int(round((mr_pt[1] + ml_pt[1]) / 2.0))
            mouth_w = float(np.hypot(ml_pt[0] - mr_pt[0], ml_pt[1] - mr_pt[1]))
            mouth_rx = max(22, int(mouth_w * 0.72))
            mouth_ry = max(13, int(eye_dist * 0.24))
            cv2.ellipse(mask, (mouth_cx, mouth_cy), (mouth_rx, mouth_ry), 0, 0, 360, 0, -1)
            cv2.ellipse(
                mask,
                (mouth_cx, int(round(mouth_cy + eye_dist * 0.28))),
                (max(16, int(eye_dist * 0.32)), max(7, int(eye_dist * 0.12))),
                0,
                0,
                360,
                0,
                -1,
            )

            # Nasolabial folds running diagonally from nasal wings down past outer mouth corners
            fold_thick = max(5, int(round(eye_dist * 0.13)))
            cv2.line(
                mask,
                (int(round(nose_pt[0] - eye_dist * 0.22)), int(round(nose_pt[1] + eye_dist * 0.04))),
                (int(round(mr_pt[0] - eye_dist * 0.12)), int(round(mouth_cy + eye_dist * 0.05))),
                0,
                fold_thick,
            )
            cv2.line(
                mask,
                (int(round(nose_pt[0] + eye_dist * 0.22)), int(round(nose_pt[1] + eye_dist * 0.04))),
                (int(round(ml_pt[0] + eye_dist * 0.12)), int(round(mouth_cy + eye_dist * 0.05))),
                0,
                fold_thick,
            )
        else:
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.34)), int(round(fb_y + fb_h * 0.40))), (max(9, int(round(fb_w * 0.16))), max(7, int(round(fb_h * 0.10)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.66)), int(round(fb_y + fb_h * 0.40))), (max(9, int(round(fb_w * 0.16))), max(7, int(round(fb_h * 0.10)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.33)), int(round(fb_y + fb_h * 0.27))), (max(10, int(round(fb_w * 0.18))), max(5, int(round(fb_h * 0.07)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.67)), int(round(fb_y + fb_h * 0.27))), (max(10, int(round(fb_w * 0.18))), max(5, int(round(fb_h * 0.07)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.50)), int(round(fb_y + fb_h * 0.55))), (max(9, int(round(fb_w * 0.16))), max(8, int(round(fb_h * 0.11)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.50)), int(round(fb_y + fb_h * 0.74))), (max(14, int(round(fb_w * 0.23))), max(7, int(round(fb_h * 0.10)))), 0, 0, 360, 0, -1)
            cv2.ellipse(mask, (int(round(fb_x + fb_w * 0.50)), int(round(fb_y + fb_h * 0.84))), (max(9, int(round(fb_w * 0.15))), max(4, int(round(fb_h * 0.05)))), 0, 0, 360, 0, -1)
            # Proportional nasolabial fold exclusions when landmarks are unavailable
            fold_thick = max(4, int(round(fb_w * 0.05)))
            cv2.line(mask, (int(round(fb_x + fb_w * 0.39)), int(round(fb_y + fb_h * 0.57))), (int(round(fb_x + fb_w * 0.31)), int(round(fb_y + fb_h * 0.75))), 0, fold_thick)
            cv2.line(mask, (int(round(fb_x + fb_w * 0.61)), int(round(fb_y + fb_h * 0.57))), (int(round(fb_x + fb_w * 0.69)), int(round(fb_y + fb_h * 0.75))), 0, fold_thick)

        if int(np.count_nonzero(mask)) < 500:
            return interior_mask
        return mask

    def _robust_dark_spots_baseline(
        self,
        l_chan: np.ndarray,
        ds_mask: np.ndarray,
    ) -> np.ndarray:
        """
        Builds a highlight-resistant local luminance baseline strictly over ds_mask pixels.
        Caps extreme specular highlights before normalized Gaussian smoothing and blends with a
        skin-inpainted spatial median filter so camera glare and broad contour shading do not
        inflate local drop measurements around normal matte skin.
        """
        valid = ds_mask > 0
        skin_l = l_chan[valid].astype(np.float32)
        if skin_l.size == 0:
            return l_chan.astype(np.float32)

        med_l = float(np.median(skin_l))
        p85_l = float(np.percentile(skin_l, 85))
        upper_cap = max(p85_l, med_l + 14.0)

        l_capped = np.minimum(l_chan.astype(np.float32), upper_cap)
        bg_gauss = self._local_skin_background(l_capped, ds_mask, sigma=12.0)

        # Inpaint masked-out pixels with bg_gauss so zero boundaries never leak into spatial median
        filled = np.where(valid, l_capped, bg_gauss)
        filled_u8 = np.clip(filled, 0, 255).astype(np.uint8)
        local_med = cv2.medianBlur(filled_u8, 23).astype(np.float32)

        return (0.65 * local_med) + (0.35 * bg_gauss)

    def _analyze_dark_spots(
        self,
        bgr: np.ndarray,
        skin_mask: np.ndarray,
        skin_pixels: int,
        confidence: float,
        landmarks: Optional[FacialLandmarks] = None,
        roi_ctx: Optional[Tuple[int, int, float, int, int, int, int]] = None,
        scaled_face_box: Optional[Tuple[float, float, float, float]] = None,
    ) -> Tuple[ConditionMetricResult, MetricExplanation]:
        """
        Identifies localized hyperpigmented macules on the eroded, shadow-excluded interior
        skin mask using a specular-resistant local L* baseline, immediate perimeter rim-contrast
        verification, a* erythema exclusion, and conservative connected-component filtering.
        """
        if skin_pixels < 500:
            metric = ConditionMetricResult(
                condition_name="dark_spots",
                score=75.0,
                severity_level=0.25,
                confidence=confidence,
            )
            expl = MetricExplanation(
                metric_key="dark_spots",
                display_name="Dark Spots",
                score=75.0,
                weight=METRIC_WEIGHTS["dark_spots"],
                weighted_contribution=round(METRIC_WEIGHTS["dark_spots"] * 75.0, 2),
                raw_severity=0.25,
                formula="Insufficient masked skin (< 500 px); fallback baseline score = 75.0",
                measured_features={"interior_skin_pixels": skin_pixels, "fallback_applied": True},
                thresholds_and_parameters={"min_skin_pixels": 500},
                influencing_factors=["Masked interior skin area was below 500 pixels; default fallback applied."],
                summary="Insufficient segmented facial skin area for localized luminance contrast scanning.",
                supports_spatial_overlay=False,
                overlay_limitation="Insufficient masked facial skin pixels to generate candidate overlays.",
                candidate_regions=[],
            )
            return metric, expl

        ds_mask = self._build_dark_spots_skin_mask(skin_mask, landmarks, scaled_face_box)
        ds_pixels = int(np.count_nonzero(ds_mask))
        if ds_pixels < 500:
            ds_mask = skin_mask
            ds_pixels = skin_pixels

        lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB)
        l_chan, a_chan, _ = cv2.split(lab)

        # Suppress isolated 1px pores & ISP sharpening ringing before luminance-drop evaluation
        l_smooth = cv2.GaussianBlur(l_chan.astype(np.float32), (3, 3), 0.7)

        # Robust highlight-resistant L* baseline and smooth local a* baseline strictly over ds_mask
        bg_l = self._robust_dark_spots_baseline(l_chan, ds_mask)
        bg_a = self._local_skin_background(a_chan, ds_mask, sigma=12.0)

        # Localized luminance drop relative to immediate surrounding skin
        local_drop = bg_l - l_smooth
        local_red_spike = a_chan.astype(np.float32) - bg_a

        # Skin-tone-adaptive contrast threshold (avoids fixed brightness cutoffs on dark skin)
        rel_pixel_thresh = np.maximum(8.5, 0.075 * bg_l)

        # Exclude gentle anatomical shading and active red erythema spikes (> 7)
        candidate_mask = (
            (local_drop > rel_pixel_thresh)
            & (local_red_spike <= 7.0)
            & (ds_mask > 0)
        ).astype(np.uint8) * 255

        # Remove isolated 1-2px sensor noise/pores before connected-component analysis
        clean_kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3))
        candidate_mask = cv2.morphologyEx(candidate_mask, cv2.MORPH_OPEN, clean_kernel, iterations=1)

        num_labels, labels, stats, _ = cv2.connectedComponentsWithStats(candidate_mask, connectivity=8)

        filtered_pixels = 0
        filtered_spots = 0
        accepted_boxes: list[Tuple[float, int, int, int, int, int]] = []
        drop_means: list[float] = []
        rel_means: list[float] = []

        collar_outer_k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9))
        collar_inner_k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3))
        ds_h, ds_w = ds_mask.shape[:2]

        for label_idx in range(1, num_labels):
            area = int(stats[label_idx, cv2.CC_STAT_AREA])
            # Realistic spot size on 256x256 face (excludes tiny pores/noise and broad shadow zones)
            if 9 <= area <= 260:
                bx = int(stats[label_idx, cv2.CC_STAT_LEFT])
                by = int(stats[label_idx, cv2.CC_STAT_TOP])
                w = int(stats[label_idx, cv2.CC_STAT_WIDTH])
                h = int(stats[label_idx, cv2.CC_STAT_HEIGHT])
                aspect = max(w, h) / max(1, min(w, h))
                bbox_fill = area / float(max(1, w * h))
                # Reject thin linear hair strands, stubble specks, and narrow crease shadows
                if aspect > 3.0 or bbox_fill < 0.28:
                    continue

                comp_mask = labels == label_idx
                mean_drop = float(np.mean(local_drop[comp_mask]))
                comp_bg_l = float(np.mean(bg_l[comp_mask]))
                mean_rel_drop = mean_drop / max(40.0, comp_bg_l)

                # Reject faint contours (< 8.5% relative) and non-skin hair/brow/cavity drops (> 39% relative)
                if mean_drop < 9.5 or not (0.085 <= mean_rel_drop <= 0.39):
                    continue

                # Immediate perimeter collar check separates discrete pigmented spots from smooth cheek/contour gradients
                rx1 = max(0, bx - 5)
                ry1 = max(0, by - 5)
                rx2 = min(ds_w, bx + w + 5)
                ry2 = min(ds_h, by + h + 5)
                comp_patch = comp_mask[ry1:ry2, rx1:rx2].astype(np.uint8)
                ds_patch = ds_mask[ry1:ry2, rx1:rx2] > 0
                cand_patch = candidate_mask[ry1:ry2, rx1:rx2] > 0

                outer_ring = cv2.dilate(comp_patch, collar_outer_k) > 0
                inner_pad = cv2.dilate(comp_patch, collar_inner_k) > 0
                ring_valid = outer_ring & (~inner_pad) & ds_patch & (~cand_patch)
                if int(np.count_nonzero(ring_valid)) < 12:
                    continue

                ring_l = float(np.median(l_smooth[ry1:ry2, rx1:rx2][ring_valid]))
                comp_l = float(np.mean(l_smooth[comp_mask]))
                rim_drop = ring_l - comp_l
                rim_rel_drop = rim_drop / max(35.0, ring_l)
                if rim_drop < 7.5 or rim_rel_drop < 0.068:
                    continue

                filtered_pixels += area
                filtered_spots += 1
                drop_means.append(mean_drop)
                rel_means.append(mean_rel_drop)
                accepted_boxes.append((
                    mean_rel_drop,
                    area,
                    bx,
                    by,
                    w,
                    h,
                ))

        # Stabilize area/density normalization when partial occlusion (facial hair/glasses) trims ds_pixels
        effective_area_px = max(9000, ds_pixels)
        spot_area_ratio = filtered_pixels / max(1, ds_pixels)
        spot_density = (filtered_spots / max(1, ds_pixels)) * 10000.0
        norm_area_ratio = filtered_pixels / float(effective_area_px)
        norm_density = (filtered_spots / float(effective_area_px)) * 10000.0

        avg_drop = round(float(np.mean(drop_means)), 2) if drop_means else 0.0
        avg_rel_mean = float(np.mean(rel_means)) if rel_means else 0.0
        avg_rel_pct = round(avg_rel_mean * 100.0, 2)
        contrast_mod = min(1.0, max(0.50, avg_rel_mean / 0.18)) if filtered_spots > 0 else 1.0

        raw_burden = (0.65 * (norm_area_ratio / 0.060) + 0.35 * (norm_density / 18.0)) * contrast_mod
        severity = float(min(1.0, max(0.0, raw_burden)))
        score = round(float(max(25.0, min(95.0, 95.0 - (severity * 70.0)))), 1)

        raw_components = max(0, num_labels - 1)
        rejected_components = max(0, raw_components - filtered_spots)
        accepted_boxes.sort(key=lambda item: item[0], reverse=True)
        overlay_boxes: List[NormalizedRegionBox] = []
        for rel_d, area_v, bx, by, bw, bh in accepted_boxes[:25]:
            box = self._canonical_to_normalized_box(
                bx, by, bw, bh, roi_ctx, "dark_spots",
                f"Candidate L*-drop spot (area={area_v} px², rel drop={rel_d * 100:.1f}%)",
            )
            if box is not None:
                overlay_boxes.append(box)

        factors = [
            f"Evaluated {ds_pixels:,} shadow-excluded skin pixels using highlight-winsorized spatial-median + Gaussian baseline (nasolabial, brow, under-eye, mouth, and jawline trimmed).",
        ]
        if rejected_components > 0:
            factors.append(f"Filtered out {rejected_components} component(s) that failed pore-size/shape, rim-contrast, or relative-contrast bounds (0.085–0.39).")
        if filtered_spots == 0:
            factors.append("0 localized pigmentation candidates met all rim-contrast and shape criteria, keeping score at 95.0 baseline.")
        else:
            factors.append(
                f"Accepted {filtered_spots} candidate cluster(s) covering {filtered_pixels} px² ({spot_area_ratio * 100:.2f}% area, "
                f"{spot_density:.2f} per 10k px; normalized denom {effective_area_px:,} px; avg relative drop {avg_rel_pct:.1f}%)."
            )

        summary = (
            "No localized hyperpigmented contrast clusters detected after highlight, shadow, and erythema filtering."
            if filtered_spots == 0
            else f"Detected {filtered_spots} localized luminance-drop candidate(s) ({spot_area_ratio * 100:.2f}% area), yielding severity {severity:.3f}."
        )

        metric = ConditionMetricResult(
            condition_name="dark_spots",
            score=score,
            severity_level=round(severity, 3),
            confidence=confidence,
        )
        expl = MetricExplanation(
            metric_key="dark_spots",
            display_name="Dark Spots",
            score=score,
            weight=METRIC_WEIGHTS["dark_spots"],
            weighted_contribution=round(METRIC_WEIGHTS["dark_spots"] * score, 2),
            raw_severity=round(severity, 4),
            formula="norm_px = max(9000, ds_px); severity = clip((0.65*(px/norm_px/0.060) + 0.35*(spots/norm_px*10000/18.0)) * contrast_mod, 0, 1); score = 95.0 - 70.0 * severity",
            measured_features={
                "candidate_count": filtered_spots,
                "candidate_pixel_count": filtered_pixels,
                "ds_skin_pixels": ds_pixels,
                "effective_normalization_pixels": effective_area_px,
                "spot_area_ratio": round(spot_area_ratio, 4),
                "spot_density_per_10k": round(spot_density, 2),
                "normalized_area_ratio": round(norm_area_ratio, 4),
                "normalized_density_per_10k": round(norm_density, 2),
                "mean_candidate_l_drop": avg_drop,
                "mean_candidate_rel_drop_pct": avg_rel_pct,
                "raw_components_before_filtering": raw_components,
                "filtered_out_shadow_or_noise_count": rejected_components,
            },
            thresholds_and_parameters={
                "baseline_method": "0.65 * medianBlur(23) + 0.35 * winsorized_gaussian(sigma=12.0)",
                "local_bg_sigma": 12.0,
                "median_kernel_size": 23,
                "pixel_drop_threshold": "max(8.5, 0.075 * bg_L)",
                "max_red_spike_a": 7.0,
                "spot_area_range_px": [9, 260],
                "max_aspect_ratio": 3.0,
                "min_bbox_fill": 0.28,
                "min_component_drop": 9.5,
                "min_rim_drop": 7.5,
                "min_rim_rel_drop": 0.068,
                "relative_drop_bounds": [0.085, 0.39],
                "area_ratio_divisor": 0.060,
                "density_divisor": 18.0,
                "area_ratio_weight": 0.65,
                "density_weight": 0.35,
            },
            influencing_factors=factors,
            summary=summary,
            supports_spatial_overlay=True,
            overlay_limitation="Highlights localized L*-contrast candidates after highlight, shadow, and erythema filtering; not confirmed clinical pigmentation.",
            candidate_regions=overlay_boxes,
        )
        return metric, expl

    def _analyze_texture_roughness(
        self,
        bgr: np.ndarray,
        skin_mask: np.ndarray,
        skin_pixels: int,
        confidence: float,
    ) -> Tuple[ConditionMetricResult, MetricExplanation]:
        """
        Quantifies skin surface micro-relief on the canonical 256x256 interior skin mask
        using a mid-frequency L* bandpass residual and robust percentiles, decoupling
        camera sharpness and facial-feature edges from skin roughness.
        Note: Optical surface roughness heuristic; NOT clinical stratum corneum hydration.
        """
        if skin_pixels < 500:
            metric = ConditionMetricResult(
                condition_name="dryness",
                score=70.0,
                severity_level=0.3,
                confidence=confidence,
            )
            expl = MetricExplanation(
                metric_key="dryness",
                display_name="Texture",
                score=70.0,
                weight=METRIC_WEIGHTS["dryness"],
                weighted_contribution=round(METRIC_WEIGHTS["dryness"] * 70.0, 2),
                raw_severity=0.3,
                formula="Insufficient masked skin (< 500 px); fallback baseline score = 70.0",
                measured_features={"interior_skin_pixels": skin_pixels, "fallback_applied": True},
                thresholds_and_parameters={"min_skin_pixels": 500},
                influencing_factors=["Masked interior skin area was below 500 pixels; default fallback applied."],
                summary="Insufficient segmented facial skin area for reliable micro-relief evaluation.",
                supports_spatial_overlay=False,
                overlay_limitation="Global statistical roughness metric; does not localize discrete spot boxes.",
                candidate_regions=[],
            )
            return metric, expl

        lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB)
        l_chan, _, _ = cv2.split(lab)

        # Mild noise suppression removes pixel/sharpening micro-ringing
        l_micro = cv2.GaussianBlur(l_chan.astype(np.float32), (3, 3), 0.7)
        # Smooth macro illumination curvature
        l_macro = cv2.GaussianBlur(l_micro, (15, 15), 3.0)

        residual = np.abs(l_micro - l_macro)
        skin_res = residual[skin_mask > 0]

        if len(skin_res) > 0:
            # Robust central + upper-quartile blend resists stray outlier edges
            mean_res = float(np.mean(skin_res))
            p75_res = float(np.percentile(skin_res, 75))
            roughness_index = (0.55 * mean_res) + (0.45 * p75_res)
        else:
            mean_res = 2.0
            p75_res = 2.0
            roughness_index = 2.0

        # Clear smooth skin baseline <= 2.3; rough/textured skin rises to ~5.0-8.0+
        severity = float(min(1.0, max(0.0, (roughness_index - 2.3) / 4.2)))
        score = round(float(max(10.0, min(98.0, 95.0 - (severity * 70.0)))), 1)

        factors = [
            f"Measured mid-frequency CIELAB L* residual across {skin_pixels:,} interior skin pixels: mean = {mean_res:.2f}, P75 = {p75_res:.2f}.",
            f"Composite roughness_index = {roughness_index:.2f} (smooth-skin baseline offset = 2.30; excess = {max(0.0, roughness_index - 2.3):.2f}).",
        ]
        if roughness_index <= 2.3:
            factors.append("Surface micro-relief stayed within smooth-skin baseline (<= 2.30), keeping Texture at 95.0.")

        summary = (
            "Mid-frequency skin surface micro-relief is within the smooth baseline range."
            if severity == 0.0
            else f"Mid-frequency L* residual index ({roughness_index:.2f}) exceeded 2.30 baseline, yielding severity {severity:.3f}."
        )

        metric = ConditionMetricResult(
            condition_name="dryness",
            score=score,
            severity_level=round(severity, 3),
            confidence=confidence,
        )
        expl = MetricExplanation(
            metric_key="dryness",
            display_name="Texture",
            score=score,
            weight=METRIC_WEIGHTS["dryness"],
            weighted_contribution=round(METRIC_WEIGHTS["dryness"] * score, 2),
            raw_severity=round(severity, 4),
            formula="roughness_index = 0.55*mean(|L_micro - L_macro|) + 0.45*P75(|L_micro - L_macro|); severity = clip((roughness_index - 2.3) / 4.2, 0, 1); score = 95.0 - 70.0 * severity",
            measured_features={
                "interior_skin_pixels": skin_pixels,
                "mean_bandpass_residual": round(mean_res, 3),
                "p75_bandpass_residual": round(p75_res, 3),
                "roughness_index": round(roughness_index, 3),
            },
            thresholds_and_parameters={
                "micro_blur_kernel_sigma": [3, 0.7],
                "macro_blur_kernel_sigma": [15, 3.0],
                "mean_weight": 0.55,
                "p75_weight": 0.45,
                "baseline_offset": 2.3,
                "scale_divisor": 4.2,
            },
            influencing_factors=factors,
            summary=summary,
            supports_spatial_overlay=False,
            overlay_limitation=(
                "No discrete region overlay: Texture is computed as a global statistical micro-relief summary "
                "across the entire masked interior skin ROI, and estimates optical smoothness rather than skin hydration."
            ),
            candidate_regions=[],
        )
        return metric, expl


skin_analyzer = SkinAnalyzer()
