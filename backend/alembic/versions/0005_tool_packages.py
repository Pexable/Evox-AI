from alembic import op
import sqlalchemy as sa

revision = "0005_tool_packages"
down_revision = "0004_user_settings"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "tool_packages",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("name", sa.String(40), nullable=False),
        sa.Column("version", sa.String(20), nullable=False),
        sa.Column("title", sa.String(60), nullable=False),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("audience", sa.String(10), nullable=False, server_default="all"),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("manifest_json", sa.Text(), nullable=False),
        sa.Column("checksum", sa.String(64), nullable=False),
        sa.Column("source", sa.String(20), nullable=False, server_default="admin_app"),
        sa.Column("installed_by", sa.String(255), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_tool_packages_id", "tool_packages", ["id"])
    op.create_index("ix_tool_packages_name", "tool_packages", ["name"], unique=True)
    op.create_table(
        "tool_package_versions",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("name", sa.String(40), nullable=False),
        sa.Column("version", sa.String(20), nullable=False),
        sa.Column("manifest_json", sa.Text(), nullable=False),
        sa.Column("checksum", sa.String(64), nullable=False),
        sa.Column("installed_by", sa.String(255), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("name", "version", name="uq_tool_version"),
    )
    op.create_index("ix_tool_package_versions_id", "tool_package_versions", ["id"])
    op.create_index("ix_tool_package_versions_name", "tool_package_versions", ["name"])


def downgrade() -> None:
    op.drop_table("tool_package_versions")
    op.drop_table("tool_packages")
