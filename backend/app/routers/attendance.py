"""الحضور الذكي: جلسات التدريسي، توكن QR ديناميكي 15 ثانية، مسح الطالب مع GPS اختياري."""
import math
from datetime import timedelta, timezone

import jwt
from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..audit import audit
from ..database import get_db
from ..deps import require_roles
from ..models import AttendanceRecord, AttendanceSession, CourseOffering, Enrollment, User, utcnow
from ..schemas import AttendanceScan, AttendanceSessionCreate
from ..security import create_qr_token, decode_token

router = APIRouter(prefix="/attendance", tags=["attendance"])


def _aware(dt):
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def _distance_meters(lat1, lng1, lat2, lng2) -> float:
    r = 6_371_000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def _own_session(db: Session, lecturer: User, session_id: str) -> AttendanceSession:
    session = db.get(AttendanceSession, session_id)
    if session is None:
        raise HTTPException(404, "جلسة الحضور غير موجودة")
    if session.lecturer_id != lecturer.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "هذه الجلسة ليست جلستك")
    return session


@router.post("/sessions", status_code=201)
def open_session(payload: AttendanceSessionCreate,
                 lecturer: User = Depends(require_roles("lecturer")),
                 db: Session = Depends(get_db)):
    offering = db.get(CourseOffering, payload.offering_id)
    if offering is None:
        raise HTTPException(404, "الشعبة غير موجودة")
    if offering.lecturer_id != lecturer.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "هذه المادة ليست من موادك")
    if (payload.latitude is None) != (payload.longitude is None):
        raise HTTPException(400, "أدخل خط العرض والطول معاً أو اتركهما فارغين")
    session = AttendanceSession(
        offering_id=payload.offering_id, lecturer_id=lecturer.id,
        expires_at=utcnow() + timedelta(minutes=payload.duration_minutes),
        latitude=payload.latitude, longitude=payload.longitude,
        radius_meters=payload.radius_meters,
    )
    db.add(session)
    db.flush()
    audit(db, lecturer, "attendance.session_opened", "attendance_session", session.id)
    db.commit()
    db.refresh(session)
    return {"id": session.id, "offering_id": session.offering_id,
            "opened_at": session.opened_at.isoformat(),
            "expires_at": session.expires_at.isoformat()}


@router.post("/sessions/{session_id}/close")
def close_session(session_id: str, lecturer: User = Depends(require_roles("lecturer")),
                  db: Session = Depends(get_db)):
    session = _own_session(db, lecturer, session_id)
    if session.closed_at is None:
        session.closed_at = utcnow()
        audit(db, lecturer, "attendance.session_closed", "attendance_session", session.id)
        db.commit()
    return {"id": session.id, "closed_at": session.closed_at.isoformat()}


@router.get("/sessions/{session_id}/qr-token")
def qr_token(session_id: str, request: Request,
             lecturer: User = Depends(require_roles("lecturer")),
             db: Session = Depends(get_db)):
    """يولّد توكن QR الحالي — على تطبيق التدريسي طلبه كل 15 ثانية وعرضه كرمز QR."""
    session = _own_session(db, lecturer, session_id)
    if session.closed_at is not None or _aware(session.expires_at) <= utcnow():
        raise HTTPException(409, "الجلسة مغلقة أو منتهية")
    token, expires_at = create_qr_token(request.app.state.settings, session.id)
    return {"qr_token": token, "expires_at": expires_at.isoformat(),
            "expires_in_seconds": request.app.state.settings.qr_token_seconds}


@router.get("/sessions/{session_id}/records")
def session_records(session_id: str, lecturer: User = Depends(require_roles("lecturer")),
                    db: Session = Depends(get_db)):
    _own_session(db, lecturer, session_id)
    records = db.scalars(select(AttendanceRecord).where(
        AttendanceRecord.session_id == session_id).order_by(AttendanceRecord.scanned_at))
    return [{"id": r.id, "student_id": r.student_id,
             "student_name": r.student.full_name, "status": r.status,
             "scanned_at": r.scanned_at.isoformat() if r.scanned_at else None}
            for r in records]


@router.post("/scan", status_code=201)
def scan(payload: AttendanceScan, request: Request,
         student: User = Depends(require_roles("student")),
         db: Session = Depends(get_db)):
    try:
        data = decode_token(request.app.state.settings, payload.qr_token)
    except jwt.ExpiredSignatureError:
        raise HTTPException(400, "انتهت صلاحية رمز QR — امسح الرمز الحالي على شاشة التدريسي")
    except jwt.PyJWTError:
        raise HTTPException(400, "رمز QR غير صالح")
    if data.get("type") != "attendance_qr":
        raise HTTPException(400, "رمز QR غير صالح")
    session = db.get(AttendanceSession, data.get("sub"))
    if session is None:
        raise HTTPException(404, "جلسة الحضور غير موجودة")
    if session.closed_at is not None or _aware(session.expires_at) <= utcnow():
        raise HTTPException(409, "جلسة الحضور مغلقة أو منتهية")
    enrollment = db.scalar(select(Enrollment).where(
        Enrollment.offering_id == session.offering_id,
        Enrollment.student_id == student.id, Enrollment.status == "enrolled"))
    if enrollment is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "لست مسجلاً في هذه المادة")
    if session.latitude is not None and session.longitude is not None:
        if payload.latitude is None or payload.longitude is None:
            raise HTTPException(400, "يلزم تفعيل الموقع الجغرافي لتسجيل الحضور في هذه الجلسة")
        distance = _distance_meters(session.latitude, session.longitude,
                                    payload.latitude, payload.longitude)
        if distance > session.radius_meters:
            raise HTTPException(status.HTTP_403_FORBIDDEN,
                                f"أنت خارج نطاق القاعة ({int(distance)} متر)")
    record = AttendanceRecord(session_id=session.id, student_id=student.id,
                              latitude=payload.latitude, longitude=payload.longitude)
    db.add(record)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "حضورك مسجل مسبقاً في هذه الجلسة")
    db.refresh(record)
    return {"id": record.id, "session_id": session.id, "status": record.status,
            "scanned_at": record.scanned_at.isoformat() if record.scanned_at else None}
