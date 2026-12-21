"""إدارة النظام: كليات/أقسام/فصول/مستخدمون (إنشاء واستيراد CSV)/مواد/جداول/تسجيلات."""
import csv
import io
from datetime import timedelta

from fastapi import APIRouter, Depends, File, HTTPException, Request, UploadFile, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..audit import audit
from ..database import get_db
from ..deps import require_roles
from ..models import (
    AuditLog, College, Course, CourseOffering, Department, Enrollment,
    Schedule, Semester, User, utcnow,
)
from ..schemas import (
    CollegeCreate, CourseCreate, DepartmentCreate, EnrollmentCreate,
    OfferingCreate, ScheduleCreate, SemesterCreate, UserCreate,
)
from ..security import make_activation_code
from ..serializers import offering_out, user_out

router = APIRouter(prefix="/admin", tags=["admin"], dependencies=[Depends(require_roles("admin"))])


def _get_or_404(db: Session, model, obj_id: str, label: str):
    obj = db.get(model, obj_id)
    if obj is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, f"{label} غير موجود")
    return obj


def _create_user(db: Session, settings, data: dict) -> tuple[User, str]:
    code, code_hash = make_activation_code()
    user = User(
        university_id=data["university_id"], email=data["email"].lower(),
        full_name=data["full_name"], role=data["role"],
        college_id=data.get("college_id"), department_id=data.get("department_id"),
        stage=data.get("stage"), section=data.get("section"),
        is_active=False, activation_code_hash=code_hash,
        activation_expires_at=utcnow() + timedelta(days=settings.activation_code_days),
    )
    db.add(user)
    db.flush()
    return user, code


@router.post("/colleges", status_code=201)
def create_college(payload: CollegeCreate, db: Session = Depends(get_db),
                   admin: User = Depends(require_roles("admin"))):
    college = College(name=payload.name, code=payload.code)
    db.add(college)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "كود الكلية مستخدم مسبقاً")
    db.refresh(college)
    return {"id": college.id, "name": college.name, "code": college.code}


@router.get("/colleges")
def list_colleges(db: Session = Depends(get_db)):
    return [{"id": c.id, "name": c.name, "code": c.code} for c in db.scalars(select(College))]


@router.post("/departments", status_code=201)
def create_department(payload: DepartmentCreate, db: Session = Depends(get_db)):
    _get_or_404(db, College, payload.college_id, "الكلية")
    dept = Department(college_id=payload.college_id, name=payload.name, code=payload.code)
    db.add(dept)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "كود القسم مستخدم مسبقاً في هذه الكلية")
    db.refresh(dept)
    return {"id": dept.id, "college_id": dept.college_id, "name": dept.name, "code": dept.code}


@router.get("/departments")
def list_departments(db: Session = Depends(get_db)):
    return [{"id": d.id, "college_id": d.college_id, "name": d.name, "code": d.code}
            for d in db.scalars(select(Department))]


@router.post("/semesters", status_code=201)
def create_semester(payload: SemesterCreate, db: Session = Depends(get_db)):
    if payload.is_current:
        for sem in db.scalars(select(Semester).where(Semester.is_current.is_(True))):
            sem.is_current = False
    sem = Semester(**payload.model_dump())
    db.add(sem)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "هذا الفصل موجود مسبقاً")
    db.refresh(sem)
    return {"id": sem.id, "name": sem.name, "academic_year": sem.academic_year,
            "term": sem.term, "is_current": sem.is_current}


@router.get("/semesters")
def list_semesters(db: Session = Depends(get_db)):
    return [{"id": s.id, "name": s.name, "academic_year": s.academic_year,
             "term": s.term, "is_current": s.is_current} for s in db.scalars(select(Semester))]


@router.post("/users", status_code=201)
def create_user(payload: UserCreate, request: Request, db: Session = Depends(get_db),
                admin: User = Depends(require_roles("admin"))):
    try:
        user, code = _create_user(db, request.app.state.settings, payload.model_dump())
        audit(db, admin, "user.created", "user", user.id, {"role": user.role})
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "الرقم الجامعي أو الإيميل مستخدم مسبقاً")
    db.refresh(user)
    # كود التفعيل يظهر مرة واحدة هنا لتسلّمه الإدارة للمستخدم
    return {**user_out(user), "activation_code": code}


@router.get("/users")
def list_users(role: str | None = None, db: Session = Depends(get_db)):
    stmt = select(User)
    if role:
        stmt = stmt.where(User.role == role)
    return [user_out(u) for u in db.scalars(stmt.order_by(User.full_name))]


@router.post("/users/import-csv")
async def import_users_csv(request: Request, file: UploadFile = File(...),
                           db: Session = Depends(get_db),
                           admin: User = Depends(require_roles("admin"))):
    """استيراد مستخدمين من CSV.
    الأعمدة: university_id,full_name,email,role,department_code,stage,section
    (department_code وstage وsection اختيارية). يُرجع أكواد التفعيل مرة واحدة."""
    raw = (await file.read()).decode("utf-8-sig")
    reader = csv.DictReader(io.StringIO(raw))
    required = {"university_id", "full_name", "email", "role"}
    if reader.fieldnames is None or not required.issubset({f.strip() for f in reader.fieldnames}):
        raise HTTPException(400, f"أعمدة CSV المطلوبة: {', '.join(sorted(required))}")
    departments = {d.code: d for d in db.scalars(select(Department))}
    created, errors = [], []
    for line_no, row in enumerate(reader, start=2):
        row = {(k or "").strip(): (v or "").strip() for k, v in row.items()}
        try:
            if row["role"] not in ("student", "lecturer", "admin", "finance"):
                raise ValueError("دور غير صالح")
            dept = departments.get(row.get("department_code", "")) if row.get("department_code") else None
            if row.get("department_code") and dept is None:
                raise ValueError(f"قسم غير معروف: {row['department_code']}")
            stage = int(row["stage"]) if row.get("stage") else None
            # نقطة حفظ لكل صف حتى لا يلغي صف خاطئ الصفوف الصحيحة قبله
            with db.begin_nested():
                user, code = _create_user(db, request.app.state.settings, {
                    "university_id": row["university_id"], "email": row["email"],
                    "full_name": row["full_name"], "role": row["role"],
                    "college_id": dept.college_id if dept else None,
                    "department_id": dept.id if dept else None,
                    "stage": stage, "section": row.get("section") or None,
                })
            created.append({"university_id": user.university_id, "activation_code": code})
        except (ValueError, IntegrityError) as exc:
            errors.append({"line": line_no, "error": str(exc)[:200]})
    audit(db, admin, "users.imported_csv", "user", None,
          {"created": len(created), "errors": len(errors)})
    db.commit()
    return {"created": created, "errors": errors}


@router.post("/courses", status_code=201)
def create_course(payload: CourseCreate, db: Session = Depends(get_db)):
    _get_or_404(db, Department, payload.department_id, "القسم")
    course = Course(**payload.model_dump())
    db.add(course)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "كود المادة مستخدم مسبقاً")
    db.refresh(course)
    return {"id": course.id, "code": course.code, "title": course.title,
            "department_id": course.department_id, "stage": course.stage, "credits": course.credits}


@router.get("/courses")
def list_courses(db: Session = Depends(get_db)):
    return [{"id": c.id, "code": c.code, "title": c.title, "department_id": c.department_id,
             "stage": c.stage, "credits": c.credits} for c in db.scalars(select(Course))]


@router.post("/offerings", status_code=201)
def create_offering(payload: OfferingCreate, db: Session = Depends(get_db)):
    _get_or_404(db, Course, payload.course_id, "المادة")
    lecturer = _get_or_404(db, User, payload.lecturer_id, "التدريسي")
    if lecturer.role != "lecturer":
        raise HTTPException(400, "المستخدم المحدد ليس تدريسياً")
    _get_or_404(db, Semester, payload.semester_id, "الفصل")
    offering = CourseOffering(**payload.model_dump())
    db.add(offering)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "هذه الشعبة موجودة مسبقاً لهذه المادة في هذا الفصل")
    db.refresh(offering)
    return offering_out(offering)


@router.get("/offerings")
def list_offerings(db: Session = Depends(get_db)):
    return [offering_out(o) for o in db.scalars(select(CourseOffering))]


@router.post("/schedules", status_code=201)
def create_schedule(payload: ScheduleCreate, db: Session = Depends(get_db)):
    _get_or_404(db, CourseOffering, payload.offering_id, "الشعبة")
    if payload.end_time <= payload.start_time:
        raise HTTPException(400, "وقت النهاية يجب أن يكون بعد وقت البداية")
    schedule = Schedule(**payload.model_dump())
    db.add(schedule)
    db.commit()
    db.refresh(schedule)
    return {"id": schedule.id, "offering_id": schedule.offering_id,
            "day_of_week": schedule.day_of_week,
            "start_time": schedule.start_time.isoformat(),
            "end_time": schedule.end_time.isoformat(), "room": schedule.room}


@router.post("/enrollments", status_code=201)
def create_enrollment(payload: EnrollmentCreate, db: Session = Depends(get_db)):
    student = _get_or_404(db, User, payload.student_id, "الطالب")
    if student.role != "student":
        raise HTTPException(400, "المستخدم المحدد ليس طالباً")
    _get_or_404(db, CourseOffering, payload.offering_id, "الشعبة")
    enrollment = Enrollment(**payload.model_dump())
    db.add(enrollment)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "الطالب مسجل مسبقاً في هذه الشعبة")
    db.refresh(enrollment)
    return {"id": enrollment.id, "student_id": enrollment.student_id,
            "offering_id": enrollment.offering_id, "status": enrollment.status}


@router.get("/audit-logs")
def list_audit_logs(limit: int = 100, db: Session = Depends(get_db)):
    logs = db.scalars(select(AuditLog).order_by(AuditLog.created_at.desc()).limit(min(limit, 500)))
    return [{"id": log.id, "actor_id": log.actor_id, "action": log.action,
             "entity_type": log.entity_type, "entity_id": log.entity_id,
             "details": log.details,
             "created_at": log.created_at.isoformat() if log.created_at else None}
            for log in logs]
