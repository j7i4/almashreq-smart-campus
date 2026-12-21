"""مخططات Pydantic لطلبات الـ API."""
from datetime import date, datetime, time
from decimal import Decimal

from pydantic import BaseModel, Field, field_validator


class LoginRequest(BaseModel):
    identifier: str = Field(min_length=1)  # الرقم الجامعي أو الإيميل
    password: str = Field(min_length=1)


class RefreshRequest(BaseModel):
    refresh_token: str


class ActivateRequest(BaseModel):
    university_id: str
    activation_code: str
    new_password: str = Field(min_length=8)


class ChangePasswordRequest(BaseModel):
    current_password: str
    new_password: str = Field(min_length=8)


class CollegeCreate(BaseModel):
    name: str = Field(min_length=2)
    code: str = Field(min_length=2)


class DepartmentCreate(BaseModel):
    college_id: str
    name: str = Field(min_length=2)
    code: str = Field(min_length=2)


class SemesterCreate(BaseModel):
    name: str
    academic_year: str
    term: int = Field(ge=1, le=3)
    is_current: bool = False
    start_date: date | None = None
    end_date: date | None = None


class UserCreate(BaseModel):
    university_id: str = Field(min_length=1)
    email: str = Field(min_length=3)
    full_name: str = Field(min_length=2)
    role: str
    college_id: str | None = None
    department_id: str | None = None
    stage: int | None = Field(default=None, ge=1, le=6)
    section: str | None = None

    @field_validator("role")
    @classmethod
    def valid_role(cls, v: str) -> str:
        if v not in ("student", "lecturer", "admin", "finance"):
            raise ValueError("role must be student/lecturer/admin/finance")
        return v

    @field_validator("email")
    @classmethod
    def valid_email(cls, v: str) -> str:
        if "@" not in v or "." not in v.split("@")[-1]:
            raise ValueError("invalid email")
        return v.lower()


class CourseCreate(BaseModel):
    code: str
    title: str
    department_id: str
    stage: int = Field(ge=1, le=6)
    credits: int = Field(default=3, ge=1, le=10)


class OfferingCreate(BaseModel):
    course_id: str
    lecturer_id: str
    semester_id: str
    section: str = "A"
    capacity: int | None = None


class ScheduleCreate(BaseModel):
    offering_id: str
    day_of_week: int = Field(ge=0, le=6)  # 0=الأحد
    start_time: time
    end_time: time
    room: str


class EnrollmentCreate(BaseModel):
    student_id: str
    offering_id: str


class GradeUpsert(BaseModel):
    offering_id: str
    student_id: str
    assessment_type: str
    score: Decimal = Field(ge=0)
    max_score: Decimal = Field(default=Decimal("100"), gt=0)
    publish: bool = False

    @field_validator("assessment_type")
    @classmethod
    def valid_type(cls, v: str) -> str:
        if v not in ("coursework", "midterm", "practical", "final"):
            raise ValueError("assessment_type must be coursework/midterm/practical/final")
        return v


class GradePublish(BaseModel):
    offering_id: str
    assessment_type: str


class AnnouncementCreate(BaseModel):
    title: str = Field(min_length=2)
    body: str = Field(min_length=1)
    college_id: str | None = None
    department_id: str | None = None
    target_stage: int | None = Field(default=None, ge=1, le=6)
    offering_id: str | None = None
    expires_at: datetime | None = None


class AttendanceSessionCreate(BaseModel):
    offering_id: str
    duration_minutes: int = Field(default=15, ge=1, le=240)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    radius_meters: int = Field(default=100, ge=10, le=2000)


class AttendanceScan(BaseModel):
    qr_token: str
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class InstallmentIn(BaseModel):
    amount: Decimal = Field(gt=0)
    due_date: date


class TuitionPlanCreate(BaseModel):
    student_id: str
    semester_id: str
    total_amount: Decimal = Field(gt=0)
    currency: str = "IQD"
    installments: list[InstallmentIn] = Field(min_length=1)
    notes: str | None = None


class ConfirmPayment(BaseModel):
    method: str = "cash"
    amount: Decimal | None = Field(default=None, gt=0)


class ReversePayment(BaseModel):
    reason: str = Field(min_length=2)


class AiAskRequest(BaseModel):
    question: str = Field(min_length=2, max_length=2000)
    offering_id: str | None = None
    document_ids: list[str] | None = Field(default=None, max_length=50)
    top_k: int = Field(default=5, ge=1, le=10)


class AiQuizRequest(BaseModel):
    count: int = Field(default=5, ge=1, le=10)
