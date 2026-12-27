import asyncio
from email.utils import formatdate
import hashlib
import json
import os
import stat
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional
from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse, Response
from sqlalchemy import desc, func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased, joinedload, noload, selectinload

from app.api.deps import get_current_active_user
from app.core.config import settings
from app.core.database import get_db
from app.models.analysis import Analysis, AnalysisExplanationRecord, AnalysisMetric, ImageMetadata, Recommendation
from app.models.user import Profile, User
from app.schemas.analysis import (
    AnalysisExplanation,
    AnalysisHistoryItem,
    AnalysisHistoryResponse,
    AnalysisResponse,
    ConditionMetricDetail,
    ImageQualityExplanation,
    ImageQualityReport,
    ImageUploadResponse,
    MetricExplanation,
    OverallScoreExplanation,
    RecommendationDetail,
)
from app.services.image_processor import ImageQualityError, image_processor
from app.services.recommendation_engine import recommendation_engine
from app.services.skin_analyzer import skin_analyzer

router = APIRouter()


def _build_legacy_explanation_fallback(
    analysis: Analysis,
    metrics_map: dict,
    acne_score: float,
    redness_score: float,
    dark_spots_score: float,
    dryness_score: float,
    legacy_image_metadata: Optional[ImageMetadata] = None,
) -> AnalysisExplanation:
    """
    Constructs a truthful partial explanation for older scan records created before
    detailed intermediate telemetry persistence was added.
    """
    metric_specs = [
        ("acne", "Acne", acne_score, 0.30, "density = (count / interior_px) * 10000; score = 95.0 - 70.0 * severity"),
        ("redness", "Redness", redness_score, 0.25, "spread_excess + erythema_ratio; score = 95.0 - 70.0 * severity"),
        ("dark_spots", "Dark Spots", dark_spots_score, 0.25, "spot_area_ratio + spot_density; score = 95.0 - 70.0 * severity"),
        ("dryness", "Texture", dryness_score, 0.20, "roughness_index (mean/P75 L* residual); score = 95.0 - 70.0 * severity"),
    ]
    metric_explanations: list[MetricExplanation] = []
    contributions: list[dict] = []
    for key, label, score_val, weight, formula in metric_specs:
        m_row = metrics_map.get(key)
        sev_val = round(float(m_row.severity_level), 4) if m_row is not None else round(max(0.0, (95.0 - score_val) / 70.0), 4)
        contrib = round(weight * score_val, 2)
        contributions.append({
            "metric_key": key,
            "display_name": label,
            "weight": weight,
            "score": score_val,
            "weighted_contribution": contrib,
        })
        metric_explanations.append(
            MetricExplanation(
                metric_key=key,
                display_name=label,
                score=score_val,
                weight=weight,
                weighted_contribution=contrib,
                raw_severity=sev_val,
                formula=formula,
                measured_features={"stored_severity_level": sev_val},
                thresholds_and_parameters={"legacy_record": True},
                influencing_factors=[
                    "Detailed intermediate pixel counts were not stored for this earlier scan; showing persisted score and severity."
                ],
                summary=f"Recorded {label} score {score_val:.1f}/100 (severity {sev_val:.3f}).",
                supports_spatial_overlay=False,
                overlay_limitation="Spatial region boxes are only available for scans analyzed after explainability persistence was enabled.",
                candidate_regions=[],
            )
        )

    img_meta = legacy_image_metadata if legacy_image_metadata is not None else analysis.image_metadata
    blur_val = float(img_meta.blur_variance) if img_meta is not None else 0.0
    lum_val = float(img_meta.average_luminance) if img_meta is not None else 0.0
    w_px = int(img_meta.width_px) if img_meta is not None else 0
    h_px = int(img_meta.height_px) if img_meta is not None else 0
    sharp_f = round(min(1.0, blur_val / 150.0), 4) if img_meta is not None else 0.0
    illum_f = round(max(0.0, 1.0 - (abs(lum_val - 128.0) / 100.0)), 4) if img_meta is not None else 0.0

    return AnalysisExplanation(
        is_heuristic=True,
        is_legacy_fallback=True,
        overall=OverallScoreExplanation(
            overall_score=analysis.overall_score,
            formula="0.30 × Acne + 0.25 × Redness + 0.25 × Dark Spots + 0.20 × Texture",
            contributions=contributions,
            raw_weighted_sum=round(sum(c["weighted_contribution"] for c in contributions), 2),
            methodology_note="Reconstructed weighted breakdown from stored metric scores (earlier scan record).",
        ),
        metrics=metric_explanations,
        image_quality=ImageQualityExplanation(
            image_width=w_px,
            image_height=h_px,
            canonical_face_size=256,
            blur_variance=round(blur_val, 2),
            blur_threshold=float(settings.BLUR_THRESHOLD),
            average_luminance=round(lum_val, 2),
            luminance_bounds=[float(settings.MIN_BRIGHTNESS), float(settings.MAX_BRIGHTNESS)],
            face_detected=True,
            face_count=1,
            detector_used=None,
            face_selection_note=None,
            face_box_normalized=None,
            face_coverage_ratio=None,
            skin_pixel_count=None,
            interior_skin_pixel_count=None,
            skin_coverage_ratio=None,
            sharpness_factor=sharp_f,
            illumination_factor=illum_f,
            confidence_score=analysis.confidence_score,
            confidence_formula=(
                "clip(0.35*min(1, skin_cov*2.5) + 0.25*min(1, face_cov*4.0) + "
                "0.20*sharpness_factor + 0.20*illum_factor, 0.15, 0.98)"
            ),
            quality_status=analysis.quality_status,
        ),
        limitations=[
            "Experimental OpenCV image-processing heuristics only — not a clinically validated or trained medical diagnosis model.",
            "This earlier scan record predates detailed intermediate explainability storage; pixel-level counts and candidate overlays are unavailable.",
        ],
    )


def _build_analysis_response(
    analysis: Analysis,
    legacy_image_metadata: Optional[ImageMetadata] = None,
    parsed_explanation: Optional[AnalysisExplanation] = None,
) -> AnalysisResponse:
    """Builds a standardized AnalysisResponse matching both API specs and Flutter AnalysisModel."""
    metrics_map = {m.condition_name: m for m in (analysis.metrics or [])}
    acne_score = metrics_map.get("acne").score if "acne" in metrics_map else 70.0
    redness_score = metrics_map.get("redness").score if "redness" in metrics_map else 70.0
    dryness_score = metrics_map.get("dryness").score if "dryness" in metrics_map else 70.0
    dark_spots_score = metrics_map.get("dark_spots").score if "dark_spots" in metrics_map else 70.0

    recommendations_list = [f"{r.title}: {r.description}" for r in (analysis.recommendations or [])]
    recommendations_json = json.dumps(recommendations_list)

    metrics_detail = [
        ConditionMetricDetail(
            condition_name=m.condition_name,
            score=m.score,
            severity_level=m.severity_level,
            confidence=m.confidence,
        )
        for m in (analysis.metrics or [])
    ]

    recs_detail = [
        RecommendationDetail(
            category=r.category,
            title=r.title,
            description=r.description,
            contraindications=r.contraindications,
            priority_order=r.priority_order,
        )
        for r in (analysis.recommendations or [])
    ]

    explanation_obj: Optional[AnalysisExplanation] = parsed_explanation
    if explanation_obj is None and getattr(analysis, "explanation_record", None) is not None and analysis.explanation_record.explanation_json:
        try:
            explanation_obj = AnalysisExplanation.model_validate_json(analysis.explanation_record.explanation_json)
        except Exception:
            explanation_obj = None

    if explanation_obj is None:
        explanation_obj = _build_legacy_explanation_fallback(
            analysis=analysis,
            metrics_map=metrics_map,
            acne_score=acne_score,
            redness_score=redness_score,
            dark_spots_score=dark_spots_score,
            dryness_score=dryness_score,
            legacy_image_metadata=legacy_image_metadata,
        )

    return AnalysisResponse(
        id=str(analysis.id),
        user_id=str(analysis.user_id),
        image_path=analysis.image_s3_key,
        analysis_date=analysis.analyzed_at.isoformat(),
        overall_score=analysis.overall_score,
        acne_score=acne_score,
        redness_score=redness_score,
        dryness_score=dryness_score,
        dark_spots_score=dark_spots_score,
        recommendations=recommendations_json,
        comparison_notes=analysis.comparison_notes,
        confidence_score=analysis.confidence_score,
        quality_status=analysis.quality_status,
        disclaimer=(
            "Educational and cosmetic indicators only. These experimental image-processing "
            "heuristics do not measure clinical disease severity or stratum corneum hydration, "
            "and do not constitute medical diagnosis or advice."
        ),
        metrics_breakdown=metrics_detail,
        recommendations_detail=recs_detail,
        explanation=explanation_obj,
    )


@router.get("/quality-criteria", summary="Get image quality validation criteria")
async def get_quality_criteria():
    """Returns the strict criteria required for facial image analysis."""
    return {
        "max_file_size_mb": settings.MAX_UPLOAD_SIZE_BYTES // (1024 * 1024),
        "allowed_formats": ["JPEG", "PNG", "WEBP"],
        "min_dimension_px": settings.MIN_IMAGE_DIMENSION,
        "max_dimension_px": settings.MAX_IMAGE_DIMENSION,
        "blur_threshold_variance": settings.BLUR_THRESHOLD,
        "min_brightness": settings.MIN_BRIGHTNESS,
        "max_brightness": settings.MAX_BRIGHTNESS,
        "face_detection_required": True,
    }


@router.post(
    "/upload",
    response_model=ImageUploadResponse,
    status_code=status.HTTP_200_OK,
    summary="Upload and validate facial image quality",
)
async def upload_image(
    file: UploadFile = File(..., description="Facial photograph (JPEG, PNG, WEBP)"),
    current_user: User = Depends(get_current_active_user),
):
    """
    Validates the uploaded facial photograph for clarity, illumination, dimensions, and face presence.
    Stores the validated image in private storage under a random UUID.
    Does not expose the file to the public internet.
    """
    try:
        file_bytes = await file.read()
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail={"error_code": "READ_ERROR", "message": f"Failed to read file stream: {str(e)}"},
        )

    try:
        report, _cv2_img, ext = await asyncio.to_thread(
            image_processor.validate_and_analyze_quality,
            file_bytes=file_bytes,
            filename=file.filename or "",
            check_face=True,
        )
    except ImageQualityError as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail={
                "error_code": e.error_code,
                "message": e.message,
                **e.detail,
            },
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail={"error_code": "PROCESSING_ERROR", "message": f"Internal image processing error: {str(e)}"},
        )

    # Save to private isolated storage
    image_id, storage_key, _dest_path = await asyncio.to_thread(
        image_processor.save_image_privately,
        file_bytes=file_bytes,
        extension=ext,
    )

    return ImageUploadResponse(
        status="success",
        message="Image passed all quality checks and is stored securely.",
        image_id=image_id,
        storage_key=storage_key,
        quality_report=report,
    )


@router.post(
    "/scan",
    response_model=AnalysisResponse,
    status_code=status.HTTP_200_OK,
    summary="Perform complete facial skin analysis and generate personalized routine",
)
async def analyze_skin_scan(
    file: UploadFile = File(..., description="Facial photograph (JPEG, PNG, WEBP)"),
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Complete end-to-end facial skin analysis pipeline:
    1. Validates image quality, blur, illumination, and face presence.
    2. Stores image securely in private storage (not publicly exposed).
    3. Extracts four explainable cosmetic skin indicators (acne, redness, dark spots, roughness).
    4. Generates an allergy-safe personalized routine using user profile.
    5. Calculates comparative deltas against user's prior scans.
    6. Persists all relational records in PostgreSQL associated with the authenticated user.
    """
    try:
        file_bytes = await file.read()
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail={"error_code": "READ_ERROR", "message": f"Failed to read file stream: {str(e)}"},
        )

    # 1. Validation & Quality Verification
    try:
        quality_report, cv2_img, ext = await asyncio.to_thread(
            image_processor.validate_and_analyze_quality,
            file_bytes=file_bytes,
            filename=file.filename or "",
            check_face=True,
        )
    except ImageQualityError as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail={
                "error_code": e.error_code,
                "message": e.message,
                **e.detail,
            },
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail={"error_code": "PROCESSING_ERROR", "message": f"Image processing failed: {str(e)}"},
        )

    # 2. Secure Private Storage
    _image_id, storage_key, _dest_path = await asyncio.to_thread(
        image_processor.save_image_privately,
        file_bytes=file_bytes,
        extension=ext,
    )

    # 3. Explainable Computer Vision Analysis
    analysis_result = await asyncio.to_thread(
        skin_analyzer.analyze_facial_skin,
        bgr_image=cv2_img,
        face_box=quality_report.face_box,
        quality_report=quality_report,
    )

    # 4. Load User Profile for Allergy-Safe Recommendations
    profile_res = await db.execute(select(Profile).where(Profile.user_id == current_user.id))
    profile = profile_res.scalar_one_or_none()
    user_skin_type = profile.skin_type if profile else "Normal"
    user_allergies = profile.allergies if profile else None

    # 5. Generate Skincare Routine
    recommendation_items = await asyncio.to_thread(
        recommendation_engine.generate_recommendations,
        metrics=analysis_result.metrics,
        skin_type=user_skin_type,
        allergies=user_allergies,
    )

    # 6. Comparative Tracking (Delta against prior scan)
    prev_res = await db.execute(
        select(Analysis)
        .where(Analysis.user_id == current_user.id)
        .order_by(desc(Analysis.analyzed_at))
        .limit(1)
    )
    prev_analysis = prev_res.scalar_one_or_none()

    if prev_analysis is not None:
        overall_diff = round(analysis_result.overall_score - prev_analysis.overall_score, 1)
        sign = "+" if overall_diff >= 0 else ""
        date_str = prev_analysis.analyzed_at.strftime("%b %d, %Y")
        comparison_notes = f"Overall cosmetic index shifted by {sign}{overall_diff} points compared to scan on {date_str}."
        if quality_report.face_selection_note:
            comparison_notes = f"{quality_report.face_selection_note} {comparison_notes}"
        elif analysis_result.advisory_notes:
            comparison_notes += f" ({analysis_result.advisory_notes})"
    else:
        comparison_notes = "Baseline scan established. Track your progress with subsequent scans."
        if quality_report.face_selection_note:
            comparison_notes = f"{quality_report.face_selection_note} {comparison_notes}"
        elif analysis_result.advisory_notes:
            comparison_notes += f" ({analysis_result.advisory_notes})"

    # 7. Atomic Database Persistence in PostgreSQL
    new_analysis = Analysis(
        id=uuid.uuid4(),
        user_id=current_user.id,
        image_s3_key=storage_key,
        overall_score=analysis_result.overall_score,
        confidence_score=analysis_result.confidence_score,
        quality_status=analysis_result.quality_status,
        comparison_notes=comparison_notes,
        analyzed_at=datetime.now(timezone.utc),
    )
    db.add(new_analysis)

    # Add 4 condition metrics
    for cond_name, m_res in analysis_result.metrics.items():
        db.add(
            AnalysisMetric(
                id=uuid.uuid4(),
                analysis_id=new_analysis.id,
                condition_name=cond_name,
                score=m_res.score,
                severity_level=m_res.severity_level,
                confidence=m_res.confidence,
            )
        )

    # Add routine recommendations
    for r_item in recommendation_items:
        db.add(
            Recommendation(
                id=uuid.uuid4(),
                analysis_id=new_analysis.id,
                category=r_item.category,
                title=r_item.title,
                description=r_item.description,
                contraindications=r_item.contraindications,
                priority_order=r_item.priority_order,
            )
        )

    # Add image metadata
    db.add(
        ImageMetadata(
            id=uuid.uuid4(),
            analysis_id=new_analysis.id,
            file_hash_sha256=quality_report.sha256_hash,
            width_px=quality_report.width,
            height_px=quality_report.height,
            blur_variance=quality_report.blur_variance,
            average_luminance=quality_report.average_luminance,
            file_size_bytes=quality_report.file_size_bytes,
        )
    )

    # Persist structured explainability telemetry
    if analysis_result.explanation is not None:
        db.add(
            AnalysisExplanationRecord(
                id=uuid.uuid4(),
                analysis_id=new_analysis.id,
                explanation_json=analysis_result.explanation.model_dump_json(),
            )
        )

    await db.commit()

    # Re-query with eager-loaded relationships
    stmt = (
        select(Analysis)
        .where(Analysis.id == new_analysis.id)
    )
    saved_res = await db.execute(stmt)
    saved_analysis = saved_res.scalar_one()

    return _build_analysis_response(saved_analysis)


_HISTORY_COUNT_ALIAS = aliased(Analysis)


def _history_metric_subq(condition_name: str):
    """Correlated index lookup for a single metric score on an analysis row."""
    return (
        select(AnalysisMetric.score)
        .where(
            AnalysisMetric.analysis_id == Analysis.id,
            AnalysisMetric.condition_name == condition_name,
        )
        .limit(1)
        .scalar_subquery()
    )


# NOTE: /history and /latest MUST be registered before /{analysis_id} to prevent path conflicts
@router.get(
    "/history",
    response_model=AnalysisHistoryResponse,
    summary="Get user analysis history for progress tracking charts",
)
async def get_user_analysis_history(
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Retrieves the authenticated user's analysis history ordered by date.
    Strictly isolates data to the current user.
    """
    # Fetch paginated rows, the 4 metric scores, and total matching row count in a single
    # index-backed query so SQLite/PostgreSQL avoid window-function temp B-trees and a second round-trip.
    total_subq = (
        select(func.count(_HISTORY_COUNT_ALIAS.id))
        .where(_HISTORY_COUNT_ALIAS.user_id == current_user.id)
        .scalar_subquery()
        .label("_total_count")
    )
    query = (
        select(
            Analysis.id,
            Analysis.image_s3_key,
            Analysis.analyzed_at,
            Analysis.overall_score,
            Analysis.quality_status,
            Analysis.confidence_score,
            func.coalesce(_history_metric_subq("acne"), 70.0).label("acne_score"),
            func.coalesce(_history_metric_subq("redness"), 70.0).label("redness_score"),
            func.coalesce(_history_metric_subq("dryness"), 70.0).label("dryness_score"),
            func.coalesce(_history_metric_subq("dark_spots"), 70.0).label("dark_spots_score"),
            total_subq,
        )
        .where(Analysis.user_id == current_user.id)
        .order_by(desc(Analysis.analyzed_at))
        .limit(limit)
        .offset(offset)
    )
    rows = (await db.execute(query)).all()

    if rows:
        total_count = int(rows[0]._total_count or 0)
    elif offset > 0:
        count_stmt = select(func.count(Analysis.id)).where(Analysis.user_id == current_user.id)
        total_count = int((await db.execute(count_stmt)).scalar() or 0)
    else:
        total_count = 0

    items = [
        AnalysisHistoryItem(
            id=str(row.id),
            image_path=row.image_s3_key,
            analysis_date=row.analyzed_at.isoformat(),
            overall_score=row.overall_score,
            acne_score=float(row.acne_score),
            redness_score=float(row.redness_score),
            dryness_score=float(row.dryness_score),
            dark_spots_score=float(row.dark_spots_score),
            quality_status=row.quality_status,
            confidence_score=row.confidence_score,
        )
        for row in rows
    ]

    return AnalysisHistoryResponse(
        items=items,
        total=total_count,
        limit=limit,
        offset=offset,
    )


@router.get(
    "/latest",
    response_model=AnalysisResponse,
    summary="Get user's latest analysis for dashboard display",
)
async def get_latest_user_analysis(
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Retrieves the most recent skin analysis record for the authenticated user.
    """
    query = (
        select(Analysis)
        .where(Analysis.user_id == current_user.id)
        .order_by(desc(Analysis.analyzed_at))
        .limit(1)
    )
    result = await db.execute(query)
    analysis = result.scalar_one_or_none()

    if analysis is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No analysis records found for this user.",
        )

    return _build_analysis_response(analysis)


_INLINE_IMAGE_MAX_BYTES = 2 * 1024 * 1024
_IMAGE_MEDIA_TYPE_MAP = {
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".png": "image/png",
    ".webp": "image/webp",
}


def _read_private_image_payload(upload_dir: Path, filename: str):
    """Resolve and validate private scan storage in one worker call without blocking the event loop."""
    upload_dir_resolved = upload_dir.resolve()
    image_path = (upload_dir / filename).resolve()
    if not image_path.is_relative_to(upload_dir_resolved):
        return ("invalid", None, None, None)
    try:
        st = os.stat(image_path)
    except OSError:
        return ("missing", None, None, None)
    if not stat.S_ISREG(st.st_mode):
        return ("missing", None, None, None)

    media_type = _IMAGE_MEDIA_TYPE_MAP.get(image_path.suffix.lower(), "application/octet-stream")
    if st.st_size <= _INLINE_IMAGE_MAX_BYTES:
        with open(image_path, "rb") as f:
            data = f.read()
        etag_base = f"{st.st_mtime}-{st.st_size}"
        headers = {
            "content-length": str(len(data)),
            "last-modified": formatdate(st.st_mtime, usegmt=True),
            "etag": f'"{hashlib.md5(etag_base.encode(), usedforsecurity=False).hexdigest()}"',
        }
        return ("bytes", data, media_type, headers)
    return ("stream", image_path, media_type, st)


@router.get(
    "/{analysis_id}/image",
    summary="Retrieve private facial scan image for authenticated user",
    response_class=Response,
)
async def get_analysis_image(
    analysis_id: str,
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Securely serves the private facial photograph associated with a specific analysis.
    Enforces strict access control:
    - User must be authenticated with valid JWT.
    - User must be the owner of the scan (scan.user_id == current_user.id).
    - Image path is validated against traversal attacks.
    - File existence on disk is verified.
    """
    row = (
        await db.execute(
            select(Analysis.user_id, Analysis.image_s3_key).where(Analysis.id == analysis_id)
        )
    ).first()

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Analysis record not found.",
        )

    if row.user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied. You do not own this scan record.",
        )

    filename = Path(row.image_s3_key).name
    if not filename:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Invalid image reference for this analysis.",
        )

    kind, payload, media_type, extra = await asyncio.to_thread(
        _read_private_image_payload,
        settings.UPLOAD_DIR,
        filename,
    )
    if kind == "invalid":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid image path.",
        )
    if kind == "missing":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Scan image file not found on server storage.",
        )
    if kind == "bytes":
        return Response(content=payload, media_type=media_type, headers=extra)
    return FileResponse(path=payload, media_type=media_type, stat_result=extra)


@router.get(
    "/{analysis_id}",
    response_model=AnalysisResponse,
    summary="Get full details of a specific analysis record",
)
async def get_analysis_by_id(
    analysis_id: str,
    current_user: User = Depends(get_current_active_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Retrieves a specific analysis record by ID.
    Strictly verifies ownership: users cannot access analyses belonging to other users.
    """
    query = (
        select(Analysis)
        .options(
            joinedload(Analysis.explanation_record),
            selectinload(Analysis.metrics),
            selectinload(Analysis.recommendations),
            noload(Analysis.image_metadata),
        )
        .where(Analysis.id == analysis_id, Analysis.user_id == current_user.id)
    )
    result = await db.execute(query)
    analysis = result.scalar_one_or_none()

    if analysis is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Analysis record not found.",
        )

    parsed_explanation: Optional[AnalysisExplanation] = None
    expl_rec = analysis.explanation_record
    if expl_rec is not None and expl_rec.explanation_json:
        try:
            parsed_explanation = AnalysisExplanation.model_validate_json(expl_rec.explanation_json)
        except Exception:
            parsed_explanation = None

    legacy_image_metadata: Optional[ImageMetadata] = None
    if parsed_explanation is None:
        meta_res = await db.execute(
            select(ImageMetadata).where(ImageMetadata.analysis_id == analysis.id)
        )
        legacy_image_metadata = meta_res.scalar_one_or_none()

    return _build_analysis_response(
        analysis,
        legacy_image_metadata=legacy_image_metadata,
        parsed_explanation=parsed_explanation,
    )
