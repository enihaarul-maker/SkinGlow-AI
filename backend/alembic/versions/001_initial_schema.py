"""Initial schema for users, profiles, analyses, and metrics

Revision ID: 001_initial_schema
Revises: 
Create Date: 2026-11-03 16:30:00

"""
from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = '001_initial_schema'
down_revision: Union[str, None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # 1. users
    op.create_table(
        'users',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('email', sa.String(length=255), unique=True, index=True, nullable=False),
        sa.Column('hashed_password', sa.String(length=255), nullable=False),
        sa.Column('full_name', sa.String(length=255), nullable=False),
        sa.Column('is_active', sa.Boolean(), nullable=False, server_default=sa.text('true')),
        sa.Column('is_verified', sa.Boolean(), nullable=False, server_default=sa.text('false')),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 2. profiles
    op.create_table(
        'profiles',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('user_id', sa.String(length=36), sa.ForeignKey('users.id', ondelete='CASCADE'), unique=True, index=True, nullable=False),
        sa.Column('age', sa.Integer(), nullable=False),
        sa.Column('gender', sa.String(length=50), nullable=False),
        sa.Column('height_cm', sa.Float(), nullable=False),
        sa.Column('weight_kg', sa.Float(), nullable=False),
        sa.Column('skin_type', sa.String(length=50), nullable=False),
        sa.Column('allergies', sa.Text(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 3. model_versions
    op.create_table(
        'model_versions',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('version_tag', sa.String(length=50), unique=True, index=True, nullable=False),
        sa.Column('model_architecture', sa.String(length=100), nullable=False),
        sa.Column('validation_mae', sa.Float(), nullable=True),
        sa.Column('weights_checksum', sa.String(length=64), nullable=False),
        sa.Column('trained_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('is_active', sa.Boolean(), nullable=False, server_default=sa.text('true')),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 4. analyses
    op.create_table(
        'analyses',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('user_id', sa.String(length=36), sa.ForeignKey('users.id', ondelete='CASCADE'), index=True, nullable=False),
        sa.Column('model_version_id', sa.String(length=36), sa.ForeignKey('model_versions.id'), nullable=True),
        sa.Column('image_s3_key', sa.String(length=500), nullable=False),
        sa.Column('overall_score', sa.Float(), nullable=False),
        sa.Column('confidence_score', sa.Float(), nullable=False, server_default='1.0'),
        sa.Column('quality_status', sa.String(length=50), nullable=False, server_default='PASSED'),
        sa.Column('comparison_notes', sa.Text(), nullable=True),
        sa.Column('analyzed_at', sa.DateTime(timezone=True), nullable=False, index=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 5. analysis_metrics
    op.create_table(
        'analysis_metrics',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('analysis_id', sa.String(length=36), sa.ForeignKey('analyses.id', ondelete='CASCADE'), index=True, nullable=False),
        sa.Column('condition_name', sa.String(length=50), nullable=False),
        sa.Column('score', sa.Float(), nullable=False),
        sa.Column('severity_level', sa.Float(), nullable=False),
        sa.Column('confidence', sa.Float(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 6. recommendations
    op.create_table(
        'recommendations',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('analysis_id', sa.String(length=36), sa.ForeignKey('analyses.id', ondelete='CASCADE'), index=True, nullable=False),
        sa.Column('priority_order', sa.Integer(), nullable=False, server_default='1'),
        sa.Column('category', sa.String(length=50), nullable=False),
        sa.Column('title', sa.String(length=255), nullable=False),
        sa.Column('description', sa.Text(), nullable=False),
        sa.Column('contraindications', sa.Text(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )

    # 7. image_metadata
    op.create_table(
        'image_metadata',
        sa.Column('id', sa.String(length=36), primary_key=True, nullable=False),
        sa.Column('analysis_id', sa.String(length=36), sa.ForeignKey('analyses.id', ondelete='CASCADE'), unique=True, index=True, nullable=False),
        sa.Column('file_hash_sha256', sa.String(length=64), index=True, nullable=False),
        sa.Column('width_px', sa.Integer(), nullable=False),
        sa.Column('height_px', sa.Integer(), nullable=False),
        sa.Column('blur_variance', sa.Float(), nullable=False),
        sa.Column('average_luminance', sa.Float(), nullable=False),
        sa.Column('file_size_bytes', sa.Integer(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table('image_metadata')
    op.drop_table('recommendations')
    op.drop_table('analysis_metrics')
    op.drop_table('analyses')
    op.drop_table('model_versions')
    op.drop_table('profiles')
    op.drop_table('users')

