"""إعدادات التطبيق من متغيرات البيئة."""
from dataclasses import dataclass, field
import os


@dataclass(frozen=True)
class Settings:
    database_url: str = "sqlite:///./almashreq.db"
    jwt_secret: str = "dev-only-change-me-in-production-please"
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 30
    refresh_token_days: int = 7
    activation_code_days: int = 14
    qr_token_seconds: int = 15
    environment: str = "development"
    cors_origins: tuple[str, ...] = ("http://localhost:3000", "http://127.0.0.1:3000")
    # --- الذكاء الاصطناعي / RAG ---
    # auto: Gemini عند توفر GEMINI_API_KEY وإلا الوضع المحلي الاستخراجي.
    ai_provider: str = "auto"  # auto | local | gemini
    gemini_api_key: str | None = field(default=None, repr=False)
    gemini_embed_model: str = "text-embedding-004"
    gemini_chat_model: str = "gemini-2.5-flash"
    document_storage_dir: str = "data/documents"
    max_document_mb: int = 15

    @classmethod
    def from_env(cls) -> "Settings":
        origins = os.getenv("CORS_ORIGINS", "http://localhost:3000,http://127.0.0.1:3000")
        database_url = os.getenv("DATABASE_URL", cls.database_url)
        # مزودو الاستضافة (مثل Render) يعطون postgres:// أو postgresql://
        # بدون سائق؛ SQLAlchemy يحتاج تحديد psycopg صراحة.
        if database_url.startswith("postgres://"):
            database_url = "postgresql+psycopg://" + database_url[len("postgres://"):]
        elif database_url.startswith("postgresql://"):
            database_url = "postgresql+psycopg://" + database_url[len("postgresql://"):]
        settings = cls(
            database_url=database_url,
            jwt_secret=os.getenv("JWT_SECRET", cls.jwt_secret),
            access_token_minutes=int(os.getenv("ACCESS_TOKEN_MINUTES", "30")),
            refresh_token_days=int(os.getenv("REFRESH_TOKEN_DAYS", "7")),
            activation_code_days=int(os.getenv("ACTIVATION_CODE_DAYS", "14")),
            qr_token_seconds=int(os.getenv("QR_TOKEN_SECONDS", "15")),
            environment=os.getenv("ENVIRONMENT", "development"),
            cors_origins=tuple(o.strip() for o in origins.split(",") if o.strip()),
            ai_provider=os.getenv("AI_PROVIDER", "auto").strip().lower(),
            gemini_api_key=os.getenv("GEMINI_API_KEY") or None,
            gemini_embed_model=os.getenv("GEMINI_EMBED_MODEL", "text-embedding-004"),
            gemini_chat_model=os.getenv("GEMINI_CHAT_MODEL", "gemini-2.5-flash"),
            document_storage_dir=os.getenv("DOCUMENT_STORAGE_DIR", "data/documents"),
            max_document_mb=int(os.getenv("MAX_DOCUMENT_MB", "15")),
        )
        if settings.ai_provider not in ("auto", "local", "gemini"):
            raise RuntimeError("AI_PROVIDER must be auto, local, or gemini")
        if settings.environment == "production":
            if len(settings.jwt_secret) < 32 or "dev-only" in settings.jwt_secret:
                raise RuntimeError("JWT_SECRET must be a strong secret in production")
            if not settings.cors_origins or "*" in settings.cors_origins:
                raise RuntimeError(
                    "CORS_ORIGINS must list explicit origins in production "
                    "(never empty or *)")
            if not settings.database_url.startswith("postgresql"):
                raise RuntimeError(
                    "DATABASE_URL must be PostgreSQL in production "
                    "(SQLite is for local development/tests only)")
        return settings
