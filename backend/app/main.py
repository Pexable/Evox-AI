"""FastAPI application entry point for the modular EVOX backend."""
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import admin, auth, chat, memory, me, tools, voice
from app.core.config import get_settings
from app.db import models  # noqa: F401 - register SQLAlchemy models before create_all
from app.db.session import Base, engine, SessionLocal
from app.services.auth_service import seed_admin


@asynccontextmanager
async def lifespan(_: FastAPI):
    settings = get_settings()
    if settings.auto_create_tables:
        Base.metadata.create_all(bind=engine)
        with SessionLocal() as db:
            seed_admin(db)
    yield


app = FastAPI(
    title="EVOX AI API",
    version="5.2.0",
    description="Learn. Adapt. Evolve. — secure multi-LLM agent, memory, admin and UNIT-X-ready API.",
    lifespan=lifespan,
)

# Credentials are bearer tokens; wildcard origins with credentials are unsafe and
# browsers reject them inconsistently. Configure an explicit allowlist in production.
settings = get_settings()
allowed_origins = [
    origin.strip()
    for origin in __import__("os").getenv("CORS_ORIGINS", "http://localhost,http://127.0.0.1").split(",")
    if origin.strip()
]
app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

api_prefix = "/api/v1"
for router in (auth.router, admin.router, chat.router, memory.router, me.router, tools.router, voice.router):
    app.include_router(router, prefix=api_prefix)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "EVOX AI", "version": app.version, "environment": settings.EVOX_ENV}
