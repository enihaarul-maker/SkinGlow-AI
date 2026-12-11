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
    """Create a deterministic synthetic face or negative-control image without real photographs."""
    img = np.full((height, width, 3), 130, dtype=np.uint8)

    if checkerboard:
        for y in range(0, height, 20):
            for x in range(0, width, 20):
                img[y : y + 20, x : x + 20] = 205 if ((y // 20 + x // 20) % 2 == 0) else 75
    else:
        cx, cy = width // 2, height // 2
        radius = max(14, int(min(width, height) * (face_scale / 2.0)))
        cv2.circle(img, (cx, cy), radius, (140, 160, 215), -1)
        eye_dx = max(6, int(radius * 0.333))
        eye_dy = max(5, int(radius * 0.333))
        eye_r = max(3, int(radius * 0.15))
        cv2.circle(img, (cx - eye_dx, cy - eye_dy), eye_r, (40, 40, 40), -1)
        cv2.circle(img, (cx + eye_dx, cy - eye_dy), eye_r, (40, 40, 40), -1)
        cv2.line(
            img,
            (cx, cy - max(4, int(radius * 0.167))),
            (cx, cy + max(4, int(radius * 0.167))),
            (70, 70, 70),
            max(2, radius // 30),
        )
        cv2.ellipse(
            img,
            (cx, cy + int(radius * 0.458)),
            (max(6, int(radius * 0.375)), max(3, int(radius * 0.15))),
            0,
            0,
            180,
            (40, 40, 40),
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
