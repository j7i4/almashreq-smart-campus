"""الإعلانات المستهدفة: نشر (Admin/تدريسي) وعرض حسب استهداف المستخدم."""
from datetime import timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_current_user, require_roles
from ..models import Announcement, CourseOffering, Enrollment, User, utcnow
from ..schemas import AnnouncementCreate
from ..serializers import announcement_out

router = APIRouter(prefix="/announcements", tags=["announcements"])


@router.post("", status_code=201)
def create_announcement(payload: AnnouncementCreate,
                        user: User = Depends(require_roles("admin", "lecturer")),
                        db: Session = Depends(get_db)):
    if user.role == "lecturer" and payload.offering_id:
        offering = db.get(CourseOffering, payload.offering_id)
        if offering is None or offering.lecturer_id != user.id:
            raise HTTPException(status.HTTP_403_FORBIDDEN, "يمكنك النشر لموادك فقط")
    announcement = Announcement(author_id=user.id, **payload.model_dump())
    db.add(announcement)
    db.commit()
    db.refresh(announcement)
    return announcement_out(announcement)


@router.get("")
def list_announcements(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    now = utcnow()
    stmt = select(Announcement).where(
        or_(Announcement.expires_at.is_(None), Announcement.expires_at > now),
        or_(Announcement.starts_at.is_(None), Announcement.starts_at <= now),
    ).order_by(Announcement.created_at.desc())
    if user.role == "admin":
        return [announcement_out(a) for a in db.scalars(stmt)]
    my_offerings: set[str] = set()
    if user.role == "student":
        my_offerings = {e.offering_id for e in db.scalars(
            select(Enrollment).where(Enrollment.student_id == user.id))}
    elif user.role == "lecturer":
        my_offerings = {o.id for o in db.scalars(
            select(CourseOffering).where(CourseOffering.lecturer_id == user.id))}
    visible = []
    for a in db.scalars(stmt):
        if a.author_id == user.id:
            visible.append(a)
        elif a.offering_id is not None:
            if a.offering_id in my_offerings:
                visible.append(a)
        elif a.department_id is not None and a.department_id != user.department_id:
            continue
        elif a.college_id is not None and user.college_id is not None and a.college_id != user.college_id:
            continue
        elif a.target_stage is not None and a.target_stage != user.stage:
            continue
        else:
            visible.append(a)
    return [announcement_out(a) for a in visible]
