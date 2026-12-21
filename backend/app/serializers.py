"""تحويل النماذج إلى قواميس JSON للردود."""
from . import models as m


def user_out(u: m.User) -> dict:
    return {
        "id": u.id, "university_id": u.university_id, "email": u.email,
        "full_name": u.full_name, "role": u.role,
        "college_id": u.college_id, "department_id": u.department_id,
        "stage": u.stage, "section": u.section, "is_active": u.is_active,
    }


def offering_out(o: m.CourseOffering) -> dict:
    return {
        "id": o.id, "course_id": o.course_id, "course_code": o.course.code,
        "course_title": o.course.title, "lecturer_id": o.lecturer_id,
        "lecturer_name": o.lecturer.full_name, "semester_id": o.semester_id,
        "section": o.section, "stage": o.course.stage,
    }


def announcement_out(a: m.Announcement) -> dict:
    return {
        "id": a.id, "title": a.title, "body": a.body,
        "author_id": a.author_id, "author_name": a.author.full_name,
        "college_id": a.college_id, "department_id": a.department_id,
        "target_stage": a.target_stage, "offering_id": a.offering_id,
        "expires_at": a.expires_at.isoformat() if a.expires_at else None,
        "created_at": a.created_at.isoformat() if a.created_at else None,
    }


def tuition_out(plan: m.TuitionPlan) -> dict:
    installments = []
    paid_total = 0
    for inst in plan.installments:
        if inst.status == "paid":
            paid_total += float(inst.amount)
        payment = next((pay for pay in reversed(inst.payments)
                        if pay.status == "confirmed"), None)
        installments.append({
            "id": inst.id, "sequence": inst.sequence,
            "amount": str(inst.amount), "due_date": inst.due_date.isoformat(),
            "status": inst.status,
            "payment_id": payment.id if payment else None,
            "payment_method": payment.method if payment else None,
            "paid_at": payment.paid_at.isoformat() if payment and payment.paid_at else None,
            "receipt_number": (payment.receipt.receipt_number
                               if payment and payment.receipt
                               and payment.receipt.voided_at is None else None),
        })
    return {
        "id": plan.id, "student_id": plan.student_id, "semester_id": plan.semester_id,
        "total_amount": str(plan.total_amount), "currency": plan.currency,
        "status": plan.status, "paid_total": str(paid_total),
        "remaining": str(float(plan.total_amount) - paid_total),
        "installments": installments,
    }


def document_out(d: m.Document) -> dict:
    offering = d.offering
    return {
        "id": d.id,
        "owner_id": d.owner_id,
        "owner_name": d.owner.full_name if d.owner else None,
        "offering_id": d.offering_id,
        "course_code": offering.course.code if offering else None,
        "course_title": offering.course.title if offering else None,
        "section": offering.section if offering else None,
        "title": d.title,
        "original_filename": d.original_filename,
        "extension": d.extension,
        "size_bytes": d.size_bytes,
        "visibility": d.visibility,
        "status": d.status,
        "error_message": d.error_message,
        "page_count": d.page_count,
        "chunk_count": d.chunk_count,
        "embedding_provider": d.embedding_provider,
        "embedding_model": d.embedding_model,
        "created_at": d.created_at.isoformat() if d.created_at else None,
        "updated_at": d.updated_at.isoformat() if d.updated_at else None,
    }
