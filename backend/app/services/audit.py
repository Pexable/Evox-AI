from sqlalchemy.orm import Session

from app.db.models import AuditLog


def log_event(
    db: Session, actor_email: str, action: str, target: str | None = None, detail: str | None = None
) -> None:
    """Adds an audit row. The caller commits."""
    db.add(AuditLog(actor_email=actor_email, action=action, target=target, detail=detail))
