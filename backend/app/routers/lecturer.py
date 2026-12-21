"""بوابة التدريسي: مواده وطلبته وإدخال/نشر الدرجات."""
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..audit import audit
from ..database import get_db
from ..deps import require_roles
from ..models import CourseOffering, Enrollment, Grade, User, utcnow
from ..schemas import GradePublish, GradeUpsert
from ..serializers import offering_out, user_out

router = APIRouter(prefix="/lecturer", tags=["lecturer"],
                   dependencies=[Depends(require_roles("lecturer"))])


def _own_offering(db: Session, lecturer: User, offering_id: str) -> CourseOffering:
    offering = db.get(CourseOffering, offering_id)
    if offering is None:
        raise HTTPException(404, "الشعبة غير موجودة")
    if offering.lecturer_id != lecturer.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "هذه المادة ليست من موادك")
    return offering


@router.get("/offerings")
def my_offerings(lecturer: User = Depends(require_roles("lecturer")), db: Session = Depends(get_db)):
    offerings = db.scalars(select(CourseOffering).where(CourseOffering.lecturer_id == lecturer.id))
    return [offering_out(o) for o in offerings]


@router.get("/offerings/{offering_id}/students")
def offering_students(offering_id: str, lecturer: User = Depends(require_roles("lecturer")),
                      db: Session = Depends(get_db)):
    _own_offering(db, lecturer, offering_id)
    enrollments = db.scalars(select(Enrollment).where(
        Enrollment.offering_id == offering_id, Enrollment.status == "enrolled"))
    return [{"enrollment_id": e.id, "student": user_out(e.student)} for e in enrollments]


@router.get("/offerings/{offering_id}/grades")
def offering_grades(offering_id: str, lecturer: User = Depends(require_roles("lecturer")),
                    db: Session = Depends(get_db)):
    _own_offering(db, lecturer, offering_id)
    grades = db.scalars(
        select(Grade).join(Enrollment, Grade.enrollment_id == Enrollment.id)
        .where(Enrollment.offering_id == offering_id))
    return [{"id": g.id, "student_id": g.enrollment.student_id,
             "assessment_type": g.assessment_type, "score": str(g.score),
             "max_score": str(g.max_score), "is_published": g.is_published}
            for g in grades]


@router.put("/grades")
def upsert_grade(payload: GradeUpsert, lecturer: User = Depends(require_roles("lecturer")),
                 db: Session = Depends(get_db)):
    _own_offering(db, lecturer, payload.offering_id)
    if payload.score > payload.max_score:
        raise HTTPException(400, "الدرجة أكبر من الدرجة الكاملة")
    enrollment = db.scalar(select(Enrollment).where(
        Enrollment.offering_id == payload.offering_id,
        Enrollment.student_id == payload.student_id))
    if enrollment is None:
        raise HTTPException(404, "الطالب غير مسجل في هذه الشعبة")
    grade = db.scalar(select(Grade).where(
        Grade.enrollment_id == enrollment.id,
        Grade.assessment_type == payload.assessment_type))
    if grade is None:
        grade = Grade(enrollment_id=enrollment.id, assessment_type=payload.assessment_type,
                      score=payload.score, max_score=payload.max_score)
        db.add(grade)
    else:
        grade.score = payload.score
        grade.max_score = payload.max_score
    grade.updated_by = lecturer.id
    if payload.publish:
        grade.is_published = True
        grade.published_at = utcnow()
    db.flush()
    audit(db, lecturer, "grade.upserted", "grade", grade.id,
          {"student_id": payload.student_id, "type": payload.assessment_type,
           "score": str(payload.score), "published": grade.is_published})
    db.commit()
    db.refresh(grade)
    return {"id": grade.id, "student_id": payload.student_id,
            "assessment_type": grade.assessment_type, "score": str(grade.score),
            "max_score": str(grade.max_score), "is_published": grade.is_published}


@router.post("/grades/publish")
def publish_grades(payload: GradePublish, lecturer: User = Depends(require_roles("lecturer")),
                   db: Session = Depends(get_db)):
    _own_offering(db, lecturer, payload.offering_id)
    grades = list(db.scalars(
        select(Grade).join(Enrollment, Grade.enrollment_id == Enrollment.id)
        .where(Enrollment.offering_id == payload.offering_id,
               Grade.assessment_type == payload.assessment_type)))
    now = utcnow()
    for grade in grades:
        grade.is_published = True
        grade.published_at = now
    audit(db, lecturer, "grades.published", "course_offering", payload.offering_id,
          {"type": payload.assessment_type, "count": len(grades)})
    db.commit()
    return {"published": len(grades)}
