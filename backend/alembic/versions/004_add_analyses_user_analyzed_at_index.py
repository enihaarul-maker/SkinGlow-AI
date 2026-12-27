"""Add composite index on analyses (user_id, analyzed_at DESC)

Revision ID: 004_add_analyses_user_analyzed_at_index
Revises: 003_ensure_users_token_version
Create Date: 2026-12-27 14:05:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "004_add_analyses_user_analyzed_at_index"
down_revision: Union[str, None] = "003_ensure_users_token_version"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

INDEX_NAME = "ix_analyses_user_id_analyzed_at_desc"


def upgrade() -> None:
    if op.get_context().as_sql:
        op.create_index(
            INDEX_NAME,
            "analyses",
            ["user_id", sa.text("analyzed_at DESC")],
            unique=False,
            if_not_exists=True,
        )
        return

    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if "analyses" in inspector.get_table_names():
        existing = {idx["name"] for idx in inspector.get_indexes("analyses")}
        if INDEX_NAME not in existing:
            op.create_index(
                INDEX_NAME,
                "analyses",
                ["user_id", sa.text("analyzed_at DESC")],
                unique=False,
            )


def downgrade() -> None:
    if op.get_context().as_sql:
        op.drop_index(INDEX_NAME, table_name="analyses", if_exists=True)
        return

    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if "analyses" in inspector.get_table_names():
        existing = {idx["name"] for idx in inspector.get_indexes("analyses")}
        if INDEX_NAME in existing:
            op.drop_index(INDEX_NAME, table_name="analyses")
