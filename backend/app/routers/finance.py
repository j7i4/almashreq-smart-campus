"""قسم الحسابات: خطط الأقساط، تأكيد الدفعات، إصدار الوصولات، التراجع الموثق."""
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..audit import audit
from ..database import get_db
from ..deps import require_roles
from ..models import (
    Installment, Payment, Receipt, ReceiptCounter, Semester, TuitionPlan,
    User, utcnow,
)
from ..schemas import ConfirmPayment, ReversePayment, TuitionPlanCreate
from ..serializers import tuition_out, user_out

router = APIRouter(prefix="/finance", tags=["finance"],
                   dependencies=[Depends(require_roles("finance", "admin"))])


def next_receipt_number(db: Session) -> str:
    """رقم الوصل التالي بأمان مع التزامن.

    يقفل صف العدّاد الواحد (FOR UPDATE على PostgreSQL) حتى نهاية
    المعاملة، فلا يحصل تأكيدان متزامنان على الرقم نفسه، ولا يُعاد
    استخدام رقم وصل أُلغي. إن غاب الصف (قاعدة أُنشئت بـ create_all
    أو بيانات seed) يُهيَّأ من أكبر رقم موجود حتى لا يصطدم به.
    """
    counter = db.execute(
        select(ReceiptCounter).where(ReceiptCounter.id == 1).with_for_update()
    ).scalar_one_or_none()
    if counter is None:
        highest = 0
        for number in db.scalars(select(Receipt.receipt_number)):
            suffix = number.rsplit("-", 1)[-1]
            if suffix.isdigit():
                highest = max(highest, int(suffix))
        counter = ReceiptCounter(id=1, next_value=highest + 1)
        db.add(counter)
        db.flush()
        counter = db.execute(
            select(ReceiptCounter).where(ReceiptCounter.id == 1).with_for_update()
        ).scalar_one()
    value = counter.next_value
    counter.next_value = value + 1
    db.flush()
    return f"RCPT-{datetime.now(timezone.utc).year}-{value:06d}"


@router.post("/tuition-plans", status_code=201)
def create_plan(payload: TuitionPlanCreate,
                finance: User = Depends(require_roles("finance", "admin")),
                db: Session = Depends(get_db)):
    student = db.get(User, payload.student_id)
    if student is None or student.role != "student":
        raise HTTPException(404, "الطالب غير موجود")
    if db.get(Semester, payload.semester_id) is None:
        raise HTTPException(404, "الفصل الدراسي غير موجود")
    installments_total = sum(i.amount for i in payload.installments)
    if installments_total != payload.total_amount:
        raise HTTPException(400, "مجموع الدفعات يجب أن يساوي المبلغ الكلي")
    plan = TuitionPlan(student_id=payload.student_id, semester_id=payload.semester_id,
                       total_amount=payload.total_amount, currency=payload.currency,
                       notes=payload.notes)
    db.add(plan)
    db.flush()
    for seq, inst in enumerate(payload.installments, start=1):
        db.add(Installment(plan_id=plan.id, sequence=seq,
                           amount=inst.amount, due_date=inst.due_date))
    audit(db, finance, "tuition.plan_created", "tuition_plan", plan.id,
          {"student_id": payload.student_id, "total": str(payload.total_amount)})
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "للطالب خطة أقساط موجودة في هذا الفصل")
    db.refresh(plan)
    return tuition_out(plan)


@router.get("/students/{student_id}/tuition")
def student_tuition(student_id: str, db: Session = Depends(get_db)):
    plans = db.scalars(select(TuitionPlan).where(TuitionPlan.student_id == student_id))
    return [tuition_out(p) for p in plans]


@router.post("/installments/{installment_id}/confirm-payment", status_code=201)
def confirm_payment(installment_id: str, payload: ConfirmPayment,
                    finance: User = Depends(require_roles("finance", "admin")),
                    db: Session = Depends(get_db)):
    installment = db.get(Installment, installment_id)
    if installment is None:
        raise HTTPException(404, "الدفعة غير موجودة")
    if installment.status == "paid":
        raise HTTPException(409, "هذه الدفعة مسددة مسبقاً")
    amount = payload.amount if payload.amount is not None else installment.amount
    if amount != installment.amount:
        raise HTTPException(400, "مبلغ الدفع يجب أن يساوي مبلغ الدفعة كاملاً في هذه المرحلة")
    payment = Payment(installment_id=installment.id, amount=amount,
                      method=payload.method, confirmed_by=finance.id)
    db.add(payment)
    db.flush()
    receipt = Receipt(payment_id=payment.id, issued_by=finance.id,
                      receipt_number=next_receipt_number(db))
    db.add(receipt)
    installment.status = "paid"
    audit(db, finance, "tuition.payment_confirmed", "payment", payment.id,
          {"installment_id": installment.id, "amount": str(amount),
           "receipt_number": receipt.receipt_number})
    db.commit()
    db.refresh(payment)
    db.refresh(receipt)
    return {"payment_id": payment.id, "installment_id": installment.id,
            "amount": str(payment.amount), "method": payment.method,
            "receipt_number": receipt.receipt_number,
            "issued_at": receipt.issued_at.isoformat() if receipt.issued_at else None}


@router.post("/payments/{payment_id}/reverse")
def reverse_payment(payment_id: str, payload: ReversePayment,
                    finance: User = Depends(require_roles("finance", "admin")),
                    db: Session = Depends(get_db)):
    payment = db.get(Payment, payment_id)
    if payment is None:
        raise HTTPException(404, "الدفعة غير موجودة")
    if payment.status == "reversed":
        raise HTTPException(409, "هذه الدفعة متراجع عنها مسبقاً")
    payment.status = "reversed"
    payment.reversed_at = utcnow()
    payment.reversed_by = finance.id
    payment.reversal_reason = payload.reason
    payment.installment.status = "pending"
    if payment.receipt is not None:
        payment.receipt.voided_at = utcnow()
    audit(db, finance, "tuition.payment_reversed", "payment", payment.id,
          {"reason": payload.reason, "amount": str(payment.amount)})
    db.commit()
    return {"payment_id": payment.id, "status": payment.status,
            "installment_id": payment.installment_id}

@router.get("/students")
def list_students(q: str | None = None, db: Session = Depends(get_db)):
    """قائمة الطلبة مع ملخص أقساطهم — لشاشة قسم الحسابات في التطبيق."""
    stmt = select(User).where(User.role == "student")
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(User.full_name.like(like) | User.university_id.like(like))
    result = []
    for student in db.scalars(stmt.order_by(User.full_name)):
        plans = list(db.scalars(select(TuitionPlan).where(
            TuitionPlan.student_id == student.id)))
        total = sum(float(plan.total_amount) for plan in plans)
        paid = sum(float(inst.amount) for plan in plans
                   for inst in plan.installments if inst.status == "paid")
        result.append({**user_out(student), "plans_count": len(plans),
                       "total_amount": str(total), "paid_total": str(paid),
                       "remaining": str(total - paid)})
    return result


@router.get("/semesters")
def list_semesters(db: Session = Depends(get_db)):
    """الفصول الدراسية — تحتاجها المالية عند إنشاء خطة أقساط من التطبيق."""
    return [{"id": sem.id, "name": sem.name, "academic_year": sem.academic_year,
             "term": sem.term, "is_current": sem.is_current}
            for sem in db.scalars(select(Semester).order_by(Semester.academic_year.desc()))]

