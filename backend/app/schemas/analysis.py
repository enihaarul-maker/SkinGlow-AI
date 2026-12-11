from typing import Any, Optional
from pydantic import BaseModel, Field


class BoundingBox(BaseModel):
    x: int = Field(..., description="Top-left X coordinate")
    y: int = Field(..., description="Top-left Y coordinate")
    width: int = Field(..., description="Bounding box width")
    height: int = Field(..., description="Bounding box height")


class FacialLandmarks(BaseModel):
    right_eye: tuple[float, float]
    left_eye: tuple[float, float]
    nose: tuple[float, float]
    mouth_right: tuple[float, float]
    mouth_left: tuple[float, float]


class ImageQualityReport(BaseModel):
    width: int = Field(..., description="Image width in pixels")
    height: int = Field(..., description="Image height in pixels")
    file_size_bytes: int = Field(..., description="File size in bytes")
    blur_variance: float = Field(..., description="Laplacian variance sharpness metric")
    average_luminance: float = Field(..., description="Average grayscale luminance (0-255)")
    face_detected: bool = Field(..., description="Whether a face was detected")
    face_count: int = Field(..., description="Number of faces detected")
    face_box: Optional[BoundingBox] = Field(None, description="Primary face bounding box")
    face_crop_box: Optional[BoundingBox] = Field(None, description="Adaptive padded face crop box prior to 256x256 normalization")
    face_landmarks: Optional[FacialLandmarks] = Field(None, description="5-point facial landmarks (eyes, nose, mouth corners)")
    is_valid: bool = Field(..., description="Whether the image meets all quality standards")
    sha256_hash: str = Field(..., description="SHA-256 integrity hash")
    face_selection_note: Optional[str] = Field(None, description="Note explaining face selection when multiple faces are detected")
    detector_used: Optional[str] = Field(None, description="Face detector used (e.g. OpenCV YuNet CNN)")


class ImageUploadResponse(BaseModel):
    status: str = "success"
    message: str = "Image passed quality checks and is stored securely."
    image_id: str
    storage_key: str
    quality_report: ImageQualityReport


class ConditionMetricDetail(BaseModel):
    condition_name: str
    score: float
    severity_level: float
    confidence: float


class RecommendationDetail(BaseModel):
    category: str
    title: str
    description: str
    contraindications: Optional[str] = None
    priority_order: int


class NormalizedRegionBox(BaseModel):
    x: float = Field(..., description="Normalized left coordinate [0.0, 1.0]")
    y: float = Field(..., description="Normalized top coordinate [0.0, 1.0]")
    width: float = Field(..., description="Normalized width [0.0, 1.0]")
    height: float = Field(..., description="Normalized height [0.0, 1.0]")
    metric: str = Field(..., description="Associated indicator key (face_roi, acne, redness, dark_spots)")
    note: str = Field(..., description="Optical feature summary for this candidate region")


class MetricExplanation(BaseModel):
    metric_key: str
    display_name: str
    score: float
    weight: float
    weighted_contribution: float
    raw_severity: float
    formula: str
    measured_features: dict[str, Any]
    thresholds_and_parameters: dict[str, Any]
    influencing_factors: list[str]
    summary: str
    supports_spatial_overlay: bool
    overlay_limitation: Optional[str] = None
    candidate_regions: list[NormalizedRegionBox] = Field(default_factory=list)


class OverallScoreExplanation(BaseModel):
    overall_score: float
    formula: str
    contributions: list[dict[str, Any]]
    raw_weighted_sum: float
    methodology_note: str


class ImageQualityExplanation(BaseModel):
    image_width: int
    image_height: int
    canonical_face_size: int
    blur_variance: float
    blur_threshold: Optional[float] = None
    average_luminance: float
    luminance_bounds: Optional[list[float]] = None
    face_detected: bool
    face_count: int
    detector_used: Optional[str] = None
    face_selection_note: Optional[str] = None
    face_box_normalized: Optional[NormalizedRegionBox] = None
    face_coverage_ratio: Optional[float] = None
    skin_pixel_count: Optional[int] = None
    interior_skin_pixel_count: Optional[int] = None
    skin_coverage_ratio: Optional[float] = None
    sharpness_factor: float
    illumination_factor: float
    confidence_score: float
    confidence_formula: str
    quality_status: str


class AnalysisExplanation(BaseModel):
    is_heuristic: bool = True
    is_legacy_fallback: bool = False
    overall: OverallScoreExplanation
    metrics: list[MetricExplanation]
    image_quality: ImageQualityExplanation
    limitations: list[str]


class AnalysisResponse(BaseModel):
    id: str
    user_id: str
    image_path: str
    analysis_date: str
    overall_score: float
    acne_score: float
    redness_score: float
    dryness_score: float
    dark_spots_score: float
    recommendations: str
    comparison_notes: Optional[str] = None
    confidence_score: float
    quality_status: str
    disclaimer: str
    metrics_breakdown: list[ConditionMetricDetail]
    recommendations_detail: list[RecommendationDetail]
    explanation: Optional[AnalysisExplanation] = None


class AnalysisHistoryItem(BaseModel):
    id: str
    image_path: str
    analysis_date: str
    overall_score: float
    acne_score: float
    redness_score: float
    dryness_score: float
    dark_spots_score: float
    quality_status: str
    confidence_score: float


class AnalysisHistoryResponse(BaseModel):
    items: list[AnalysisHistoryItem]
    total: int
    limit: int
    offset: int

