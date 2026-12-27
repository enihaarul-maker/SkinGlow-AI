import uuid
from datetime import datetime, timezone
from sqlalchemy import Boolean, Column, DateTime, Float, ForeignKey, Index, Integer, String, Text, desc
from sqlalchemy.orm import relationship
from app.core.database import Base
from app.models.base import GUID, TimestampMixin


class ModelVersion(Base, TimestampMixin):
    __tablename__ = "model_versions"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    version_tag = Column(String(50), unique=True, index=True, nullable=False)
    model_architecture = Column(String(100), nullable=False)
    validation_mae = Column(Float, nullable=True)
    weights_checksum = Column(String(64), nullable=False)
    trained_at = Column(DateTime(timezone=True), nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)

    analyses = relationship("Analysis", back_populates="model_version")


class Analysis(Base, TimestampMixin):
    __tablename__ = "analyses"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    user_id = Column(
        GUID,
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    model_version_id = Column(
        GUID,
        ForeignKey("model_versions.id"),
        nullable=True,
    )
    image_s3_key = Column(String(500), nullable=False)
    overall_score = Column(Float, nullable=False)
    confidence_score = Column(Float, nullable=False, default=1.0)
    quality_status = Column(String(50), nullable=False, default="PASSED")
    comparison_notes = Column(Text, nullable=True)
    analyzed_at = Column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
        index=True,
    )

    __table_args__ = (
        Index("ix_analyses_user_id_analyzed_at_desc", user_id, desc(analyzed_at)),
    )

    # Relationships
    user = relationship("User", back_populates="analyses")
    model_version = relationship("ModelVersion", back_populates="analyses")
    metrics = relationship(
        "AnalysisMetric",
        back_populates="analysis",
        cascade="all, delete-orphan",
        lazy="selectin",
    )
    recommendations = relationship(
        "Recommendation",
        back_populates="analysis",
        cascade="all, delete-orphan",
        lazy="selectin",
        order_by="Recommendation.priority_order",
    )
    image_metadata = relationship(
        "ImageMetadata",
        back_populates="analysis",
        uselist=False,
        cascade="all, delete-orphan",
        lazy="selectin",
    )
    explanation_record = relationship(
        "AnalysisExplanationRecord",
        back_populates="analysis",
        uselist=False,
        cascade="all, delete-orphan",
        lazy="selectin",
    )


class AnalysisMetric(Base, TimestampMixin):
    __tablename__ = "analysis_metrics"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    analysis_id = Column(
        GUID,
        ForeignKey("analyses.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    condition_name = Column(String(50), nullable=False)  # acne, redness, dryness, dark_spots
    score = Column(Float, nullable=False)                # 0.0 - 100.0
    severity_level = Column(Float, nullable=False)       # 0.0 - 1.0 (raw prediction)
    confidence = Column(Float, nullable=False)           # 0.0 - 1.0

    analysis = relationship("Analysis", back_populates="metrics")


class Recommendation(Base, TimestampMixin):
    __tablename__ = "recommendations"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    analysis_id = Column(
        GUID,
        ForeignKey("analyses.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    priority_order = Column(Integer, nullable=False, default=1)
    category = Column(String(50), nullable=False)        # cleanser, treatment, moisturizer, sunscreen, lifestyle
    title = Column(String(255), nullable=False)
    description = Column(Text, nullable=False)
    contraindications = Column(Text, nullable=True)

    analysis = relationship("Analysis", back_populates="recommendations")


class ImageMetadata(Base, TimestampMixin):
    __tablename__ = "image_metadata"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    analysis_id = Column(
        GUID,
        ForeignKey("analyses.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    file_hash_sha256 = Column(String(64), nullable=False, index=True)
    width_px = Column(Integer, nullable=False)
    height_px = Column(Integer, nullable=False)
    blur_variance = Column(Float, nullable=False)
    average_luminance = Column(Float, nullable=False)
    file_size_bytes = Column(Integer, nullable=False)

    analysis = relationship("Analysis", back_populates="image_metadata")


class AnalysisExplanationRecord(Base, TimestampMixin):
    __tablename__ = "analysis_explanations"

    id = Column(
        GUID,
        primary_key=True,
        default=uuid.uuid4,
        nullable=False,
    )
    analysis_id = Column(
        GUID,
        ForeignKey("analyses.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    explanation_json = Column(Text, nullable=False)

    analysis = relationship("Analysis", back_populates="explanation_record")

