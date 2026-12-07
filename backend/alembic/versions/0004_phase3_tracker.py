"""phase3 hardware tracker devices, telemetry points, and alerts

Revision ID: 0004_phase3_tracker
Revises: 0003_security_constraints
Create Date: 2026-12-06 20:00:00+00:00

"""
from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = "0004_phase3_tracker"
down_revision: Union[str, None] = "0003_security_constraints"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "tracker_devices",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("owner_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("name", sa.String(length=100), nullable=False),
        sa.Column("api_key_hash", sa.String(length=128), nullable=False),
        sa.Column("api_key_prefix", sa.String(length=20), nullable=False),
        sa.Column("geofence_lat", sa.Float(), nullable=True),
        sa.Column("geofence_lng", sa.Float(), nullable=True),
        sa.Column("geofence_radius_m", sa.Float(), nullable=False),
        sa.Column("armed", sa.Boolean(), nullable=False),
        sa.Column("theft_alert_enabled", sa.Boolean(), nullable=False),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("api_key_hash"),
    )
    op.create_index("ix_tracker_devices_user_id", "tracker_devices", ["user_id"])

    op.create_table(
        "tracker_points",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column(
            "device_id",
            sa.String(length=36),
            sa.ForeignKey("tracker_devices.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("owner_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("speed_kmh", sa.Float(), nullable=False),
        sa.Column("motion_detected", sa.Boolean(), nullable=False),
        sa.Column("battery_percent", sa.Integer(), nullable=True),
        sa.Column("dte_km", sa.Float(), nullable=True),
        sa.Column("ignition_on", sa.Boolean(), nullable=True),
        sa.Column("is_charging", sa.Boolean(), nullable=True),
        sa.Column("voltage", sa.Float(), nullable=True),
        sa.Column("rssi", sa.Integer(), nullable=True),
        sa.Column("source", sa.String(length=24), nullable=False),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_tracker_points_device_id", "tracker_points", ["device_id"])
    op.create_index("ix_tracker_points_user_id", "tracker_points", ["user_id"])
    op.create_index("ix_tracker_points_recorded_at", "tracker_points", ["recorded_at"])

    op.create_table(
        "tracker_alerts",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column(
            "device_id",
            sa.String(length=36),
            sa.ForeignKey("tracker_devices.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("owner_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("alert_type", sa.String(length=40), nullable=False),
        sa.Column("message", sa.String(length=500), nullable=False),
        sa.Column("lat", sa.Float(), nullable=True),
        sa.Column("lng", sa.Float(), nullable=True),
        sa.Column("acknowledged", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_tracker_alerts_device_id", "tracker_alerts", ["device_id"])
    op.create_index("ix_tracker_alerts_user_id", "tracker_alerts", ["user_id"])
    op.create_index("ix_tracker_alerts_created_at", "tracker_alerts", ["created_at"])


def downgrade() -> None:
    op.drop_table("tracker_alerts")
    op.drop_table("tracker_points")
    op.drop_table("tracker_devices")
