"""Ensure users.token_version column exists on existing schemas

Revision ID: 003_ensure_users_token_version
Revises: 002_auth_session_and_password_reset
Create Date: 2026-12-25 18:20:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "003_ensure_users_token_version"
down_revision: Union[str, None] = "002_auth_session_and_password_reset"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if "users" in inspector.get_table_names():
        existing_cols = {col["name"] for col in inspector.get_columns("users")}
        if "token_version" not in existing_cols:
            op.add_column(
                "users",
                sa.Column(
                    "token_version",
                    sa.Integer(),
                    nullable=False,
                    server_default=sa.text("1"),
                ),
            )


def downgrade() -> None:
    # token_version is also declared in revision 002_auth_session_and_password_reset;
    # keep it intact when stepping back to 002 so 002 -> 001 downgrade remains consistent.
    pass
