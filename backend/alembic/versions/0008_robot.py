from alembic import op
import sqlalchemy as sa

revision = "0008_robot"
down_revision = "0007_message_feedback"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "robot_devices",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("name", sa.String(60), nullable=False, unique=True),
        sa.Column("key_hash", sa.String(64), nullable=False),
        sa.Column("key_prefix", sa.String(16), nullable=False),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("rate_limit_per_minute", sa.Integer(), nullable=False, server_default="60"),
        sa.Column(
            "owner_user_id",
            sa.Integer(),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("conversation_id", sa.Integer(), nullable=True),
        sa.Column("requests_total", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("tokens_total", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_robot_devices_id", "robot_devices", ["id"], unique=False)
    op.create_index("ix_robot_devices_key_hash", "robot_devices", ["key_hash"], unique=True)
    op.create_table(
        "robot_voice_packs",
        sa.Column("number", sa.Integer(), primary_key=True, autoincrement=False),
        sa.Column("label", sa.String(80), nullable=False),
        sa.Column("meaning", sa.String(300), nullable=False, server_default=""),
    )


def downgrade() -> None:
    op.drop_table("robot_voice_packs")
    op.drop_table("robot_devices")
