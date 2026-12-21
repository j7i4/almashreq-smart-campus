"""المصادقة: دخول، تفعيل حساب مستورد، تحديث توكن، تغيير كلمة مرور."""
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from ..audit import audit
from ..database import get_db
from ..deps import get_current_user
from ..models import User, utcnow
from ..schemas import ActivateRequest, ChangePasswordRequest, LoginRequest, RefreshRequest
from ..security import create_token, decode_token, hash_activation_code, hash_password, verify_password
from ..serializers import user_out

router = APIRouter(prefix="/auth", tags=["auth"])


def _tokens(request: Request, user: User) -> dict:
    s = request.app.state.settings
    return {
        "access_token": create_token(s, user, "access", timedelta(minutes=s.access_token_minutes)),
        "refresh_token": create_token(s, user, "refresh", timedelta(days=s.refresh_token_days)),
        "token_type": "bearer",
        "user": user_out(user),
    }


@router.post("/login")
def login(payload: LoginRequest, request: Request, db: Session = Depends(get_db)):
    ident = payload.identifier.strip()
    user = db.scalar(select(User).where(or_(User.university_id == ident, User.email == ident.lower())))
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "الرقم الجامعي/الإيميل أو كلمة المرور غير صحيحة")
    if not user.is_active:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "الحساب غير مفعّل بعد — فعّله بكود التفعيل من الإدارة")
    return _tokens(request, user)


@router.post("/activate")
def activate(payload: ActivateRequest, request: Request, db: Session = Depends(get_db)):
    user = db.scalar(select(User).where(User.university_id == payload.university_id.strip()))
    if user is None or not user.activation_code_hash:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "لا يوجد حساب بانتظار التفعيل بهذا الرقم")
    if user.activation_expires_at is not None:
        exp = user.activation_expires_at
        if exp.tzinfo is None:
            exp = exp.replace(tzinfo=timezone.utc)
        if exp < utcnow():
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "انتهت صلاحية كود التفعيل — راجع الإدارة")
    if hash_activation_code(payload.activation_code.strip()) != user.activation_code_hash:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "كود التفعيل غير صحيح")
    user.password_hash = hash_password(payload.new_password)
    user.is_active = True
    user.activation_code_hash = None
    user.activation_expires_at = None
    audit(db, user, "account.activated", "user", user.id)
    db.commit()
    db.refresh(user)
    return _tokens(request, user)


@router.post("/refresh")
def refresh(payload: RefreshRequest, request: Request, db: Session = Depends(get_db)):
    try:
        data = decode_token(request.app.state.settings, payload.refresh_token)
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "توكن التحديث غير صالح أو منتهٍ")
    if data.get("type") != "refresh":
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "نوع توكن غير صحيح")
    user = db.get(User, data.get("sub"))
    if user is None or not user.is_active or data.get("ver") != user.token_version:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "الجلسة منتهية")
    return _tokens(request, user)


@router.post("/change-password")
def change_password(payload: ChangePasswordRequest, request: Request,
                    user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if not verify_password(payload.current_password, user.password_hash):
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "كلمة المرور الحالية غير صحيحة")
    user.password_hash = hash_password(payload.new_password)
    user.token_version += 1  # إبطال كل الجلسات السابقة
    audit(db, user, "account.password_changed", "user", user.id)
    db.commit()
    db.refresh(user)
    return _tokens(request, user)


@router.get("/me")
def me(user: User = Depends(get_current_user)):
    return user_out(user)
