import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import admin, admin_tools, feedback, my_tools, operator, robot, auth, chat, me, memory, tools, voice
from app.core.config import get_settings
from app.db import models  # noqa: F401
from app.db.session import Base, get_db
from app.services import auth_service, tool_registry


log = logging.getLogger("evox.tools")


@asynccontextmanager
async def lifespan(app: FastAPI):
    s = get_settings()
    gen = get_db()
    db = next(gen)
    try:
        if s.auto_create_tables:
            Base.metadata.create_all(bind=db.get_bind())
        auth_service.seed_admin(db)
        for line in tool_registry.sync_pack_files(db, s.tools_packs_dir):
            log.info("Tool pack %s", line)
    finally:
        gen.close()
    yield


app = FastAPI(title=get_settings().app_name, lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

API_V1_PREFIX = "/api/v1"

app.include_router(auth.router, prefix=API_V1_PREFIX)
app.include_router(me.router, prefix=API_V1_PREFIX)
app.include_router(chat.router, prefix=API_V1_PREFIX)
app.include_router(memory.router, prefix=API_V1_PREFIX)
app.include_router(voice.router, prefix=API_V1_PREFIX)
app.include_router(tools.router, prefix=API_V1_PREFIX)
app.include_router(admin.router, prefix=API_V1_PREFIX)
app.include_router(admin_tools.router, prefix=API_V1_PREFIX)
app.include_router(my_tools.router, prefix=API_V1_PREFIX)
app.include_router(feedback.router, prefix=API_V1_PREFIX)
app.include_router(operator.router, prefix=API_V1_PREFIX)
app.include_router(robot.router, prefix=API_V1_PREFIX)
app.include_router(robot.admin_router, prefix=API_V1_PREFIX)


@app.get("/health")
def health_check() -> dict[str, str]:
    return {"status": "ok"}
