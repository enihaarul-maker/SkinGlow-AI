import uuid
from datetime import datetime, timezone
import pytest
from httpx import AsyncClient

from app.core.database import get_db
from app.main import app
from app.models.analysis import Analysis, AnalysisMetric, ImageMetadata
from tests.test_dark_spots_regression import _generate_face_with_features


async def _register_and_login(client: AsyncClient, email: str) -> tuple[str, dict]:
    pw = "SecurePassword123!"
    reg = await client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": pw, "full_name": "Explainability Tester"},
    )
    user_id = reg.json()["id"]
    login = await client.post("/api/v1/auth/login", json={"email": email, "password": pw})
    headers = {"Authorization": f"Bearer {login.json()['access_token']}"}
    return user_id, headers


@pytest.mark.asyncio
async def test_scan_returns_complete_explanation_and_consistent_weights(client: AsyncClient):
    """Verify /scan returns full explainability telemetry matching overall weighted formula."""
    _, headers = await _register_and_login(client, "expl.full@example.com")

    spots = [(-85, 25, 11), (-65, 55, 10), (80, 20, 12), (95, 50, 10)]
    portrait = _generate_face_with_features(spot_specs=spots, under_eye_chin_shadows=True)

    res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("portrait.jpg", portrait, "image/jpeg")},
    )
    assert res.status_code == 200
    data = res.json()

    expl = data["explanation"]
    assert expl is not None
    assert expl["is_heuristic"] is True
    assert expl["is_legacy_fallback"] is False

    overall = expl["overall"]
    assert overall["overall_score"] == data["overall_score"]
    assert "0.30 × Acne" in overall["formula"]
    assert len(overall["contributions"]) == 4

    # Verify weighted sum matches overall_score
    recomputed = round(sum(c["weight"] * c["score"] for c in overall["contributions"]), 1)
    assert recomputed == data["overall_score"]

    # Verify all 4 metric explanations exist with actual measured features
    metrics_by_key = {m["metric_key"]: m for m in expl["metrics"]}
    assert set(metrics_by_key.keys()) == {"acne", "redness", "dark_spots", "dryness"}

    assert "candidate_count" in metrics_by_key["acne"]["measured_features"]
    assert "median_lab_a" in metrics_by_key["redness"]["measured_features"]
    assert "candidate_count" in metrics_by_key["dark_spots"]["measured_features"]
    assert "roughness_index" in metrics_by_key["dryness"]["measured_features"]

    # Texture must never fabricate spatial overlay boxes
    tex = metrics_by_key["dryness"]
    assert tex["supports_spatial_overlay"] is False
    assert tex["candidate_regions"] == []
    assert "global" in tex["overlay_limitation"].lower()

    # Dark spots detected real candidates with normalized [0..1] boxes
    ds = metrics_by_key["dark_spots"]
    assert ds["supports_spatial_overlay"] is True
    assert len(ds["candidate_regions"]) >= 1
    for box in ds["candidate_regions"]:
        assert 0.0 <= box["x"] <= 1.0
        assert 0.0 <= box["y"] <= 1.0
        assert 0.0 < box["width"] <= 1.0
        assert 0.0 < box["height"] <= 1.0

    # Image quality & face detection fields
    iq = expl["image_quality"]
    assert iq["canonical_face_size"] == 256
    assert iq["face_detected"] is True
    assert iq["blur_variance"] >= 60.0
    assert iq["face_box_normalized"] is not None
    assert len(expl["limitations"]) >= 3


@pytest.mark.asyncio
async def test_explanation_persisted_across_latest_and_get_by_id(client: AsyncClient):
    """Verify persisted explanation telemetry is returned identically by /latest and /{id}."""
    _, headers = await _register_and_login(client, "expl.persist@example.com")
    portrait = _generate_face_with_features(under_eye_chin_shadows=True)

    scan_res = await client.post(
        "/api/v1/analysis/scan",
        headers=headers,
        files={"file": ("face.jpg", portrait, "image/jpeg")},
    )
    assert scan_res.status_code == 200
    scan_data = scan_res.json()
    scan_id = scan_data["id"]

    latest_res = await client.get("/api/v1/analysis/latest", headers=headers)
    assert latest_res.status_code == 200
    assert latest_res.json()["explanation"] == scan_data["explanation"]

    by_id_res = await client.get(f"/api/v1/analysis/{scan_id}", headers=headers)
    assert by_id_res.status_code == 200
    assert by_id_res.json()["explanation"] == scan_data["explanation"]


@pytest.mark.asyncio
async def test_legacy_scan_without_explanation_record_is_backward_compatible(client: AsyncClient):
    """Verify older scan records without an AnalysisExplanationRecord return a clean fallback."""
    user_id, headers = await _register_and_login(client, "expl.legacy@example.com")
    legacy_id = uuid.uuid4()

    db_gen = app.dependency_overrides[get_db]()
    db = await db_gen.__anext__()
    try:
        db.add(
            Analysis(
                id=legacy_id,
                user_id=uuid.UUID(user_id),
                image_s3_key="uploads/legacy_test.jpg",
                overall_score=84.5,
                confidence_score=0.88,
                quality_status="PASSED",
                comparison_notes="Legacy scan",
                analyzed_at=datetime.now(timezone.utc),
            )
        )
        for cond, sc, sev in [
            ("acne", 90.0, 0.071),
            ("redness", 85.0, 0.143),
            ("dark_spots", 80.0, 0.214),
            ("dryness", 81.2, 0.197),
        ]:
            db.add(
                AnalysisMetric(
                    id=uuid.uuid4(),
                    analysis_id=legacy_id,
                    condition_name=cond,
                    score=sc,
                    severity_level=sev,
                    confidence=0.88,
                )
            )
        db.add(
            ImageMetadata(
                id=uuid.uuid4(),
                analysis_id=legacy_id,
                file_hash_sha256="a" * 64,
                width_px=640,
                height_px=480,
                blur_variance=110.0,
                average_luminance=135.0,
                file_size_bytes=50000,
            )
        )
        await db.commit()
    finally:
        await db_gen.aclose()

    res = await client.get(f"/api/v1/analysis/{legacy_id}", headers=headers)
    assert res.status_code == 200
    data = res.json()
    expl = data["explanation"]
    assert expl is not None
    assert expl["is_legacy_fallback"] is True
    assert expl["overall"]["overall_score"] == 84.5
    assert len(expl["metrics"]) == 4
    for m in expl["metrics"]:
        assert m["candidate_regions"] == []
