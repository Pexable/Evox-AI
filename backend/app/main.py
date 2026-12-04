from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional
from fastapi import FastAPI, Header, HTTPException, Depends, Query
from fastapi.middleware.cors import CORSMiddleware
from jose import jwt, JWTError

from app.core.config import settings
from app.schemas import (
    LoginRequest,
    TokenResponse,
    ChatRequest,
    ChatResponse,
    TripPlanRequest,
    AdminUserUpsertRequest,
    AdminUserPatchRequest,
    DynamicToolUpsertRequest,
    DynamicToolPatchRequest,
    ToolExecuteRequest,
    RoboticsCommandRequest,
    RoboticsTelemetryRequest,
)
from app.services.store import SQLiteStateStore
from app.services.llm_router import MultiLLMRouter
from app.services.tool_executor import execute_dynamic_tool
from app.services.planner_and_memory import (
    detect_voice_command,
    build_coxs_bazar_plan,
    extract_self_learning_updates,
)

ALGORITHM = "HS256"

app = FastAPI(
    title="EVOX AI Orchestrator API",
    version="5.0.0",
    description="Learn. Adapt. Evolve. — Full Admin User/Tool Management, Multi-LLM Router, Self-Learning & UNIT-X Bridge.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

store = SQLiteStateStore(
    db_path=settings.EVOX_DB_PATH,
    admin_emails=settings.admin_email_list,
    default_quota=settings.DEFAULT_DAILY_QUOTA,
)
llm_router = MultiLLMRouter()


def create_access_token(email: str, role: str) -> str:
    expire = datetime.now(timezone.utc) + timedelta(hours=24)
    payload = {"sub": email.lower(), "role": role, "exp": expire}
    return jwt.encode(payload, settings.EVOX_SECRET_KEY, algorithm=ALGORITHM)


def get_current_user(authorization: Optional[str] = Header(default=None)) -> Dict[str, Any]:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Missing or invalid Bearer token.")
    token = authorization.split(" ", 1)[1].strip()
    try:
        payload = jwt.decode(token, settings.EVOX_SECRET_KEY, algorithms=[ALGORITHM])
        email = (payload.get("sub") or "").lower()
    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid or expired token.")

    user = store.ensure_user_record(email)
    if not user["allowed"]:
        raise HTTPException(
            status_code=403,
            detail="Email is not whitelisted/approved by Admin. Contact EVOX AI Admin.",
        )
    if user["suspended"]:
        raise HTTPException(
            status_code=403,
            detail="Account is currently suspended by Admin or quota exceeded.",
        )
    return user


def require_admin(user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    if user.get("role") != "admin" and user.get("email") not in settings.admin_email_list:
        raise HTTPException(status_code=403, detail="Admin access required.")
    return user


@app.get("/health")
def health() -> Dict[str, Any]:
    return {"status": "ok", "service": "EVOX AI", "version": "5.0.0", "env": settings.EVOX_ENV}


@app.post("/api/v1/auth/login", response_model=TokenResponse)
def login(req: LoginRequest) -> TokenResponse:
    email = req.email.strip().lower()
    if email in settings.admin_email_list:
        user = store.upsert_user(
            email=email,
            role="admin",
            allowed=True,
            suspended=False,
            daily_quota=999999,
        )
    else:
        user = store.ensure_user_record(email)

    if not user["allowed"]:
        raise HTTPException(
            status_code=403,
            detail="Access denied: This email is not on the EVOX AI whitelist.",
        )
    if user["suspended"]:
        raise HTTPException(
            status_code=403,
            detail="Access denied: User account is suspended.",
        )

    token = create_access_token(email=user["email"], role=user["role"])
    return TokenResponse(
        access_token=token,
        email=user["email"],
        role=user["role"],
        daily_quota=user["daily_quota"],
        used_today=user["used_today"],
    )


@app.post("/api/v1/chat", response_model=ChatResponse)
async def chat(req: ChatRequest, user: Dict[str, Any] = Depends(get_current_user)) -> ChatResponse:
    if user["role"] != "admin" and user["used_today"] >= user["daily_quota"]:
        store.patch_user(user["email"], suspended=True)
        raise HTTPException(status_code=429, detail="Daily quota exceeded; account suspended until reset.")

    updated_user = store.increment_usage(user["email"])

    voice_cmd = detect_voice_command(req.message)
    planned_steps = []
    requires_confirmation = False

    if "কক্সবাজার" in req.message or "cox" in req.message.lower():
        planned_steps, requires_confirmation = build_coxs_bazar_plan()

    enabled_tools = store.list_tools(include_disabled=False)
    tools_summary = ", ".join(t["name"] for t in enabled_tools)

    system_prompt = (
        "You are EVOX AI (Evolving Virtual Intelligence — Learn. Adapt. Evolve.). "
        f"Available enabled tools: [{tools_summary}]. "
        "Be concise, helpful, accurate, and ask for confirmation before high-impact external actions or payments."
    )
    reply, provider_used, model_used = await llm_router.generate(
        prompt=req.message,
        system_prompt=system_prompt,
        preferred_provider=req.preferred_provider,
    )

    if voice_cmd["triggered"]:
        reply = f"{voice_cmd['message_bn']} {reply}"

    learned = extract_self_learning_updates(req.message)
    for item in learned:
        store.add_memory(user["email"], category="learned_preference", content=item, source="chat_loop")

    remaining = max(0, updated_user["daily_quota"] - updated_user["used_today"])
    return ChatResponse(
        reply=reply,
        provider_used=provider_used,
        model_used=model_used,
        planned_steps=planned_steps,
        requires_confirmation=requires_confirmation,
        learned_memories=learned,
        remaining_quota=remaining,
    )


@app.post("/api/v1/planner/trip")
def plan_trip(req: TripPlanRequest, user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    steps, requires_confirmation = build_coxs_bazar_plan(
        destination=req.destination,
        travelers=req.travelers,
        days=req.days,
        budget_bdt=req.budget_bdt,
        transport_preference=req.transport_preference,
        seat_preference=req.seat_preference,
    )
    return {
        "destination": req.destination,
        "travelers": req.travelers,
        "days": req.days,
        "budget_bdt": req.budget_bdt,
        "steps": steps,
        "requires_confirmation": requires_confirmation,
        "confirmation_prompt": "Confirm before booking tickets or paying any advance.",
    }


@app.get("/api/v1/memories")
def list_memories(user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return {
        "email": user["email"],
        "memories": store.list_memories(user["email"]),
        "evolution_logs": store.list_evolution_logs(25),
    }


@app.get("/api/v1/admin/overview")
def admin_overview(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    users = store.list_users()
    tools = store.list_tools(include_disabled=True)
    return {
        "total_users": len(users),
        "active_whitelisted_users": sum(1 for u in users if u["allowed"] and not u["suspended"]),
        "suspended_users": sum(1 for u in users if u["suspended"]),
        "total_tools": len(tools),
        "enabled_tools": sum(1 for t in tools if t["enabled"]),
        "recent_evolution_logs": store.list_evolution_logs(15),
    }


@app.get("/api/v1/admin/users")
def admin_list_users(
    search: Optional[str] = Query(default=None),
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    return {"users": store.list_users(search=search)}


@app.post("/api/v1/admin/users")
def admin_upsert_user(
    req: AdminUserUpsertRequest,
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    if req.role not in ("user", "admin"):
        raise HTTPException(status_code=400, detail="Role must be 'user' or 'admin'.")
    rec = store.upsert_user(
        email=req.email,
        role=req.role,
        allowed=req.allowed,
        suspended=req.suspended,
        daily_quota=req.daily_quota,
        reset_usage=req.reset_usage,
    )
    return {"status": "saved", "user": rec}


@app.patch("/api/v1/admin/users/{email}")
def admin_patch_user(
    email: str,
    req: AdminUserPatchRequest,
    admin_user: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    target = email.strip().lower()
    if target == admin_user["email"] and req.suspended:
        raise HTTPException(status_code=400, detail="Admin cannot suspend their own active account.")
    if req.role is not None and req.role not in ("user", "admin"):
        raise HTTPException(status_code=400, detail="Role must be 'user' or 'admin'.")

    updated = store.patch_user(
        email=target,
        role=req.role,
        allowed=req.allowed,
        suspended=req.suspended,
        daily_quota=req.daily_quota,
        reset_usage=req.reset_usage,
    )
    if not updated:
        raise HTTPException(status_code=404, detail="User not found.")
    return {"status": "updated", "user": updated}


@app.post("/api/v1/admin/users/{email}/reset-quota")
def admin_reset_user_quota(
    email: str,
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    updated = store.patch_user(email=email, suspended=False, reset_usage=True)
    if not updated:
        raise HTTPException(status_code=404, detail="User not found.")
    return {"status": "quota_reset", "user": updated}


@app.delete("/api/v1/admin/users/{email}")
def admin_delete_user(
    email: str,
    admin_user: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    target = email.strip().lower()
    if target == admin_user["email"] or target in settings.admin_email_list:
        raise HTTPException(status_code=400, detail="Cannot delete primary admin account.")
    deleted = store.delete_user(target)
    if not deleted:
        raise HTTPException(status_code=404, detail="User not found.")
    return {"status": "deleted", "email": target}


@app.get("/api/v1/tools")
def list_enabled_tools(_: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return {"tools": store.list_tools(include_disabled=False)}


@app.get("/api/v1/admin/tools")
def admin_list_all_tools(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    return {"tools": store.list_tools(include_disabled=True)}


@app.post("/api/v1/admin/tools")
def admin_upsert_tool(
    req: DynamicToolUpsertRequest,
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    tool = store.upsert_tool(
        name=req.name,
        description=req.description,
        endpoint_url=req.endpoint_url,
        method=req.method,
        headers_json=req.headers_json,
        parameters_schema=req.parameters_schema,
        required_permission=req.required_permission,
        enabled=req.enabled,
    )
    return {"status": "registered", "tool": tool}


@app.patch("/api/v1/admin/tools/{name}")
def admin_patch_tool(
    name: str,
    req: DynamicToolPatchRequest,
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    updated = store.patch_tool(
        name=name,
        description=req.description,
        endpoint_url=req.endpoint_url,
        method=req.method,
        headers_json=req.headers_json,
        parameters_schema=req.parameters_schema,
        required_permission=req.required_permission,
        enabled=req.enabled,
    )
    if not updated:
        raise HTTPException(status_code=404, detail="Tool not found.")
    return {"status": "updated", "tool": updated}


@app.delete("/api/v1/admin/tools/{name}")
def admin_delete_tool(
    name: str,
    _: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    deleted = store.delete_tool(name)
    if not deleted:
        raise HTTPException(status_code=404, detail="Tool not found.")
    return {"status": "deleted", "name": name}


@app.post("/api/v1/tools/{name}/execute")
async def run_tool(
    name: str,
    req: ToolExecuteRequest,
    user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    tool = store.get_tool(name)
    if not tool:
        raise HTTPException(status_code=404, detail="Tool not found.")
    result = await execute_dynamic_tool(tool, req.arguments)
    store.log_event(user["email"], "tool_executed", f"{name} -> ok={result.get('ok')}")
    return result


@app.get("/api/v1/robotics/unitx/telemetry/{robot_id}")
def get_unitx_telemetry(
    robot_id: str,
    _: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    if robot_id not in store.robotics_telemetry:
        raise HTTPException(status_code=404, detail="UNIT-X robot not found.")
    return store.robotics_telemetry[robot_id]


@app.post("/api/v1/robotics/unitx/telemetry")
def post_unitx_telemetry(
    req: RoboticsTelemetryRequest,
    _: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    data = req.model_dump()
    data["updated_at"] = datetime.now(timezone.utc).isoformat()
    store.robotics_telemetry[req.robot_id] = data
    return {"status": "telemetry_recorded", "telemetry": data}


@app.post("/api/v1/robotics/unitx/command")
def send_unitx_command(
    req: RoboticsCommandRequest,
    user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    telem = store.robotics_telemetry.get(req.robot_id, {"battery_pct": 100.0, "obstacle_distance_cm": 999.0})
    if req.action in ("move", "patrol") and not req.manual_override:
        if telem.get("battery_pct", 100.0) < 15.0:
            raise HTTPException(status_code=409, detail="Safety interlock: UNIT-X battery below 15%. Dock first.")
        obs = telem.get("obstacle_distance_cm")
        if obs is not None and obs < 25.0:
            raise HTTPException(status_code=409, detail="Safety interlock: Obstacle detected within 25cm.")

    entry = {
        "robot_id": req.robot_id,
        "action": req.action,
        "payload": req.payload,
        "manual_override": req.manual_override,
        "issued_by": user["email"],
        "mqtt_topic": f"{settings.UNITX_TOPIC_PREFIX}/{req.robot_id}/cmd/{req.action}",
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }
    store.robotics_commands_log.append(entry)
    return {"status": "dispatched", "command": entry}
