"""بيانات تجريبية واقعية الشكل لكلية هندسة تقنيات الذكاء الاصطناعي (أسماء وحسابات وهمية).

التشغيل: python -m app.seed
الحسابات التجريبية موثقة في README — لا تستخدمها في الإنتاج.
"""
from datetime import date, time
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from .config import Settings
from .database import Base, make_engine
from .models import (
    Announcement, College, Course, CourseOffering, Department, Enrollment,
    Grade, Installment, Payment, Receipt, Schedule, Semester, TuitionPlan, User,
)
from .security import hash_password

DEMO_PASSWORDS = {
    "admin": "Admin@12345",
    "finance": "Finance@12345",
    "lecturer": "Lecturer@12345",
    "student": "Student@12345",
}


def _user(db: Session, university_id, email, name, role, college, dept,
          stage=None, section=None) -> User:
    existing = db.scalar(select(User).where(User.university_id == university_id))
    if existing:
        return existing
    user = User(
        university_id=university_id, email=email, full_name=name, role=role,
        college_id=college.id, department_id=dept.id, stage=stage, section=section,
        is_active=True, password_hash=hash_password(DEMO_PASSWORDS[role]),
    )
    db.add(user)
    db.flush()
    return user


def seed_demo(db: Session) -> dict:
    college = db.scalar(select(College).where(College.code == "AIET"))
    if college is None:
        college = College(name="كلية هندسة تقنيات الذكاء الاصطناعي", code="AIET")
        db.add(college)
        db.flush()
    dept = db.scalar(select(Department).where(
        Department.college_id == college.id, Department.code == "AI"))
    if dept is None:
        dept = Department(college_id=college.id,
                          name="قسم هندسة تقنيات الذكاء الاصطناعي", code="AI")
        db.add(dept)
        db.flush()
    semester = db.scalar(select(Semester).where(
        Semester.academic_year == "2026-2027", Semester.term == 1))
    if semester is None:
        semester = Semester(name="الفصل الأول 2026-2027", academic_year="2026-2027",
                            term=1, is_current=True,
                            start_date=date(2026, 10, 1), end_date=date(2027, 1, 31))
        db.add(semester)
        db.flush()

    admin = _user(db, "ADMIN001", "admin@almashreq.edu.iq", "مدير النظام (تجريبي)",
                  "admin", college, dept)
    finance = _user(db, "FIN001", "finance@almashreq.edu.iq", "قسم الحسابات (تجريبي)",
                    "finance", college, dept)
    lecturer = _user(db, "LEC001", "lecturer@almashreq.edu.iq", "د. تدريسي تجريبي",
                     "lecturer", college, dept)
    students = [
        _user(db, f"STU00{i}", f"student{i}@almashreq.edu.iq", f"طالب تجريبي {i}",
              "student", college, dept, stage=1, section="A")
        for i in (1, 2, 3)
    ]

    course_specs = [
        ("AI101", "مقدمة في الذكاء الاصطناعي", 0, time(9, 0), time(11, 0), "مختبر الذكاء 1"),
        ("MATH101", "أساسيات الرياضيات", 1, time(9, 0), time(11, 0), "قاعة 3"),
        ("ENG101", "الرسم الهندسي", 2, time(11, 0), time(13, 0), "مرسم الهندسة"),
        ("CS101", "مبادئ الحاسوب", 3, time(9, 0), time(11, 0), "مختبر الحاسوب 2"),
    ]
    offerings = []
    for code, title, day, start, end, room in course_specs:
        course = db.scalar(select(Course).where(Course.code == code))
        if course is None:
            course = Course(code=code, title=title, department_id=dept.id, stage=1, credits=3)
            db.add(course)
            db.flush()
        offering = db.scalar(select(CourseOffering).where(
            CourseOffering.course_id == course.id,
            CourseOffering.semester_id == semester.id,
            CourseOffering.section == "A"))
        if offering is None:
            offering = CourseOffering(course_id=course.id, lecturer_id=lecturer.id,
                                      semester_id=semester.id, section="A")
            db.add(offering)
            db.flush()
            db.add(Schedule(offering_id=offering.id, day_of_week=day,
                            start_time=start, end_time=end, room=room))
        offerings.append(offering)

    enrollments = []
    for student in students:
        for offering in offerings:
            enrollment = db.scalar(select(Enrollment).where(
                Enrollment.student_id == student.id,
                Enrollment.offering_id == offering.id))
            if enrollment is None:
                enrollment = Enrollment(student_id=student.id, offering_id=offering.id)
                db.add(enrollment)
                db.flush()
            enrollments.append(enrollment)

    # درجة منشورة وأخرى غير منشورة للطالب الأول في مادة الذكاء الاصطناعي
    first = next(e for e in enrollments
                 if e.student_id == students[0].id and e.offering_id == offerings[0].id)
    for assessment, score, published in (("coursework", "18", True), ("midterm", "22", False)):
        if db.scalar(select(Grade).where(Grade.enrollment_id == first.id,
                                         Grade.assessment_type == assessment)) is None:
            db.add(Grade(enrollment_id=first.id, assessment_type=assessment,
                         score=Decimal(score), max_score=Decimal("25"),
                         is_published=published, updated_by=lecturer.id))

    if db.scalar(select(Announcement).where(Announcement.title.like("%تجريبي%"))) is None:
        db.add(Announcement(
            author_id=admin.id, title="إعلان تجريبي: بدء الفصل الدراسي",
            body="هذا إعلان تجريبي لاختبار التطبيق، موجه لطلبة المرحلة الأولى.",
            college_id=college.id, department_id=dept.id, target_stage=1))

    # خطة أقساط تجريبية: 6 دفعات، الأولى مسددة بوصل
    plan = db.scalar(select(TuitionPlan).where(
        TuitionPlan.student_id == students[0].id,
        TuitionPlan.semester_id == semester.id))
    if plan is None:
        plan = TuitionPlan(student_id=students[0].id, semester_id=semester.id,
                           total_amount=Decimal("3000000"), currency="IQD",
                           notes="خطة تجريبية")
        db.add(plan)
        db.flush()
        installments = []
        for seq in range(1, 7):
            inst = Installment(plan_id=plan.id, sequence=seq,
                               amount=Decimal("500000"),
                               due_date=date(2026, 10 + seq - 1 if seq <= 3 else seq - 3,
                                             15) if seq <= 3 else date(2027, seq - 3, 15),
                               status="paid" if seq == 1 else "pending")
            db.add(inst)
            installments.append(inst)
        db.flush()
        payment = Payment(installment_id=installments[0].id, amount=Decimal("500000"),
                          method="cash", confirmed_by=finance.id)
        db.add(payment)
        db.flush()
        db.add(Receipt(payment_id=payment.id, issued_by=finance.id,
                       receipt_number="RCPT-2026-000001"))

    db.commit()
    return {"college_id": college.id, "department_id": dept.id,
            "semester_id": semester.id, "admin_id": admin.id,
            "finance_id": finance.id, "lecturer_id": lecturer.id,
            "student_ids": [s.id for s in students],
            "offering_ids": [o.id for o in offerings]}


def main() -> None:
    settings = Settings.from_env()
    if settings.environment == "production":
        raise SystemExit(
            "رفض: بيانات seed التجريبية ممنوعة في الإنتاج. "
            "أنشئ أول Admin بـ: python -m app.create_admin")
    engine = make_engine(settings.database_url)
    Base.metadata.create_all(engine)  # للتجربة المحلية؛ في الإنتاج استخدم Alembic
    from sqlalchemy.orm import sessionmaker
    with sessionmaker(bind=engine)() as db:
        info = seed_demo(db)
    print("Seed complete:", info)
    print("Demo accounts (fake, local only): ADMIN001 / FIN001 / LEC001 / STU001..STU003")
    print("Passwords are documented in README.md")


if __name__ == "__main__":
    main()
