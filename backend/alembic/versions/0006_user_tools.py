from alembic import op
import sqlalchemy as sa

revision = "0006_user_tools"
down_revision = "0005_tool_packages"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "user_tools",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("name", sa.String(40), nullable=False),
        sa.Column("version", sa.String(20), nullable=False),
        sa.Column("title", sa.String(60), nullable=False),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("manifest_json", sa.Text(), nullable=False),
        sa.Column("checksum", sa.String(64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("user_id", "name", name="uq_user_tool_name"),
    )
    op.create_index("ix_user_tools_id", "user_tools", ["id"])
    op.create_index("ix_user_tools_user_id", "user_tools", ["user_id"])


def downgrade() -> None:
    op.drop_table("user_tools")
