from contextlib import asynccontextmanager
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.auth import seed_owner_user
from app.config import get_settings, validate_runtime_secrets
from app.database import Base, SessionLocal, engine
from app.routers.auth_router import router as auth_router
from app.routers.resources_router import router as resources_router
from app.routers.sync_router import router as sync_router
from app.routers.tracker_router import router as tracker_router


def create_app(*, seed_on_startup: bool = True) -> FastAPI:
    settings = get_settings()

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        if seed_on_startup:
            runtime_settings = get_settings()
            validate_runtime_secrets(runtime_settings)
            if runtime_settings.database_url.startswith("sqlite"):
                Base.metadata.create_all(bind=engine)
            with SessionLocal() as db:
                seed_owner_user(db, runtime_settings)
        yield

    app = FastAPI(title="iQube Companion API", version="0.3.0", lifespan=lifespan)

    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_credentials=True,
            allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
            allow_headers=["Authorization", "Content-Type"],
        )

    @app.get("/health")
    def health() -> dict[str, str]:
        return {"status": "ok"}

    app.include_router(auth_router)
    app.include_router(sync_router)
    app.include_router(resources_router)
    app.include_router(tracker_router)
    return app


app = create_app()
