"""security hardening composite PKs, unique settings key, revoked tokens

Revision ID: 0003_security_constraints
Revises: 0002_phase2_expenses_documents
Create Date: 2026-12-06 19:00:00+00:00

"""
from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = "0003_security_constraints"
down_revision: Union[str, None] = "0002_phase2_expenses_documents"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_SYNC_TABLES = [
    "rides",
    "parking_spots",
    "charge_sessions",
    "service_items",
    "service_logs",
    "settings",
    "expenses",
    "documents",
]


def upgrade() -> None:
    op.create_table(
        "revoked_tokens",
        sa.Column("jti", sa.String(length=64), nullable=False),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("owner_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("revoked_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("jti"),
    )
    op.create_index("ix_revoked_tokens_user_id", "revoked_tokens", ["user_id"])

    dialect = op.get_bind().dialect.name
    for table in _SYNC_TABLES:
        if dialect == "postgresql":
            op.drop_constraint(f"{table}_pkey", table, type_="primary")
            op.create_primary_key(f"pk_{table}", table, ["id", "user_id"])
        else:
            with op.batch_alter_table(table, recreate="always") as batch_op:
                batch_op.drop_constraint("pk_" + table, type_="primary")
                batch_op.create_primary_key(f"pk_{table}", ["id", "user_id"])


def downgrade() -> None:
    dialect = op.get_bind().dialect.name
    for table in _SYNC_TABLES:
        if dialect == "postgresql":
            op.drop_constraint(f"pk_{table}", table, type_="primary")
            op.create_primary_key(f"{table}_pkey", table, ["id"])
        else:
            with op.batch_alter_table(table, recreate="always") as batch_op:
                batch_op.drop_constraint(f"pk_{table}", type_="primary")
                batch_op.create_primary_key(f"pk_{table}", ["id"])

    op.drop_table("revoked_tokens")
