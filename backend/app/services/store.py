import json
import sqlite3
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional


class SQLiteStateStore:
    """Persistent SQLite state store for users, quotas, dynamic tools, memories, and UNIT-X robotics."""

    def __init__(self, db_path: str, admin_emails: List[str], default_quota: int) -> None:
        self.db_path = db_path
        self.default_quota = default_quota
        self._init_db()
        self._seed_defaults(admin_emails)

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        return conn

    def _init_db(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS users (
                    email TEXT PRIMARY KEY,
                    role TEXT NOT NULL DEFAULT 'user',
                    allowed INTEGER NOT NULL DEFAULT 0,
                    suspended INTEGER NOT NULL DEFAULT 0,
                    daily_quota INTEGER NOT NULL DEFAULT 200,
                    used_today INTEGER NOT NULL DEFAULT 0,
                    last_active_at TEXT,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS tools (
                    name TEXT PRIMARY KEY,
                    description TEXT NOT NULL,
                    endpoint_url TEXT NOT NULL,
                    method TEXT NOT NULL DEFAULT 'POST',
                    headers_json TEXT NOT NULL DEFAULT '{}',
                    parameters_schema TEXT NOT NULL DEFAULT '{}',
                    required_permission TEXT,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS memories (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_email TEXT NOT NULL,
                    category TEXT NOT NULL,
                    content TEXT NOT NULL,
                    source TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS evolution_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_email TEXT NOT NULL,
                    event TEXT NOT NULL,
                    detail TEXT NOT NULL,
                    timestamp TEXT NOT NULL
                );
                """
            )

    def _seed_defaults(self, admin_emails: List[str]) -> None:
        now = datetime.now(timezone.utc).isoformat()
        with self._connect() as conn:
            for email in admin_emails:
                e = email.strip().lower()
                if not e:
                    continue
                conn.execute(
                    """
                    INSERT INTO users (email, role, allowed, suspended, daily_quota, used_today, created_at)
                    VALUES (?, 'admin', 1, 0, 999999, 0, ?)
                    ON CONFLICT(email) DO UPDATE SET role='admin', allowed=1, suspended=0
                    """,
                    (e, now),
                )

            builtin_tools = [
                (
                    "camera_trigger",
                    "Triggers device camera when user says 'ক্যামেরা অন' or 'Camera On' and camera permission is granted.",
                    "device://android/camera/open",
                    "INTENT",
                    "{}",
                    json.dumps({"mode": "string"}),
                    "CAMERA",
                    1,
                    now,
                ),
                (
                    "trip_planner",
                    "Builds multi-day travel itinerary, transport & seat recommendations, and booking checklist with confirmation gate.",
                    "internal://planner/trip",
                    "POST",
                    "{}",
                    json.dumps({"destination": "string", "days": "integer", "budget_bdt": "integer"}),
                    None,
                    1,
                    now,
                ),
                (
                    "unitx_bridge",
                    "Sends supervised commands and telemetry queries to UNIT-X Robotics.",
                    "internal://robotics/unitx/command",
                    "POST",
                    "{}",
                    json.dumps({"robot_id": "string", "action": "string", "payload": "object"}),
                    "ROBOTICS_CONTROL",
                    1,
                    now,
                ),
            ]
            for t in builtin_tools:
                conn.execute(
                    """
                    INSERT OR IGNORE INTO tools
                    (name, description, endpoint_url, method, headers_json, parameters_schema, required_permission, enabled, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    t,
                )

        self.robotics_telemetry: Dict[str, Dict[str, Any]] = {
            "unitx-01": {
                "robot_id": "unitx-01",
                "battery_pct": 94.0,
                "imu_roll": 0.2,
                "imu_pitch": -0.1,
                "imu_yaw": 12.5,
                "obstacle_distance_cm": 145.0,
                "camera_active": False,
                "health_status": "READY",
                "updated_at": now,
            }
        }
        self.robotics_commands_log: List[Dict[str, Any]] = []

    def _row_to_user(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "email": row["email"],
            "role": row["role"],
            "allowed": bool(row["allowed"]),
            "suspended": bool(row["suspended"]),
            "daily_quota": int(row["daily_quota"]),
            "used_today": int(row["used_today"]),
            "last_active_at": row["last_active_at"],
            "created_at": row["created_at"],
        }

    def _row_to_tool(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "name": row["name"],
            "description": row["description"],
            "endpoint_url": row["endpoint_url"],
            "method": row["method"],
            "headers_json": json.loads(row["headers_json"] or "{}"),
            "parameters_schema": json.loads(row["parameters_schema"] or "{}"),
            "required_permission": row["required_permission"],
            "enabled": bool(row["enabled"]),
            "updated_at": row["updated_at"],
        }

    def ensure_user_record(self, email: str) -> Dict[str, Any]:
        key = email.strip().lower()
        now = datetime.now(timezone.utc).isoformat()
        with self._connect() as conn:
            row = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            if row is None:
                conn.execute(
                    """
                    INSERT INTO users (email, role, allowed, suspended, daily_quota, used_today, created_at)
                    VALUES (?, 'user', 0, 0, ?, 0, ?)
                    """,
                    (key, self.default_quota, now),
                )
                row = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            return self._row_to_user(row)

    def list_users(self, search: Optional[str] = None) -> List[Dict[str, Any]]:
        with self._connect() as conn:
            if search:
                q = f"%{search.strip().lower()}%"
                rows = conn.execute(
                    "SELECT * FROM users WHERE email LIKE ? ORDER BY created_at DESC", (q,)
                ).fetchall()
            else:
                rows = conn.execute("SELECT * FROM users ORDER BY created_at DESC").fetchall()
            return [self._row_to_user(r) for r in rows]

    def upsert_user(
        self,
        email: str,
        role: str,
        allowed: bool,
        suspended: bool,
        daily_quota: int,
        reset_usage: bool = False,
    ) -> Dict[str, Any]:
        key = email.strip().lower()
        self.ensure_user_record(key)
        with self._connect() as conn:
            if reset_usage:
                conn.execute(
                    """
                    UPDATE users
                    SET role = ?, allowed = ?, suspended = ?, daily_quota = ?, used_today = 0
                    WHERE email = ?
                    """,
                    (role, int(allowed), int(suspended), daily_quota, key),
                )
            else:
                conn.execute(
                    """
                    UPDATE users
                    SET role = ?, allowed = ?, suspended = ?, daily_quota = ?
                    WHERE email = ?
                    """,
                    (role, int(allowed), int(suspended), daily_quota, key),
                )
            row = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            self.log_event(key, "admin_user_updated", f"allowed={allowed}, suspended={suspended}, quota={daily_quota}")
            return self._row_to_user(row)

    def patch_user(
        self,
        email: str,
        role: Optional[str] = None,
        allowed: Optional[bool] = None,
        suspended: Optional[bool] = None,
        daily_quota: Optional[int] = None,
        reset_usage: bool = False,
    ) -> Optional[Dict[str, Any]]:
        key = email.strip().lower()
        with self._connect() as conn:
            row = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            if row is None:
                return None
            new_role = role if role is not None else row["role"]
            new_allowed = int(allowed) if allowed is not None else row["allowed"]
            new_suspended = int(suspended) if suspended is not None else row["suspended"]
            new_quota = daily_quota if daily_quota is not None else row["daily_quota"]
            new_used = 0 if reset_usage else row["used_today"]
            conn.execute(
                """
                UPDATE users
                SET role = ?, allowed = ?, suspended = ?, daily_quota = ?, used_today = ?
                WHERE email = ?
                """,
                (new_role, new_allowed, new_suspended, new_quota, new_used, key),
            )
            updated = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            return self._row_to_user(updated)

    def increment_usage(self, email: str) -> Dict[str, Any]:
        key = email.strip().lower()
        now = datetime.now(timezone.utc).isoformat()
        with self._connect() as conn:
            conn.execute(
                "UPDATE users SET used_today = used_today + 1, last_active_at = ? WHERE email = ?",
                (now, key),
            )
            row = conn.execute("SELECT * FROM users WHERE email = ?", (key,)).fetchone()
            return self._row_to_user(row)

    def delete_user(self, email: str) -> bool:
        key = email.strip().lower()
        with self._connect() as conn:
            cur = conn.execute("DELETE FROM users WHERE email = ?", (key,))
            return cur.rowcount > 0

    def list_tools(self, include_disabled: bool = False) -> List[Dict[str, Any]]:
        with self._connect() as conn:
            if include_disabled:
                rows = conn.execute("SELECT * FROM tools ORDER BY name ASC").fetchall()
            else:
                rows = conn.execute("SELECT * FROM tools WHERE enabled = 1 ORDER BY name ASC").fetchall()
            return [self._row_to_tool(r) for r in rows]

    def get_tool(self, name: str) -> Optional[Dict[str, Any]]:
        with self._connect() as conn:
            row = conn.execute("SELECT * FROM tools WHERE name = ?", (name.strip(),)).fetchone()
            return self._row_to_tool(row) if row else None

    def upsert_tool(
        self,
        name: str,
        description: str,
        endpoint_url: str,
        method: str,
        headers_json: Dict[str, str],
        parameters_schema: Dict[str, Any],
        required_permission: Optional[str],
        enabled: bool,
    ) -> Dict[str, Any]:
        now = datetime.now(timezone.utc).isoformat()
        clean_name = name.strip()
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO tools
                (name, description, endpoint_url, method, headers_json, parameters_schema, required_permission, enabled, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(name) DO UPDATE SET
                    description = excluded.description,
                    endpoint_url = excluded.endpoint_url,
                    method = excluded.method,
                    headers_json = excluded.headers_json,
                    parameters_schema = excluded.parameters_schema,
                    required_permission = excluded.required_permission,
                    enabled = excluded.enabled,
                    updated_at = excluded.updated_at
                """,
                (
                    clean_name,
                    description,
                    endpoint_url,
                    method.upper(),
                    json.dumps(headers_json),
                    json.dumps(parameters_schema),
                    required_permission,
                    int(enabled),
                    now,
                ),
            )
            row = conn.execute("SELECT * FROM tools WHERE name = ?", (clean_name,)).fetchone()
            return self._row_to_tool(row)

    def patch_tool(
        self,
        name: str,
        description: Optional[str] = None,
        endpoint_url: Optional[str] = None,
        method: Optional[str] = None,
        headers_json: Optional[Dict[str, str]] = None,
        parameters_schema: Optional[Dict[str, Any]] = None,
        required_permission: Optional[str] = None,
        enabled: Optional[bool] = None,
    ) -> Optional[Dict[str, Any]]:
        existing = self.get_tool(name)
        if not existing:
            return None
        return self.upsert_tool(
            name=existing["name"],
            description=description if description is not None else existing["description"],
            endpoint_url=endpoint_url if endpoint_url is not None else existing["endpoint_url"],
            method=method if method is not None else existing["method"],
            headers_json=headers_json if headers_json is not None else existing["headers_json"],
            parameters_schema=parameters_schema if parameters_schema is not None else existing["parameters_schema"],
            required_permission=required_permission if required_permission is not None else existing["required_permission"],
            enabled=enabled if enabled is not None else existing["enabled"],
        )

    def delete_tool(self, name: str) -> bool:
        with self._connect() as conn:
            cur = conn.execute("DELETE FROM tools WHERE name = ?", (name.strip(),))
            return cur.rowcount > 0

    def add_memory(self, user_email: str, category: str, content: str, source: str = "reflection") -> Dict[str, Any]:
        key = user_email.strip().lower()
        now = datetime.now(timezone.utc).isoformat()
        with self._connect() as conn:
            cur = conn.execute(
                "INSERT INTO memories (user_email, category, content, source, created_at) VALUES (?, ?, ?, ?, ?)",
                (key, category, content, source, now),
            )
            mem_id = cur.lastrowid
        self.log_event(key, "memory_updated", f"[{category}] {content}")
        return {
            "id": mem_id,
            "user_email": key,
            "category": category,
            "content": content,
            "source": source,
            "created_at": now,
        }

    def list_memories(self, user_email: str) -> List[Dict[str, Any]]:
        key = user_email.strip().lower()
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM memories WHERE user_email = ? ORDER BY id DESC LIMIT 100", (key,)
            ).fetchall()
            return [dict(r) for r in rows]

    def log_event(self, user_email: str, event: str, detail: str) -> None:
        now = datetime.now(timezone.utc).isoformat()
        with self._connect() as conn:
            conn.execute(
                "INSERT INTO evolution_logs (user_email, event, detail, timestamp) VALUES (?, ?, ?, ?)",
                (user_email, event, detail, now),
            )

    def list_evolution_logs(self, limit: int = 50) -> List[Dict[str, Any]]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM evolution_logs ORDER BY id DESC LIMIT ?", (limit,)
            ).fetchall()
            return [dict(r) for r in rows]
