"""بوابة الطالب: جدوله، درجاته المنشورة، أقساطه، نسبة حضوره."""
from fastapi import APIRouter, Depends
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import require_roles
from ..models import (
    AttendanceRecord, AttendanceSession, Enrollment, Grade, Receipt,
    Schedule, TuitionPlan, User,
)
from ..serializers import offering_out, tuition_out

router = APIRouter(prefix="/student", tags=["student"],
                   dependencies=[Depends(require_roles("student"))])


def _my_enrollments(db: Session, student: User) -> list[Enrollment]:
    return list(db.scalars(select(Enrollment).where(
        Enrollment.student_id == student.id, Enrollment.status == "enrolled")))


@router.get("/offerings")
def my_offerings(student: User = Depends(require_roles("student")), db: Session = Depends(get_db)):
    return [offering_out(e.offering) for e in _my_enrollments(db, student)]


@router.get("/schedule")
def my_schedule(student: User = Depends(require_roles("student")), db: Session = Depends(get_db)):
    offering_ids = [e.offering_id for e in _my_enrollments(db, student)]
    if not offering_ids:
        return []
    schedules = db.scalars(
        select(Schedule).where(Schedule.offering_id.in_(offering_ids))
        .order_by(Schedule.day_of_week, Schedule.start_time))
    result = []
    for s in schedules:
        result.append({
            "id": s.id, "day_of_week": s.day_of_week,
            "start_time": s.start_time.isoformat(), "end_time": s.end_time.isoformat(),
            "room": s.room, "offering": offering_out(s.offering),
        })
    return result


@router.get("/grades")
def my_grades(student: User = Depends(require_roles("student")), db: Session = Depends(get_db)):
    """درجات الطالب نفسه والمنشورة فقط."""
    enrollment_ids = [e.id for e in _my_enrollments(db, student)]
    if not enrollment_ids:
        return []
    grades = db.scalars(select(Grade).where(
        Grade.enrollment_id.in_(enrollment_ids), Grade.is_published.is_(True)))
    return [{
        "id": g.id, "assessment_type": g.assessment_type,
        "score": str(g.score), "max_score": str(g.max_score),
        "offering": offering_out(g.enrollment.offering),
        "published_at": g.published_at.isoformat() if g.published_at else None,
    } for g in grades]


@router.get("/tuition")
def my_tuition(student: User = Depends(require_roles("student")), db: Session = Depends(get_db)):
    plans = db.scalars(select(TuitionPlan).where(TuitionPlan.student_id == student.id))
    result = []
    for plan in plans:
        data = tuition_out(plan)
        installment_ids = [i.id for i in plan.installments]
        receipts = []
        if installment_ids:
            from ..models import Payment
            rows = db.execute(
                select(Receipt, Payment)
                .join(Payment, Receipt.payment_id == Payment.id)
                .where(Payment.installment_id.in_(installment_ids),
                       Receipt.voided_at.is_(None))
            ).all()
            receipts = [{"receipt_number": r.receipt_number,
                         "amount": str(p.amount),
                         "issued_at": r.issued_at.isoformat() if r.issued_at else None}
                        for r, p in rows]
        data["receipts"] = receipts
        result.append(data)
    return result


@router.get("/attendance-summary")
def my_attendance(student: User = Depends(require_roles("student")), db: Session = Depends(get_db)):
    result = []
    for enrollment in _my_enrollments(db, student):
        total = db.scalar(select(func.count()).select_from(AttendanceSession).where(
            AttendanceSession.offering_id == enrollment.offering_id)) or 0
        attended = db.scalar(
            select(func.count()).select_from(AttendanceRecord)
            .join(AttendanceSession, AttendanceRecord.session_id == AttendanceSession.id)
            .where(AttendanceSession.offering_id == enrollment.offering_id,
                   AttendanceRecord.student_id == student.id,
                   AttendanceRecord.status == "present")) or 0
        result.append({
            "offering": offering_out(enrollment.offering),
            "total_sessions": total, "attended_sessions": attended,
            "missed_sessions": total - attended,
            "attendance_percentage": round(attended / total * 100, 2) if total else 0,
        })
    return result
