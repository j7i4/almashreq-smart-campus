"""نقطة دخول تطبيق FastAPI — باكاند أساسيات تطبيق جامعة المشرق الذكي."""
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.orm import sessionmaker

from .config import Settings
from .database import make_engine
from .routers import admin, ai, announcements, attendance, auth, finance, lecturer, student


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    app = FastAPI(
        title="Al-Mashreq Smart Campus API",
        description="حسابات، جداول، درجات، إعلانات، حضور QR ديناميكي، أقساط ووصولات، "
                    "ومساعد ذكاء اصطناعي RAG على ملفات المحاضرات.",
        version="1.1.0",
    )
    engine = make_engine(settings.database_url)
    app.state.settings = settings
    app.state.engine = engine
    app.state.session_factory = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=list(settings.cors_origins),
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    @app.get("/health", tags=["health"])
    def health():
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return {"status": "ok", "environment": settings.environment}

    app.include_router(auth.router)
    app.include_router(admin.router)
    app.include_router(announcements.router)
    app.include_router(student.router)
    app.include_router(lecturer.router)
    app.include_router(attendance.router)
    app.include_router(finance.router)
    app.include_router(ai.router)
    return app


app = create_app()
