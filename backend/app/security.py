"""كلمات المرور Argon2، توكنات JWT، أكواد التفعيل، توكن QR الديناميكي."""
import hashlib
import secrets
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError, VerificationError, InvalidHashError

from .config import Settings
from .models import User

_hasher = PasswordHasher()


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password: str, password_hash: str | None) -> bool:
    if not password_hash:
        return False
    try:
        return _hasher.verify(password_hash, password)
    except (VerifyMismatchError, VerificationError, InvalidHashError):
        return False


def make_activation_code() -> tuple[str, str]:
    code = secrets.token_urlsafe(18)
    return code, hash_activation_code(code)


def hash_activation_code(code: str) -> str:
    return hashlib.sha256(code.encode()).hexdigest()


def create_token(settings: Settings, user: User, token_type: str, expires: timedelta) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": user.id,
        "role": user.role,
        "type": token_type,
        "ver": user.token_version,
        "iat": now,
        "exp": now + expires,
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_token(settings: Settings, token: str) -> dict:
    return jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])


def create_qr_token(settings: Settings, session_id: str, ttl_seconds: int | None = None) -> tuple[str, datetime]:
    """توكن QR موقّع قصير العمر (15 ثانية افتراضياً) — يتجدد بطلب جديد."""
    now = datetime.now(timezone.utc)
    ttl = settings.qr_token_seconds if ttl_seconds is None else ttl_seconds
    expires_at = now + timedelta(seconds=ttl)
    payload = {
        "sub": session_id,
        "type": "attendance_qr",
        "nonce": secrets.token_hex(8),
        "iat": now,
        "exp": expires_at,
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm), expires_at
