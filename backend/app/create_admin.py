"""إنشاء أول حساب Admin بأمان من سطر الأوامر (للإنتاج).

الاستخدام داخل حاوية الـ API أو على السيرفر:
    python -m app.create_admin --university-id ADMIN001 \
        --email admin@almashreq.edu.iq --name "مدير النظام"

كلمة المرور تُطلب تفاعلياً (getpass، لا تظهر ولا تُحفظ في ملف أو
سجل أوامر). بديل للأتمتة: متغير البيئة INITIAL_ADMIN_PASSWORD —
استخدمه مرة واحدة ثم احذفه من البيئة فوراً.

يرفض الإنشاء إن وُجد Admin مسبقاً إلا مع --force، ويرفض تكرار
الرقم الجامعي أو الإيميل. ينشئ أيضاً كلية هندسة تقنيات الذكاء
الاصطناعي وقسمها إن لم يكونا موجودين، حتى يعمل استيراد CSV
بـ department_code=AI مباشرة.
"""
import argparse
import getpass
import os
import sys

from sqlalchemy import func, select
from sqlalchemy.orm import sessionmaker

from .audit import audit
from .config import Settings
from .database import make_engine
from .models import College, Department, User
from .security import hash_password


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="إنشاء أول حساب Admin لتطبيق جامعة المشرق الذكي")
    parser.add_argument("--university-id", required=True,
                        help="الرقم الجامعي/اسم دخول المدير، مثال ADMIN001")
    parser.add_argument("--email", required=True, help="الإيميل الجامعي للمدير")
    parser.add_argument("--name", required=True, help="الاسم الكامل")
    parser.add_argument("--force", action="store_true",
                        help="السماح بإنشاء Admin إضافي رغم وجود Admin سابق")
    args = parser.parse_args(argv)

    password = os.getenv("INITIAL_ADMIN_PASSWORD") or ""
    if not password:
        password = getpass.getpass("كلمة مرور المدير (12 حرفاً على الأقل): ")
        confirm = getpass.getpass("أعد كتابة كلمة المرور: ")
        if password != confirm:
            print("خطأ: كلمتا المرور غير متطابقتين.", file=sys.stderr)
            return 1
    if len(password) < 12:
        print("خطأ: كلمة المرور يجب أن تكون 12 حرفاً على الأقل.", file=sys.stderr)
        return 1

    settings = Settings.from_env()
    engine = make_engine(settings.database_url)
    with sessionmaker(bind=engine)() as db:
        existing_admins = db.scalar(
            select(func.count()).select_from(User).where(User.role == "admin")) or 0
        if existing_admins and not args.force:
            print(f"رفض: يوجد {existing_admins} حساب Admin مسبقاً. "
                  "استخدم --force فقط إن قصدت إنشاء مدير إضافي.",
                  file=sys.stderr)
            return 1
        clash = db.scalar(select(User).where(
            (User.university_id == args.university_id)
            | (User.email == args.email)))
        if clash is not None:
            print("رفض: الرقم الجامعي أو الإيميل مستخدم مسبقاً.", file=sys.stderr)
            return 1

        college = db.scalar(select(College).where(College.code == "AIET"))
        if college is None:
            college = College(name="كلية هندسة تقنيات الذكاء الاصطناعي",
                              code="AIET")
            db.add(college)
            db.flush()
        dept = db.scalar(select(Department).where(
            Department.college_id == college.id, Department.code == "AI"))
        if dept is None:
            dept = Department(
                college_id=college.id,
                name="قسم هندسة تقنيات الذكاء الاصطناعي", code="AI")
            db.add(dept)
            db.flush()

        admin = User(
            university_id=args.university_id, email=args.email,
            full_name=args.name, role="admin",
            college_id=college.id, department_id=dept.id,
            is_active=True, password_hash=hash_password(password),
        )
        db.add(admin)
        db.flush()
        audit(db, admin, "admin.created_via_cli", "user", admin.id,
              {"university_id": admin.university_id})
        db.commit()
        print(f"تم إنشاء حساب المدير: {admin.university_id} ({admin.email})")
        print("سجّل الدخول به من التطبيق، ثم أنشئ/استورد بقية الحسابات.")
        if os.getenv("INITIAL_ADMIN_PASSWORD"):
            print("تنبيه: احذف INITIAL_ADMIN_PASSWORD من البيئة الآن.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
