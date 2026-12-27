import hashlib
import io
import os
from pathlib import Path
import threading
from typing import Optional, Tuple
import uuid
import cv2
import numpy as np
from PIL import Image

from app.core.config import settings
from app.schemas.analysis import BoundingBox, FacialLandmarks, ImageQualityReport


class ImageQualityError(Exception):
    """Exception raised when an image fails format, dimension, or quality validation."""

    def __init__(self, error_code: str, message: str, detail: Optional[dict] = None):
        super().__init__(message)
        self.error_code = error_code
        self.message = message
        self.detail = detail or {}


class ImageProcessor:
    """Lightweight OpenCV and Pillow image validation and processing service."""

    def __init__(self):
        # 1. Load OpenCV DNN YuNet Face Detector (ONNX) with thread-local cache for safe concurrency
        yunet_path = Path(__file__).resolve().parent.parent / "core" / "models" / "face_detection_yunet_2023mar.onnx"
        self.yunet_model_path = str(yunet_path)
        self._yunet_exists = yunet_path.exists()
        self._thread_local = threading.local()
        self.yunet_detector = self._get_yunet_detector()

        # 2 & 3. Configure thread-local OpenCV CascadeClassifiers (human Haar fallback + feline rejection)
        self._cascade_paths = {
            "face_cascade": os.path.join(cv2.data.haarcascades, "haarcascade_frontalface_default.xml"),
            "face_alt2_cascade": os.path.join(cv2.data.haarcascades, "haarcascade_frontalface_alt2.xml"),
            "eye_cascade": os.path.join(cv2.data.haarcascades, "haarcascade_eye.xml"),
            "cat_cascade": os.path.join(cv2.data.haarcascades, "haarcascade_frontalcatface.xml"),
            "cat_extended_cascade": os.path.join(cv2.data.haarcascades, "haarcascade_frontalcatface_extended.xml"),
        }
        self._cascade_exists = {k: os.path.exists(p) for k, p in self._cascade_paths.items()}
        self._default_cascades: dict[str, Optional[cv2.CascadeClassifier]] = {}
        for cname in self._cascade_paths:
            clf = self._get_cascade_classifier(cname)
            self._default_cascades[cname] = clf
            setattr(self, cname, clf)

        # Ensure private upload storage directory exists
        settings.UPLOAD_DIR.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def _box_iou(a: Tuple[int, int, int, int], b: Tuple[int, int, int, int]) -> float:
        ax1, ay1, aw, ah = a
        bx1, by1, bw, bh = b
        ax2, ay2 = ax1 + aw, ay1 + ah
        bx2, by2 = bx1 + bw, by1 + bh
        ix1, iy1 = max(ax1, bx1), max(ay1, by1)
        ix2, iy2 = min(ax2, bx2), min(ay2, by2)
        inter = max(0, ix2 - ix1) * max(0, iy2 - iy1)
        if inter <= 0:
            return 0.0
        union = (aw * ah) + (bw * bh) - inter
        return float(inter / max(1, union))

    def _calculate_skin_chrominance_ratio(self, bgr_roi: np.ndarray) -> float:
        """
        Calculates percentage of pixels within human skin chrominance range in YCrCb color space.
        Covers Fitzpatrick skin types I through VI (Cr in [130, 180], Cb in [70, 135]).
        """
        if bgr_roi is None or bgr_roi.size == 0:
            return 0.0
        ycrcb = cv2.cvtColor(bgr_roi, cv2.COLOR_BGR2YCrCb)
        cr = ycrcb[:, :, 1]
        cb = ycrcb[:, :, 2]
        skin_mask = (cr >= 130) & (cr <= 180) & (cb >= 70) & (cb <= 135)
        return float(np.count_nonzero(skin_mask) / skin_mask.size)

    def _detect_animal_boxes(self, gray_img: np.ndarray) -> list[Tuple[int, int, int, int]]:
        """
        Detects feline/animal faces across frontalcatface and frontalcatface_extended cascades
        at bounded scale, requiring stricter single-cascade evidence or dual-cascade consensus
        so synthetic/object textures are not misclassified as animals.
        """
        cat_cascade = self._get_cascade_classifier("cat_cascade")
        cat_extended_cascade = self._get_cascade_classifier("cat_extended_cascade")
        if cat_cascade is None and cat_extended_cascade is None:
            return []

        h, w = gray_img.shape[:2]
        scale = min(1.0, 320.0 / float(max(1, max(w, h))))
        if scale < 1.0:
            det_gray = cv2.resize(
                gray_img,
                (max(1, int(round(w * scale))), max(1, int(round(h * scale)))),
                interpolation=cv2.INTER_AREA,
            )
        else:
            det_gray = gray_img

        strong_boxes: list[Tuple[int, int, int, int]] = []
        c1_mod: list[Tuple[int, int, int, int]] = []
        c2_mod: list[Tuple[int, int, int, int]] = []
        min_cat_side = max(24, int(round(45 * scale)))

        for cas, mod_out in ((cat_cascade, c1_mod), (cat_extended_cascade, c2_mod)):
            if cas is None or cas.empty():
                continue
            rects, num_dets = cas.detectMultiScale2(
                det_gray,
                scaleFactor=1.15,
                minNeighbors=4,
                minSize=(min_cat_side, min_cat_side),
            )
            if len(rects) > 0:
                counts = num_dets.flatten() if hasattr(num_dets, "flatten") else [4] * len(rects)
                for (dx, dy, dw, dh), det_cnt in zip(rects, counts):
                    mapped = (
                        int(round(dx / scale)),
                        int(round(dy / scale)),
                        max(1, int(round(dw / scale))),
                        max(1, int(round(dh / scale))),
                    )
                    mod_out.append(mapped)
                    if int(det_cnt) >= 6:
                        strong_boxes.append(mapped)

        if strong_boxes:
            return strong_boxes

        consensus: list[Tuple[int, int, int, int]] = []
        for b1 in c1_mod:
            for b2 in c2_mod:
                if self._box_iou(b1, b2) >= 0.30:
                    consensus.append(b1)
                    break
        return consensus

    def _detect_animal(self, gray_img: np.ndarray) -> bool:
        """Detects whether animal/pet facial features are reliably present."""
        return len(self._detect_animal_boxes(gray_img)) > 0

    def _has_tiger_coat_pattern(
        self,
        bgr_img: np.ndarray,
        box: Optional[Tuple[int, int, int, int]] = None,
    ) -> bool:
        """
        Detects characteristic tiger pelage: saturated orange-amber fur interleaved with
        dark stripes bilaterally bordered by orange fur, distinguishing tigers from
        warm-lit human skin tones, plain objects, and hair/beard/glasses contours.
        """
        if bgr_img is None or bgr_img.size == 0:
            return False
        h, w = bgr_img.shape[:2]
        roi = bgr_img
        if box is not None:
            bx, by, bw, bh = box
            px, py = int(round(bw * 0.45)), int(round(bh * 0.45))
            x1, y1 = max(0, bx - px), max(0, by - py)
            x2, y2 = min(w, bx + bw + px), min(h, by + bh + py)
            if x2 <= x1 or y2 <= y1:
                return False
            roi = bgr_img[y1:y2, x1:x2]

        ih, iw = roi.shape[:2]
        if ih < 24 or iw < 24:
            return False
        scale = min(1.0, 480.0 / float(max(1, ih, iw)))
        if scale < 1.0:
            roi = cv2.resize(
                roi,
                (max(1, int(round(iw * scale))), max(1, int(round(ih * scale)))),
                interpolation=cv2.INTER_AREA,
            )

        hsv = cv2.cvtColor(roi, cv2.COLOR_BGR2HSV)
        orange = (
            (hsv[:, :, 0] >= 5)
            & (hsv[:, :, 0] <= 23)
            & (hsv[:, :, 1] >= 138)
            & (hsv[:, :, 2] >= 115)
        )
        v_f = hsv[:, :, 2].astype(np.float32)
        local_v = cv2.GaussianBlur(v_f, (41, 41), 0)
        dark = (hsv[:, :, 2] < 72) & ((local_v - v_f) >= 22.0)
        if float(np.mean(orange)) < 0.08 or float(np.mean(dark)) < 0.012:
            return False

        o_u8 = orange.astype(np.uint8)
        d_u8 = dark.astype(np.uint8)
        k_adj = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7))
        adj = cv2.dilate(o_u8, k_adj) & d_u8
        adj_ratio = float(np.mean(adj))
        if adj_ratio < 0.010:
            return False

        # Verify dark stripes have orange coat on opposite sides (horizontal or vertical)
        r = 15
        k_left = np.zeros((1, 2 * r + 1), dtype=np.uint8)
        k_left[0, :r] = 1
        k_right = np.zeros((1, 2 * r + 1), dtype=np.uint8)
        k_right[0, r + 1 :] = 1
        k_up = np.zeros((2 * r + 1, 1), dtype=np.uint8)
        k_up[:r, 0] = 1
        k_down = np.zeros((2 * r + 1, 1), dtype=np.uint8)
        k_down[r + 1 :, 0] = 1

        encl_h = (cv2.dilate(o_u8, k_left) & cv2.dilate(o_u8, k_right)) & d_u8
        encl_v = (cv2.dilate(o_u8, k_up) & cv2.dilate(o_u8, k_down)) & d_u8
        striped = ((encl_h | encl_v) & adj).astype(np.uint8)
        if float(np.mean(striped)) < 0.0080:
            return False

        n_labels, _, stats, _ = cv2.connectedComponentsWithStats(striped, connectivity=8)
        min_comp_area = max(6, int(roi.shape[0] * roi.shape[1] * 0.0002))
        stripe_components = sum(
            1 for idx in range(1, n_labels) if int(stats[idx, cv2.CC_STAT_AREA]) >= min_comp_area
        )
        return stripe_components >= 4

    @staticmethod
    def _box_intersection_ratio(
        inner: Tuple[int, int, int, int],
        outer: Tuple[int, int, int, int],
    ) -> float:
        """Fraction of `inner` box area covered by `outer` box."""
        ix1, iy1, iw, ih = inner
        ox1, oy1, ow, oh = outer
        inter_x1 = max(ix1, ox1)
        inter_y1 = max(iy1, oy1)
        inter_x2 = min(ix1 + iw, ox1 + ow)
        inter_y2 = min(iy1 + ih, oy1 + oh)
        inter_w = max(0, inter_x2 - inter_x1)
        inter_h = max(0, inter_y2 - inter_y1)
        inner_area = max(1, iw * ih)
        return float(inter_w * inter_h) / float(inner_area)

    def _has_human_haar_corroboration(
        self,
        det_gray: np.ndarray,
        det_box: Tuple[int, int, int, int],
        alt2_boxes: list[Tuple[int, int, int, int]],
    ) -> bool:
        """
        Verifies Haar-only face candidates (used only when YuNet CNN finds 0 human faces)
        using either secondary frontalface_alt2 agreement or paired human eye geometry in the
        upper 60% of the candidate ROI, preventing patterned fur/objects from becoming FACE_TOO_SMALL.
        """
        dx, dy, dw, dh = det_box
        if any(self._box_iou(det_box, ab) >= 0.35 for ab in alt2_boxes):
            return True

        eye_cascade = self._get_cascade_classifier("eye_cascade")
        if eye_cascade is not None and not eye_cascade.empty():
            upper_h = max(1, int(dh * 0.62))
            upper_roi = det_gray[dy : dy + upper_h, dx : dx + dw]
            if upper_roi.size > 0:
                min_eye = max(12, int(dw * 0.12))
                eyes = eye_cascade.detectMultiScale(
                    upper_roi,
                    scaleFactor=1.1,
                    minNeighbors=4,
                    minSize=(min_eye, min_eye),
                )
                if len(eyes) >= 2:
                    centers_x = sorted(float(ex + ew / 2.0) for (ex, _ey, ew, _eh) in eyes)
                    if (centers_x[-1] - centers_x[0]) >= dw * 0.22:
                        return True
        return False

    def _validate_landmarks(self, face_data: np.ndarray, img_w: int, img_h: int) -> bool:
        """
        Verifies landmark spatial and biological plausibility for human faces:
        face_data has [x, y, w, h, r_eye_x, r_eye_y, l_eye_x, l_eye_y, nose_x, nose_y, r_mouth_x, r_mouth_y, l_mouth_x, l_mouth_y, conf]
        """
        if len(face_data) < 14:
            return False
        w, h = face_data[2], face_data[3]
        r_eye = (face_data[4], face_data[5])
        l_eye = (face_data[6], face_data[7])
        nose = (face_data[8], face_data[9])
        r_mouth = (face_data[10], face_data[11])
        l_mouth = (face_data[12], face_data[13])

        # Eyes must be above mouth
        avg_eye_y = (r_eye[1] + l_eye[1]) / 2.0
        avg_mouth_y = (r_mouth[1] + l_mouth[1]) / 2.0
        if avg_eye_y >= avg_mouth_y:
            return False

        # Eye distance must be plausible relative to face width
        eye_dist = np.hypot(l_eye[0] - r_eye[0], l_eye[1] - r_eye[1])
        if eye_dist < 0.12 * w or eye_dist > 0.85 * w:
            return False

        # Nose should lie roughly between eyes and mouth
        nose_tol = max(10.0, 0.05 * img_h)
        if not (min(r_eye[1], l_eye[1]) - nose_tol <= nose[1] <= max(r_mouth[1], l_mouth[1]) + nose_tol):
            return False

        return True

    def _get_cascade_classifier(self, name: str):
        """
        Return per-thread OpenCV CascadeClassifier instance so concurrent requests remain
        thread-safe while preserving explicit monkeypatches on `self.<name>` in tests.
        """
        default_attr = getattr(self, "_default_cascades", {}).get(name)
        if name in self.__dict__ and self.__dict__[name] is not default_attr:
            return self.__dict__[name]

        cache = getattr(self._thread_local, "cascades", None)
        if cache is None:
            cache = {}
            self._thread_local.cascades = cache
        if name in cache:
            return cache[name]

        if not self._cascade_exists.get(name, False):
            cache[name] = None
            return None
        try:
            clf = cv2.CascadeClassifier(self._cascade_paths[name])
            cache[name] = clf
            return clf
        except Exception:
            return None

    def _get_yunet_detector(self):
        """Return per-thread OpenCV FaceDetectorYN instance so concurrent requests remain thread-safe."""
        detector = getattr(self._thread_local, "yunet_detector", None)
        if detector is not None:
            return detector
        if not self._yunet_exists:
            return None
        try:
            detector = cv2.FaceDetectorYN.create(
                self.yunet_model_path,
                "",
                (320, 320),
                score_threshold=0.6,
                nms_threshold=0.3,
                top_k=5000,
            )
            self._thread_local.yunet_detector = detector
            return detector
        except Exception:
            return None

    def _run_yunet_scale(
        self,
        cv2_img: np.ndarray,
        orig_w: int,
        orig_h: int,
        max_side: int,
        pad_fraction: float = 0.0,
    ) -> list[dict]:
        """
        Runs YuNet at a bounded detection resolution (with optional border padding for
        oversized close-up faces) and maps boxes/landmarks back to decoded pixel coords.
        """
        detector = self._get_yunet_detector()
        if detector is None:
            return []

        scale = min(1.0, max_side / float(max(1, max(orig_w, orig_h))))
        det_w = max(1, int(round(orig_w * scale)))
        det_h = max(1, int(round(orig_h * scale)))
        det_img = (
            cv2.resize(cv2_img, (det_w, det_h), interpolation=cv2.INTER_AREA)
            if scale < 1.0
            else cv2_img
        )

        pad_x = int(round(det_w * pad_fraction)) if pad_fraction > 0 else 0
        pad_y = int(round(det_h * pad_fraction)) if pad_fraction > 0 else 0
        if pad_x > 0 or pad_y > 0:
            border_color = tuple(int(v) for v in np.median(det_img[::8, ::8], axis=(0, 1)))
            det_img = cv2.copyMakeBorder(
                det_img,
                pad_y,
                pad_y,
                pad_x,
                pad_x,
                cv2.BORDER_CONSTANT,
                value=border_color,
            )

        canvas_h, canvas_w = det_img.shape[:2]
        detector.setInputSize((canvas_w, canvas_h))
        _ret, raw_faces = detector.detect(det_img)
        if raw_faces is None or len(raw_faces) == 0:
            return []

        candidates: list[dict] = []
        for face_row in raw_faces:
            score = float(face_row[14])
            if score < 0.55:
                continue

            raw_x = (float(face_row[0]) - pad_x) / scale
            raw_y = (float(face_row[1]) - pad_y) / scale
            raw_w = float(face_row[2]) / scale
            raw_h = float(face_row[3]) / scale

            fx = int(max(0, round(raw_x)))
            fy = int(max(0, round(raw_y)))
            fx2 = int(min(orig_w, round(raw_x + raw_w)))
            fy2 = int(min(orig_h, round(raw_y + raw_h)))
            fw = fx2 - fx
            fh = fy2 - fy
            if fw <= 0 or fh <= 0:
                continue

            mapped_row = np.array(
                [
                    raw_x,
                    raw_y,
                    raw_w,
                    raw_h,
                    (float(face_row[4]) - pad_x) / scale,
                    (float(face_row[5]) - pad_y) / scale,
                    (float(face_row[6]) - pad_x) / scale,
                    (float(face_row[7]) - pad_y) / scale,
                    (float(face_row[8]) - pad_x) / scale,
                    (float(face_row[9]) - pad_y) / scale,
                    (float(face_row[10]) - pad_x) / scale,
                    (float(face_row[11]) - pad_y) / scale,
                    (float(face_row[12]) - pad_x) / scale,
                    (float(face_row[13]) - pad_y) / scale,
                    score,
                ],
                dtype=np.float32,
            )

            roi = cv2_img[fy : fy + fh, fx : fx + fw]
            skin_ratio = self._calculate_skin_chrominance_ratio(roi)
            landmarks_ok = self._validate_landmarks(mapped_row, orig_w, orig_h)

            if skin_ratio >= 0.08 and landmarks_ok:
                lm = FacialLandmarks(
                    right_eye=(float(mapped_row[4]), float(mapped_row[5])),
                    left_eye=(float(mapped_row[6]), float(mapped_row[7])),
                    nose=(float(mapped_row[8]), float(mapped_row[9])),
                    mouth_right=(float(mapped_row[10]), float(mapped_row[11])),
                    mouth_left=(float(mapped_row[12]), float(mapped_row[13])),
                )
                candidates.append({
                    "box": BoundingBox(x=fx, y=fy, width=fw, height=fh),
                    "landmarks": lm,
                    "confidence": score,
                    "detector": "OpenCV YuNet CNN",
                    "area": fw * fh,
                    "skin_ratio": skin_ratio,
                })
        return candidates

    def compute_adaptive_face_crop_box(
        self,
        face_box: BoundingBox,
        img_w: int,
        img_h: int,
    ) -> BoundingBox:
        """
        Computes a padded facial crop around face_box covering forehead, cheeks, chin, and
        jawline wherever visible, then expands the shorter side symmetrically toward a
        1:1 square inside image bounds to preserve natural aspect ratio before normalization.
        """
        fx, fy, fw, fh = face_box.x, face_box.y, face_box.width, face_box.height
        pad_left = int(fw * 0.14)
        pad_right = int(fw * 0.14)
        pad_top = int(fh * 0.18)
        pad_bottom = int(fh * 0.12)

        x1 = max(0, fx - pad_left)
        y1 = max(0, fy - pad_top)
        x2 = min(img_w, fx + fw + pad_right)
        y2 = min(img_h, fy + fh + pad_bottom)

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
                extra = min(x1, rem)
                x1 -= extra
        elif ch < cw:
            diff = cw - ch
            add_top = min(y1, diff // 2)
            y1 -= add_top
            rem = diff - add_top
            add_bottom = min(img_h - y2, rem)
            y2 += add_bottom
            rem -= add_bottom
            if rem > 0 and y1 > 0:
                extra = min(y1, rem)
                y1 -= extra

        return BoundingBox(x=int(x1), y=int(y1), width=int(max(1, x2 - x1)), height=int(max(1, y2 - y1)))

    def _validate_face_completeness(
        self,
        face_box: BoundingBox,
        landmarks: Optional[FacialLandmarks],
        img_w: int,
        img_h: int,
    ) -> None:
        """
        Separates partially cropped / incomplete faces from valid faces and missing faces.
        Permits tight close-ups where all key facial landmarks remain visible inside the frame.
        """
        fx, fy, fw, fh = face_box.x, face_box.y, face_box.width, face_box.height
        box_aspect = fw / float(max(1, fh))

        if landmarks is not None:
            margin_x = max(3.0, img_w * 0.012)
            margin_y = max(3.0, img_h * 0.012)
            pts = [
                ("right eye", landmarks.right_eye),
                ("left eye", landmarks.left_eye),
                ("nose", landmarks.nose),
                ("mouth corner", landmarks.mouth_right),
                ("mouth corner", landmarks.mouth_left),
            ]
            for label, (px, py) in pts:
                if px < margin_x or px > (img_w - margin_x) or py < margin_y or py > (img_h - margin_y):
                    raise ImageQualityError(
                        error_code="FACE_INCOMPLETE",
                        message=(
                            f"The face appears partially cropped ({label} is too close to the frame edge). "
                            "Please upload an uncropped photo with your full face visible."
                        ),
                        detail={"clipped_feature": label, "face_box": face_box.model_dump()},
                    )

            # Reject if core forehead, chin, or cheek margins are sliced off at frame edges
            eye_dist = max(
                20.0,
                float(
                    np.hypot(
                        landmarks.left_eye[0] - landmarks.right_eye[0],
                        landmarks.left_eye[1] - landmarks.right_eye[1],
                    )
                ),
            )
            top_eye_y = min(landmarks.right_eye[1], landmarks.left_eye[1])
            max_mouth_y = max(landmarks.mouth_right[1], landmarks.mouth_left[1])
            min_eye_x = min(landmarks.right_eye[0], landmarks.left_eye[0])
            max_eye_x = max(landmarks.right_eye[0], landmarks.left_eye[0])

            if (fy <= 4) and (top_eye_y < eye_dist * 0.36):
                raise ImageQualityError(
                    error_code="FACE_INCOMPLETE",
                    message="The upper face or forehead appears cut off at the top edge. Please include your full face.",
                    detail={"clipped_edge": "top", "top_clearance_ratio": round(top_eye_y / eye_dist, 3)},
                )
            if (fy + fh >= img_h - 4) and ((img_h - max_mouth_y) < eye_dist * 0.32):
                raise ImageQualityError(
                    error_code="FACE_INCOMPLETE",
                    message="The lower face/chin appears cut off at the bottom edge. Please include your full face.",
                    detail={"clipped_edge": "bottom", "bottom_clearance_ratio": round((img_h - max_mouth_y) / eye_dist, 3)},
                )
            if ((fx <= 8) and (min_eye_x < eye_dist * 0.28)) or ((fx + fw >= img_w - 8) and ((img_w - max_eye_x) < eye_dist * 0.28)) or ((fx <= 8 or fx + fw >= img_w - 8) and box_aspect < 0.62):
                raise ImageQualityError(
                    error_code="FACE_INCOMPLETE",
                    message="One side of the face appears cut off at the frame edge. Please ensure your full face is visible.",
                    detail={"clipped_edge": "horizontal", "face_aspect": round(box_aspect, 3)},
                )
        else:
            if (fx <= 2 or fx + fw >= img_w - 2) and box_aspect < 0.62:
                raise ImageQualityError(
                    error_code="FACE_INCOMPLETE",
                    message="The face appears partially cropped along a side edge. Please ensure your full face is visible.",
                    detail={"clipped_edge": "horizontal", "face_aspect": round(box_aspect, 3)},
                )
            if (fy <= 2 or fy + fh >= img_h - 2) and (fh / float(max(1, fw))) < 0.72:
                raise ImageQualityError(
                    error_code="FACE_INCOMPLETE",
                    message="Top or bottom of the face appears cut off. Please include forehead, eyes, nose, and chin.",
                    detail={"clipped_edge": "vertical", "face_aspect": round(box_aspect, 3)},
                )

    def _evaluate_face_sharpness(self, gray_img: np.ndarray, face_box: BoundingBox) -> Tuple[float, float, float]:
        """
        Evaluates resolved detail inside the original face ROI BEFORE resizing.
        Uses both native Laplacian variance and canonical-scale (max side 256) Laplacian
        variance + P98 gradient magnitude so smooth skin under soft lighting is not
        confused with motion blur or upscaled low-resolution images.
        """
        fx, fy, fw, fh = face_box.x, face_box.y, face_box.width, face_box.height
        roi = gray_img[fy : fy + fh, fx : fx + fw]
        if roi.size == 0:
            return 0.0, 0.0, 0.0
        native_var = float(cv2.Laplacian(roi, cv2.CV_64F).var())
        scale = 256.0 / float(max(1, max(fw, fh)))
        nw = max(1, int(round(fw * scale)))
        nh = max(1, int(round(fh * scale)))
        interp = cv2.INTER_AREA if scale < 1.0 else cv2.INTER_LINEAR
        roi_256 = cv2.resize(roi, (nw, nh), interpolation=interp)
        lap_256 = cv2.Laplacian(roi_256, cv2.CV_64F)
        var_256 = float(lap_256.var())
        p98_256 = float(np.percentile(np.abs(lap_256), 98))
        return native_var, var_256, p98_256

    def validate_and_analyze_quality(
        self,
        file_bytes: bytes,
        filename: str = "",
        check_face: bool = True,
    ) -> Tuple[ImageQualityReport, np.ndarray, str]:
        """
        Validates image integrity, format, dimensions, blur, illumination, and face presence.

        Returns:
            Tuple of (ImageQualityReport, cv2_bgr_image, file_extension)
        Raises:
            ImageQualityError on any validation failure.
        """
        # 1. File Size Verification
        file_size = len(file_bytes)
        if file_size == 0:
            raise ImageQualityError(
                error_code="EMPTY_FILE",
                message="Uploaded file is empty (0 bytes).",
                detail={"file_size_bytes": 0},
            )
        if file_size < 1024:
            raise ImageQualityError(
                error_code="FILE_TOO_SMALL",
                message="Image file size is too small to be a valid photograph (minimum 1 KB).",
                detail={"file_size_bytes": file_size},
            )
        if file_size > settings.MAX_UPLOAD_SIZE_BYTES:
            max_mb = settings.MAX_UPLOAD_SIZE_BYTES // (1024 * 1024)
            raise ImageQualityError(
                error_code="FILE_TOO_LARGE",
                message=f"Image file size ({file_size / (1024 * 1024):.1f} MB) exceeds maximum limit of {max_mb} MB.",
                detail={"file_size_bytes": file_size, "max_bytes": settings.MAX_UPLOAD_SIZE_BYTES},
            )

        # 2. SHA-256 Checksum
        sha256_hash = hashlib.sha256(file_bytes).hexdigest()

        # 3. Pillow Format & Integrity Check
        try:
            pil_image = Image.open(io.BytesIO(file_bytes))
            # verify() detects corrupted image headers or truncated data
            pil_image.verify()
            img_format = pil_image.format
        except Exception as e:
            raise ImageQualityError(
                error_code="CORRUPTED_IMAGE",
                message=f"Corrupted or unreadable image file: {str(e)}",
                detail={"raw_error": str(e)},
            )

        # Map Pillow format to standard extension & mime
        format_map = {
            "JPEG": (".jpg", "image/jpeg"),
            "PNG": (".png", "image/png"),
            "WEBP": (".webp", "image/webp"),
        }
        if img_format not in format_map:
            raise ImageQualityError(
                error_code="UNSUPPORTED_FORMAT",
                message=f"Unsupported image format: {img_format}. Allowed formats: JPEG, PNG, WEBP.",
                detail={"detected_format": img_format, "allowed": list(format_map.keys())},
            )

        ext, _ = format_map[img_format]

        # Reopen to read dimensions (verify() invalidates image buffer)
        try:
            with Image.open(io.BytesIO(file_bytes)) as img_dims:
                width, height = img_dims.size
        except Exception as e:
            raise ImageQualityError(
                error_code="INVALID_DIMENSIONS",
                message=f"Unable to read image dimensions: {str(e)}",
            )

        # 4. Dimension Constraints
        if width < settings.MIN_IMAGE_DIMENSION or height < settings.MIN_IMAGE_DIMENSION:
            raise ImageQualityError(
                error_code="RESOLUTION_TOO_LOW",
                message=(
                    f"Image resolution ({width}x{height}) is too low. "
                    f"Minimum required is {settings.MIN_IMAGE_DIMENSION}x{settings.MIN_IMAGE_DIMENSION} pixels."
                ),
                detail={"width": width, "height": height, "min_dimension": settings.MIN_IMAGE_DIMENSION},
            )

        if width > settings.MAX_IMAGE_DIMENSION or height > settings.MAX_IMAGE_DIMENSION:
            raise ImageQualityError(
                error_code="RESOLUTION_TOO_HIGH",
                message=(
                    f"Image resolution ({width}x{height}) exceeds maximum limit "
                    f"of {settings.MAX_IMAGE_DIMENSION}x{settings.MAX_IMAGE_DIMENSION} pixels."
                ),
                detail={"width": width, "height": height, "max_dimension": settings.MAX_IMAGE_DIMENSION},
            )

        # 5. OpenCV Decoding (use decoded pixel shape so EXIF-oriented photos stay aligned)
        np_arr = np.frombuffer(file_bytes, np.uint8)
        cv2_img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
        if cv2_img is None:
            raise ImageQualityError(
                error_code="DECODE_FAILED",
                message="OpenCV could not decode the image stream. File may be damaged.",
            )

        height, width = cv2_img.shape[:2]
        gray = cv2.cvtColor(cv2_img, cv2.COLOR_BGR2GRAY)

        # 6. Brightness / Illumination Check (Must precede blur since darkness distorts gradients)
        avg_luminance = float(np.mean(gray))
        if avg_luminance < settings.MIN_BRIGHTNESS:
            raise ImageQualityError(
                error_code="IMAGE_TOO_DARK",
                message="Image is too dark / underexposed. Please take the photo in good lighting.",
                detail={"average_luminance": round(avg_luminance, 2), "threshold": settings.MIN_BRIGHTNESS},
            )

        if avg_luminance > settings.MAX_BRIGHTNESS:
            raise ImageQualityError(
                error_code="IMAGE_OVEREXPOSED",
                message=(
                    f"Image is overexposed or washed out (brightness: {avg_luminance:.1f}/255, "
                    f"maximum allowed: {settings.MAX_BRIGHTNESS:.1f}). "
                    "Please avoid direct flash or harsh glare."
                ),
                detail={"average_luminance": round(avg_luminance, 2), "threshold": settings.MAX_BRIGHTNESS},
            )

        # 7. Global Blur Metric (evaluated cleanly alongside face ROI to avoid false rejection on soft lighting)
        global_blur_var = float(cv2.Laplacian(gray, cv2.CV_64F).var())
        if not check_face and global_blur_var < settings.BLUR_THRESHOLD:
            raise ImageQualityError(
                error_code="IMAGE_BLURRY",
                message="Image is too blurry for reliable skin analysis. Please hold the camera steady.",
                detail={"blur_variance": round(global_blur_var, 2), "threshold": settings.BLUR_THRESHOLD},
            )

        # 8. Face Detection (OpenCV YuNet CNN with Haar Cascade Fallback)
        face_box = None
        face_crop_box = None
        face_landmarks = None
        face_count = 0
        face_selection_note = None
        detector_name = "None"
        effective_blur_var = global_blur_var

        if check_face:
            valid_faces = []

            # A. Try Deep Learning YuNet Detector across scales cleanly mapped back to (width, height):
            #    - Pass 1 (native up to 1600px): preserves multi-face & small/distant face precision
            #    - Pass 2 (max 320px): catches oversized close-ups larger than YuNet's native anchor receptive field
            #    - Pass 3 (max 320px + 30% median border): catches edge-to-edge full-frame close-ups
            if self.yunet_detector is not None:
                try:
                    img_area = float(max(1, width * height))
                    best_faces = self._run_yunet_scale(
                        cv2_img,
                        width,
                        height,
                        max_side=1600,
                        pad_fraction=0.0,
                    )
                    max_pass1_ratio = max((f["area"] / img_area for f in best_faces), default=0.0)
                    if not best_faces or max_pass1_ratio < 0.04:
                        closeup_faces = (
                            self._run_yunet_scale(
                                cv2_img,
                                width,
                                height,
                                max_side=320,
                                pad_fraction=0.0,
                            )
                            if max(width, height) > 360
                            else []
                        )
                        if not closeup_faces:
                            closeup_faces = self._run_yunet_scale(
                                cv2_img,
                                width,
                                height,
                                max_side=320,
                                pad_fraction=0.30,
                            )
                        if closeup_faces:
                            closeup_best_ratio = max(f["area"] / img_area for f in closeup_faces)
                            if not best_faces or closeup_best_ratio > max_pass1_ratio * 2.5:
                                best_faces = closeup_faces

                    valid_faces.extend(best_faces)
                    if len(valid_faces) > 0:
                        max_yunet_conf = max(f["confidence"] for f in valid_faces)
                        primary_box = max(valid_faces, key=lambda f: f["area"])["box"]
                        p_tuple = (primary_box.x, primary_box.y, primary_box.width, primary_box.height)
                        p_area = max(1, primary_box.width * primary_box.height)
                        candidate_too_small = (
                            primary_box.width < 90
                            or primary_box.height < 90
                            or (min(primary_box.width, primary_box.height) < 165 and (p_area / img_area) < 0.02)
                        )
                        # Reject tigers even when YuNet matches a small muzzle/eye patch at >= 0.64 confidence.
                        if self._has_tiger_coat_pattern(cv2_img, p_tuple) or (
                            (candidate_too_small or max_yunet_conf < 0.78)
                            and self._has_tiger_coat_pattern(cv2_img)
                        ):
                            raise ImageQualityError(
                                error_code="ANIMAL_IMAGE_REJECTED",
                                message="Animal Image Detected — Please Upload a Human Face.",
                                detail={"detected_type": "animal"},
                            )
                        # Check feline cascades when YuNet confidence is moderate/borderline or candidate is small
                        # (e.g. YuNet matching a small snout inside a full feline head), without overriding
                        # clear small-human portraits where cat_cascade is smaller or non-enclosing.
                        if max_yunet_conf < 0.72 or candidate_too_small:
                            cat_boxes = self._detect_animal_boxes(gray)
                            for cb in cat_boxes:
                                cb_area = max(1, cb[2] * cb[3])
                                overlaps_strong = max_yunet_conf < 0.64 and self._box_iou(p_tuple, cb) >= 0.35
                                enclosed_by_feline = (
                                    self._box_intersection_ratio(p_tuple, cb) >= 0.50
                                    and cb_area >= p_area * 1.4
                                )
                                if overlaps_strong or enclosed_by_feline:
                                    raise ImageQualityError(
                                        error_code="ANIMAL_IMAGE_REJECTED",
                                        message="Animal Image Detected — Please Upload a Human Face.",
                                        detail={"detected_type": "animal"},
                                    )
                        detector_name = "OpenCV YuNet CNN"
                except ImageQualityError:
                    raise
                except Exception:
                    pass

            # Check blur / recognized animal BEFORE unverified Haar fallback so textured animal coats
            # (e.g. orange tiger stripes matching skin chrominance) cannot trigger false Haar FACE_TOO_SMALL.
            if len(valid_faces) == 0:
                if global_blur_var < 15.0:
                    raise ImageQualityError(
                        error_code="IMAGE_BLURRY",
                        message="Image is too blurry for reliable skin analysis. Please hold the camera steady.",
                        detail={"blur_variance": round(global_blur_var, 2), "threshold": settings.BLUR_THRESHOLD},
                    )
                if self._has_tiger_coat_pattern(cv2_img):
                    raise ImageQualityError(
                        error_code="ANIMAL_IMAGE_REJECTED",
                        message="Animal Image Detected — Please Upload a Human Face.",
                        detail={"detected_type": "animal"},
                    )
                if global_blur_var < settings.BLUR_THRESHOLD:
                    raise ImageQualityError(
                        error_code="IMAGE_BLURRY",
                        message="Image is too blurry for reliable skin analysis. Please hold the camera steady.",
                        detail={"blur_variance": round(global_blur_var, 2), "threshold": settings.BLUR_THRESHOLD},
                    )
                if self._detect_animal(gray):
                    raise ImageQualityError(
                        error_code="ANIMAL_IMAGE_REJECTED",
                        message="Animal Image Detected — Please Upload a Human Face.",
                        detail={"detected_type": "animal"},
                    )

            # B. Fallback to corroborated Haar Cascade if YuNet found no human faces and no animal detected
            face_cascade = self._get_cascade_classifier("face_cascade")
            face_alt2_cascade = self._get_cascade_classifier("face_alt2_cascade")
            if len(valid_faces) == 0 and face_cascade is not None:
                haar_scale = min(1.0, 1200.0 / float(max(1, max(width, height))))
                if haar_scale < 1.0:
                    dw = max(1, int(round(width * haar_scale)))
                    dh = max(1, int(round(height * haar_scale)))
                    det_gray = cv2.resize(gray, (dw, dh), interpolation=cv2.INTER_AREA)
                else:
                    det_gray = gray
                haar_faces = face_cascade.detectMultiScale(
                    det_gray,
                    scaleFactor=1.08,
                    minNeighbors=5,
                    minSize=(50, 50),
                )
                min_haar_orig_dim = 100 if self.yunet_detector is not None else 50
                if len(haar_faces) > 0:
                    alt2_boxes: list[Tuple[int, int, int, int]] = []
                    if face_alt2_cascade is not None and not face_alt2_cascade.empty():
                        raw_alt2 = face_alt2_cascade.detectMultiScale(
                            det_gray,
                            scaleFactor=1.08,
                            minNeighbors=5,
                            minSize=(50, 50),
                        )
                        alt2_boxes = [(int(x), int(y), int(w_b), int(h_b)) for (x, y, w_b, h_b) in raw_alt2]
                    haar_cat_boxes = self._detect_animal_boxes(gray)
                    for (dx, dy, dw_box, dh_box) in haar_faces:
                        fx = int(max(0, round(dx / haar_scale)))
                        fy = int(max(0, round(dy / haar_scale)))
                        fx2 = int(min(width, round((dx + dw_box) / haar_scale)))
                        fy2 = int(min(height, round((dy + dh_box) / haar_scale)))
                        fw = fx2 - fx
                        fh = fy2 - fy
                        if fw < min_haar_orig_dim or fh < min_haar_orig_dim:
                            continue
                        haar_tuple = (fx, fy, fw, fh)
                        if self._has_tiger_coat_pattern(cv2_img, haar_tuple) or any(
                            self._box_iou(haar_tuple, cb) >= 0.25
                            or self._box_intersection_ratio(haar_tuple, cb) >= 0.45
                            for cb in haar_cat_boxes
                        ):
                            raise ImageQualityError(
                                error_code="ANIMAL_IMAGE_REJECTED",
                                message="Animal Image Detected — Please Upload a Human Face.",
                                detail={"detected_type": "animal"},
                            )
                        if not self._has_human_haar_corroboration(
                            det_gray,
                            (int(dx), int(dy), int(dw_box), int(dh_box)),
                            alt2_boxes,
                        ):
                            continue
                        roi = cv2_img[fy : fy + fh, fx : fx + fw]
                        skin_ratio = self._calculate_skin_chrominance_ratio(roi)
                        if skin_ratio >= 0.14:
                            valid_faces.append({
                                "box": BoundingBox(x=fx, y=fy, width=fw, height=fh),
                                "confidence": 0.70,
                                "detector": "OpenCV Haar Cascade",
                                "area": int(fw * fh),
                                "skin_ratio": skin_ratio,
                            })
                    if len(valid_faces) > 0:
                        detector_name = "OpenCV Haar Cascade"

            # C. When neither detector confirmed a human face, return NO_FACE_DETECTED
            if len(valid_faces) == 0:
                raise ImageQualityError(
                    error_code="NO_FACE_DETECTED",
                    message="No human face detected. Please upload a clear front-facing face photo.",
                    detail={"face_count": 0},
                )

            # D. Handle Multiple Faces: rank by prominence (area, center proximity, confidence)
            face_count = len(valid_faces)
            img_center_x = width / 2.0
            img_center_y = height / 2.0
            max_dist = np.hypot(img_center_x, img_center_y) or 1.0

            def _prominence_score(item: dict) -> float:
                b = item["box"]
                area_ratio = (b.width * b.height) / float(width * height)
                fc_x = b.x + b.width / 2.0
                fc_y = b.y + b.height / 2.0
                dist = np.hypot(fc_x - img_center_x, fc_y - img_center_y)
                center_score = max(0.0, 1.0 - (dist / max_dist))
                return (area_ratio * 0.5) + (center_score * 0.3) + (item["confidence"] * 0.2)

            valid_faces.sort(key=_prominence_score, reverse=True)
            primary_candidate = valid_faces[0]
            face_box = primary_candidate["box"]
            face_landmarks = primary_candidate.get("landmarks")

            if face_count > 1:
                face_selection_note = (
                    f"Multiple faces detected ({face_count}). "
                    "Skin analysis will focus on the primary face in the center of the frame."
                )

            # E. Face Completeness Check (separate cropped/partial faces cleanly)
            self._validate_face_completeness(face_box, face_landmarks, width, height)

            # F. Original Face-Region Resolution Validation (without rejecting crisp portraits by % area alone)
            face_area = face_box.width * face_box.height
            img_area = width * height
            min_orig_dim = 90
            min_distant_dim = 165
            min_distant_ratio = 0.02
            too_small_pixels = face_box.width < min_orig_dim or face_box.height < min_orig_dim
            too_distant = min(face_box.width, face_box.height) < min_distant_dim and (face_area / img_area) < min_distant_ratio
            if too_small_pixels or too_distant:
                raise ImageQualityError(
                    error_code="FACE_TOO_SMALL",
                    message=(
                        "The detected face is too small or lacks sufficient original resolution for accurate skin analysis. "
                        "Please upload a closer, higher-resolution face photo."
                    ),
                    detail={
                        "face_width": face_box.width,
                        "face_height": face_box.height,
                        "face_area_ratio": round(face_area / img_area, 4),
                        "min_original_face_px": min_orig_dim,
                    },
                )

            # G. Pre-resize Face-Region Detail & Blur Evaluation (catches genuine blur & upscaled low-res faces,
            #    while preserving smooth skin under soft diffused lighting)
            native_var, face_256_var, face_256_p98 = self._evaluate_face_sharpness(gray, face_box)
            if face_256_var < 22.0 or face_256_p98 < 13.5:
                raise ImageQualityError(
                    error_code="IMAGE_BLURRY",
                    message=(
                        "The detected face appears blurry or enlarged from a low-resolution source. "
                        "Please upload a sharp, in-focus face photograph."
                    ),
                    detail={
                        "blur_variance": round(global_blur_var, 2),
                        "face_sharpness_256": round(face_256_var, 2),
                        "face_edge_p98": round(face_256_p98, 2),
                        "native_face_variance": round(native_var, 2),
                    },
                )

            effective_blur_var = max(global_blur_var, face_256_var)
            face_crop_box = self.compute_adaptive_face_crop_box(face_box, width, height)

        report = ImageQualityReport(
            width=width,
            height=height,
            file_size_bytes=file_size,
            blur_variance=round(effective_blur_var, 2),
            average_luminance=round(avg_luminance, 2),
            face_detected=(face_count > 0),
            face_count=face_count,
            face_box=face_box,
            face_crop_box=face_crop_box,
            face_landmarks=face_landmarks,
            is_valid=True,
            sha256_hash=sha256_hash,
            face_selection_note=face_selection_note,
            detector_used=detector_name if check_face else None,
        )

        return report, cv2_img, ext

    def save_image_privately(self, file_bytes: bytes, extension: str) -> Tuple[str, str, Path]:
        """
        Stores image bytes in private, isolated storage with a random UUID filename.

        Returns:
            Tuple of (image_id, storage_key, absolute_filepath)
        """
        image_id = str(uuid.uuid4())
        clean_ext = extension if extension.startswith(".") else f".{extension}"
        filename = f"{image_id}{clean_ext}"
        storage_key = f"uploads/{filename}"
        dest_path = settings.UPLOAD_DIR / filename

        with open(dest_path, "wb") as f:
            f.write(file_bytes)

        return image_id, storage_key, dest_path


# Global singleton processor instance
image_processor = ImageProcessor()
