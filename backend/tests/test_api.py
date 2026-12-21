"""اختبارات الأساسيات: مصادقة/صلاحيات، استيراد وتفعيل، درجات، QR، أقساط."""
import io

from app.security import create_qr_token
from tests.conftest import login


def test_health_and_openapi(seeded):
    client, _, _ = seeded
    assert client.get("/health").json()["status"] == "ok"
    paths = client.get("/openapi.json").json()["paths"]
    for path in ("/auth/login", "/admin/users/import-csv", "/attendance/scan",
                 "/finance/installments/{installment_id}/confirm-payment"):
        assert path in paths


def test_login_wrong_password_and_rbac(seeded, student_headers, finance_headers):
    client, info, _ = seeded
    bad = client.post("/auth/login", json={"identifier": "STU001", "password": "wrong-password"})
    assert bad.status_code == 401
    # طالب لا يصل لإدارة المستخدمين، ومالية لا تدخل درجات
    assert client.get("/admin/users", headers=student_headers).status_code == 403
    assert client.put("/lecturer/grades", headers=finance_headers, json={
        "offering_id": info["offering_ids"][0], "student_id": info["student_ids"][0],
        "assessment_type": "final", "score": "50"}).status_code == 403
    # بلا توكن
    assert client.get("/student/grades").status_code == 401


def test_csv_import_and_activation(seeded, admin_headers):
    client, _, _ = seeded
    csv_data = (
        "university_id,full_name,email,role,department_code,stage,section\n"
        "STU100,طالب مستورد,imported@almashreq.edu.iq,student,AI,1,B\n"
        "STU001,مكرر,dup@almashreq.edu.iq,student,AI,1,A\n"
    )
    response = client.post(
        "/admin/users/import-csv", headers=admin_headers,
        files={"file": ("users.csv", io.BytesIO(csv_data.encode()), "text/csv")})
    assert response.status_code == 200, response.text
    body = response.json()
    assert len(body["created"]) == 1
    assert len(body["errors"]) == 1  # الرقم المكرر
    code = body["created"][0]["activation_code"]
    # لا دخول قبل التفعيل
    assert client.post("/auth/login", json={
        "identifier": "STU100", "password": "whatever123"}).status_code in (401, 403)
    activated = client.post("/auth/activate", json={
        "university_id": "STU100", "activation_code": code,
        "new_password": "MyNewPass@123"})
    assert activated.status_code == 200, activated.text
    assert activated.json()["user"]["is_active"] is True
    # الكود لا يعمل مرتين
    assert client.post("/auth/activate", json={
        "university_id": "STU100", "activation_code": code,
        "new_password": "AnotherPass@123"}).status_code == 400
    # والدخول يعمل بكلمة المرور الجديدة
    assert client.post("/auth/login", json={
        "identifier": "STU100", "password": "MyNewPass@123"}).status_code == 200


def test_student_sees_only_own_published_grades(seeded, student_headers, lecturer_headers):
    client, info, _ = seeded
    grades = client.get("/student/grades", headers=student_headers).json()
    # منشورة واحدة فقط (coursework)؛ midterm غير المنشورة لا تظهر
    assert [g["assessment_type"] for g in grades] == ["coursework"]
    # التدريسي ينشر درجة نهائية للطالب الثاني — لا تظهر للأول
    response = client.put("/lecturer/grades", headers=lecturer_headers, json={
        "offering_id": info["offering_ids"][0], "student_id": info["student_ids"][1],
        "assessment_type": "final", "score": "40", "max_score": "50", "publish": True})
    assert response.status_code == 200, response.text
    grades = client.get("/student/grades", headers=student_headers).json()
    assert all(g["assessment_type"] != "final" for g in grades)
    second = login(client, "STU002", "student")
    second_grades = client.get("/student/grades", headers=second).json()
    assert [g["assessment_type"] for g in second_grades] == ["final"]


def test_student_schedule_and_announcements(seeded, student_headers):
    client, _, _ = seeded
    schedule = client.get("/student/schedule", headers=student_headers).json()
    assert len(schedule) == 4
    announcements = client.get("/announcements", headers=student_headers).json()
    assert any("تجريبي" in a["title"] for a in announcements)


def _open_session(client, lecturer_headers, offering_id, **extra):
    response = client.post("/attendance/sessions", headers=lecturer_headers,
                           json={"offering_id": offering_id, "duration_minutes": 15, **extra})
    assert response.status_code == 201, response.text
    return response.json()["id"]


def test_qr_attendance_valid_duplicate_and_expired(seeded, lecturer_headers, student_headers):
    client, info, settings = seeded
    session_id = _open_session(client, lecturer_headers, info["offering_ids"][0])
    token = client.get(f"/attendance/sessions/{session_id}/qr-token",
                       headers=lecturer_headers).json()["qr_token"]
    scanned = client.post("/attendance/scan", headers=student_headers,
                          json={"qr_token": token})
    assert scanned.status_code == 201, scanned.text
    # تكرار مرفوض
    assert client.post("/attendance/scan", headers=student_headers,
                       json={"qr_token": token}).status_code == 409
    # توكن منتهي الصلاحية
    expired, _ = create_qr_token(settings, session_id, ttl_seconds=-1)
    second = login(client, "STU002", "student")
    assert client.post("/attendance/scan", headers=second,
                       json={"qr_token": expired}).status_code == 400
    # نسبة الحضور
    summary = client.get("/student/attendance-summary", headers=student_headers).json()
    assert summary[0]["attended_sessions"] == 1
    assert summary[0]["attendance_percentage"] == 100.0


def test_qr_gps_enforced_when_session_has_location(seeded, lecturer_headers, student_headers):
    client, info, _ = seeded
    session_id = _open_session(client, lecturer_headers, info["offering_ids"][0],
                               latitude=33.3152, longitude=44.3661, radius_meters=100)
    token = client.get(f"/attendance/sessions/{session_id}/qr-token",
                       headers=lecturer_headers).json()["qr_token"]
    # بلا موقع
    assert client.post("/attendance/scan", headers=student_headers,
                       json={"qr_token": token}).status_code == 400
    # موقع بعيد
    assert client.post("/attendance/scan", headers=student_headers, json={
        "qr_token": token, "latitude": 33.40, "longitude": 44.40}).status_code == 403
    # داخل النطاق
    ok = client.post("/attendance/scan", headers=student_headers, json={
        "qr_token": token, "latitude": 33.3153, "longitude": 44.3662})
    assert ok.status_code == 201, ok.text


def test_tuition_confirm_receipt_and_reverse(seeded, finance_headers, student_headers, admin_headers):
    client, info, _ = seeded
    tuition = client.get("/student/tuition", headers=student_headers).json()
    assert len(tuition) == 1
    plan = tuition[0]
    assert plan["paid_total"] == "500000.0"
    assert plan["receipts"][0]["receipt_number"] == "RCPT-2026-000001"
    second_installment = next(i for i in plan["installments"] if i["sequence"] == 2)
    confirmed = client.post(
        f"/finance/installments/{second_installment['id']}/confirm-payment",
        headers=finance_headers, json={"method": "cash"})
    assert confirmed.status_code == 201, confirmed.text
    receipt_number = confirmed.json()["receipt_number"]
    assert receipt_number.startswith("RCPT-") and receipt_number != "RCPT-2026-000001"
    # تأكيد مكرر مرفوض
    assert client.post(
        f"/finance/installments/{second_installment['id']}/confirm-payment",
        headers=finance_headers, json={}).status_code == 409
    # تراجع موثق
    payment_id = confirmed.json()["payment_id"]
    reversed_ = client.post(f"/finance/payments/{payment_id}/reverse",
                            headers=finance_headers, json={"reason": "خطأ إدخال تجريبي"})
    assert reversed_.status_code == 200
    logs = client.get("/admin/audit-logs", headers=admin_headers).json()
    actions = {log["action"] for log in logs}
    assert "tuition.payment_confirmed" in actions
    assert "tuition.payment_reversed" in actions
    # بعد التراجع تعود الدفعة pending ويختفي الوصل من عرض الطالب
    tuition = client.get("/student/tuition", headers=student_headers).json()
    inst = next(i for i in tuition[0]["installments"] if i["sequence"] == 2)
    assert inst["status"] == "pending"
    assert all(r["receipt_number"] != receipt_number for r in tuition[0]["receipts"])


def test_receipt_numbers_never_reused_after_reverse(seeded, finance_headers,
                                                      student_headers):
    """العدّاد المقفل: أرقام متسلسلة، ورقم الوصل الملغي لا يُعاد استخدامه."""
    client, _, _ = seeded
    plan = client.get("/student/tuition", headers=student_headers).json()[0]
    pending = [i for i in plan["installments"] if i["status"] == "pending"]

    first = client.post(
        f"/finance/installments/{pending[0]['id']}/confirm-payment",
        headers=finance_headers, json={}).json()
    # تراجع ثم إعادة تأكيد الدفعة نفسها: رقم جديد أعلى، لا الرقم الملغي
    client.post(f"/finance/payments/{first['payment_id']}/reverse",
                headers=finance_headers, json={"reason": "اختبار العدّاد"})
    second = client.post(
        f"/finance/installments/{pending[0]['id']}/confirm-payment",
        headers=finance_headers, json={}).json()
    third = client.post(
        f"/finance/installments/{pending[1]['id']}/confirm-payment",
        headers=finance_headers, json={}).json()

    suffixes = [int(r["receipt_number"].rsplit("-", 1)[-1])
                for r in (first, second, third)]
    # seed أنشأ 000001، فالعدّاد يبدأ من 2 ويزيد واحداً كل إصدار
    assert suffixes == [2, 3, 4]


def test_refresh_and_change_password(seeded):
    client, _, _ = seeded
    tokens = client.post("/auth/login", json={
        "identifier": "STU001", "password": "Student@12345"}).json()
    refreshed = client.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert refreshed.status_code == 200
    headers = {"Authorization": f"Bearer {refreshed.json()['access_token']}"}
    changed = client.post("/auth/change-password", headers=headers, json={
        "current_password": "Student@12345", "new_password": "ChangedPass@123"})
    assert changed.status_code == 200
    # التوكن القديم بطل بعد تغيير كلمة المرور
    assert client.get("/auth/me", headers=headers).status_code == 401
    assert client.post("/auth/login", json={
        "identifier": "STU001", "password": "ChangedPass@123"}).status_code == 200
