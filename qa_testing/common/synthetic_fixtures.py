"""Shared deterministic synthetic image generators for SkinGlow AI QA suites."""

from __future__ import annotations

import io
import cv2
import numpy as np
from PIL import Image


def make_synthetic_face_bytes(
    width: int = 400,
    height: int = 400,
    face_scale: float = 0.60,
    blur: bool = False,
    dark: bool = False,
    bright: bool = False,
    checkerboard: bool = False,
    img_format: str = "JPEG",
) -> bytes:
    """Create a deterministic YuNet- and Haar-detectable synthetic face or negative-control image."""
    img = np.full((height, width, 3), 160, dtype=np.uint8)

    if checkerboard:
        for y in range(0, height, 20):
            for x in range(0, width, 20):
                img[y : y + 20, x : x + 20] = 205 if ((y // 20 + x // 20) % 2 == 0) else 75
    else:
        cx, cy = width // 2, height // 2
        radius = max(14, int(min(width, height) * (face_scale / 2.0)))
        cv2.circle(img, (cx, cy), radius, (152, 170, 215), -1)
        edx = max(5, int(radius * 0.33))
        edy = max(4, int(radius * 0.25))
        er = max(2, int(radius * 0.14))
        # Eyebrows, bright sclera + dark iris eyes, shaded nose, and mouth
        cv2.ellipse(
            img,
            (cx - edx, cy - edy - max(2, int(radius * 0.20))),
            (max(3, int(radius * 0.22)), max(2, int(radius * 0.045))),
            -5,
            0,
            360,
            (55, 50, 55),
            -1,
        )
        cv2.ellipse(
            img,
            (cx + edx, cy - edy - max(2, int(radius * 0.20))),
            (max(3, int(radius * 0.22)), max(2, int(radius * 0.045))),
            5,
            0,
            360,
            (55, 50, 55),
            -1,
        )
        cv2.circle(img, (cx - edx, cy - edy), er, (245, 245, 245), -1)
        cv2.circle(img, (cx - edx, cy - edy), max(1, int(er * 0.55)), (35, 35, 35), -1)
        cv2.circle(img, (cx + edx, cy - edy), er, (245, 245, 245), -1)
        cv2.circle(img, (cx + edx, cy - edy), max(1, int(er * 0.55)), (35, 35, 35), -1)
        cv2.ellipse(
            img,
            (cx, cy + int(radius * 0.08)),
            (max(2, int(radius * 0.08)), max(3, int(radius * 0.14))),
            0,
            0,
            360,
            (120, 130, 175),
            -1,
        )
        cv2.ellipse(
            img,
            (cx, cy + int(radius * 0.45)),
            (max(4, int(radius * 0.33)), max(2, int(radius * 0.13))),
            0,
            0,
            180,
            (75, 70, 175),
            -1,
        )

    if blur:
        img = cv2.GaussianBlur(img, (41, 41), 0)
    elif dark:
        img = (img * 0.1).astype(np.uint8)
    elif bright:
        img = np.clip(img.astype(np.int32) + 120, 0, 255).astype(np.uint8)

    pil_img = Image.fromarray(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    buf = io.BytesIO()
    pil_img.save(buf, format=img_format, quality=95)
    return buf.getvalue()
