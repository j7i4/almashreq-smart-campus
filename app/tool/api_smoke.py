"""اختبار تكامل يحاكي تدفقات تطبيق Flutter ضد الباكاند المحلي."""
import io
import json
import urllib.request

BASE = "http://127.0.0.1:8011"
passed = []


def req(method, path, token=None, body=None, raw=None, ctype="application/json"):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    r = urllib.request.Request(BASE + path, data=data, method=method)
    if data is not None:
        r.add_header("Content-Type", ctype)
    if token:
        r.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(r) as resp:
            return resp.status, json.loads(resp.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")


def login(identifier, password):
    status, data = req("POST", "/auth/login", body={"identifier": identifier, "password": password})
    assert status == 200, (identifier, status, data)
    return data["access_token"], data["refresh_token"], data["user"]


def check(name, cond):
    assert cond, name
    passed.append(name)
    print("OK", name)


# دخول كل الأدوار
admin, _, admin_user = login("ADMIN001", "Admin@12345")
finance, _, _ = login("FIN001", "Finance@12345")
lecturer, _, _ = login("LEC001", "Lecturer@12345")
student, refresh, student_user = login("STU001", "Student@12345")
check("login 4 roles", admin_user["role"] == "admin")

# تجديد التوكن
status, data = req("POST", "/auth/refresh", body={"refresh_token": refresh})
check("refresh", status == 200 and data["access_token"])

# طالب
for path in ["/student/offerings", "/student/schedule", "/student/grades",
             "/student/tuition", "/student/attendance-summary", "/announcements"]:
    status, data = req("GET", path, student)
    check(f"student {path}", status == 200 and isinstance(data, list))

# تدريسي: مواد، طلبة، درجات، نشر
status, offerings = req("GET", "/lecturer/offerings", lecturer)
check("lecturer offerings", status == 200 and len(offerings) == 4)
off = offerings[0]["id"]
status, students = req("GET", f"/lecturer/offerings/{off}/students", lecturer)
check("lecturer students", status == 200 and len(students) == 3)
status, grade = req("PUT", "/lecturer/grades", lecturer, {
    "offering_id": off, "student_id": student_user["id"],
    "assessment_type": "practical", "score": 9, "max_score": 10, "publish": True})
check("grade upsert+publish", status == 200 and grade["is_published"])
status, ann = req("POST", "/announcements", lecturer,
                  {"title": "إعلان اختبار تكامل", "body": "نص", "offering_id": off})
check("lecturer announcement", status == 201)

# حضور: فتح جلسة، QR، مسح طالب، تكرار مرفوض، إغلاق
status, session = req("POST", "/attendance/sessions", lecturer,
                      {"offering_id": off, "duration_minutes": 10})
check("open session", status == 201)
sid = session["id"]
status, qr = req("GET", f"/attendance/sessions/{sid}/qr-token", lecturer)
check("qr token 15s", status == 200 and qr["expires_in_seconds"] == 15)
status, scan = req("POST", "/attendance/scan", student, {"qr_token": qr["qr_token"]})
check("student scan", status == 201 and scan["status"] == "present")
status, _ = req("POST", "/attendance/scan", student, {"qr_token": qr["qr_token"]})
check("duplicate scan 409", status == 409)
status, records = req("GET", f"/attendance/sessions/{sid}/records", lecturer)
check("session records", status == 200 and len(records) == 1)
status, _ = req("POST", f"/attendance/sessions/{sid}/close", lecturer)
check("close session", status == 200)

# مالية: قائمة طلبة، تأكيد، تراجع
status, fin_students = req("GET", "/finance/students", finance)
check("finance students list", status == 200 and len(fin_students) == 3)
status, plans = req("GET", f"/finance/students/{student_user['id']}/tuition", finance)
pending = next(i for i in plans[0]["installments"] if i["status"] == "pending")
check("installment payment fields", "payment_id" in pending and "receipt_number" in pending)
status, payment = req("POST", f"/finance/installments/{pending['id']}/confirm-payment",
                      finance, {"method": "cash"})
check("confirm payment + receipt", status == 201 and payment["receipt_number"].startswith("RCPT-"))
status, _ = req("POST", f"/finance/payments/{payment['payment_id']}/reverse",
                finance, {"reason": "اختبار تكامل"})
check("reverse payment", status == 200)

# إدارة: إنشاء مستخدم + تفعيل + استيراد CSV
status, created = req("POST", "/admin/users", admin, {
    "university_id": "STU900", "email": "stu900@almashreq.edu.iq",
    "full_name": "طالب اختبار", "role": "student", "stage": 1, "section": "A"})
check("admin create user + code", status == 201 and created["activation_code"])
status, activated = req("POST", "/auth/activate", body={
    "university_id": "STU900", "activation_code": created["activation_code"],
    "new_password": "Student@99999"})
check("activate account", status == 200 and activated["user"]["is_active"])

csv_bytes = ("university_id,full_name,email,role,department_code,stage,section\n"
             "STU901,طالب مستورد,stu901@almashreq.edu.iq,student,AI,1,A\n").encode()
boundary = "----smoke"
raw = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
       f"filename=\"users.csv\"\r\nContent-Type: text/csv\r\n\r\n").encode() \
    + csv_bytes + f"\r\n--{boundary}--\r\n".encode()
status, imported = req("POST", "/admin/users/import-csv", admin, raw=raw,
                       ctype=f"multipart/form-data; boundary={boundary}")
check("csv import", status == 200 and len(imported["created"]) == 1 and not imported["errors"])

for path in ["/admin/colleges", "/admin/departments", "/admin/semesters",
             "/admin/courses", "/admin/offerings", "/admin/users", "/admin/audit-logs"]:
    status, data = req("GET", path, admin)
    check(f"admin {path}", status == 200 and isinstance(data, list))


# مساعد ذكاء اصطناعي RAG (وضع محلي بلا مفتاح): حالة، رفع، معالجة، سؤال، تلخيص، أسئلة، حذف
import time as _time
status, ai_status = req("GET", "/ai/status", student)
check("ai status", status == 200 and ai_status["available"])
lecture = ("تعلم الآلة فرع من الذكاء الاصطناعي يتيح التعلم من البيانات. "
           "التعلم الموجه يعتمد على بيانات موسومة تحتوي مدخلات ومخرجات صحيحة. "
           "الشبكات العصبية تتكون من طبقات عقد متصلة وتتعلم عبر الانتشار العكسي للخطأ.").encode()
boundary = "----smokeai"
raw = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"offering_id\"\r\n\r\n{off}\r\n"
       f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
       f"filename=\"lecture.txt\"\r\nContent-Type: text/plain\r\n\r\n").encode() \
    + lecture + f"\r\n--{boundary}--\r\n".encode()
status, doc = req("POST", "/ai/documents", lecturer, raw=raw,
                  ctype=f"multipart/form-data; boundary={boundary}")
check("ai upload document", status == 201 and doc["visibility"] == "offering")
for _ in range(50):
    status, doc = req("GET", f"/ai/documents/{doc['id']}", student)
    if doc["status"] in ("ready", "failed"):
        break
    _time.sleep(0.2)
check("ai document ready", doc["status"] == "ready" and doc["chunk_count"] >= 1)
status, answer = req("POST", "/ai/ask", student,
                     {"question": "على ماذا يعتمد التعلم الموجه؟", "offering_id": off})
check("ai ask with citation", status == 200 and "موسومة" in answer["answer"]
      and answer["citations"] and answer["citations"][0]["document_id"] == doc["id"])
status, summary = req("POST", f"/ai/documents/{doc['id']}/summarize", student)
check("ai summarize", status == 200 and summary["summary"])
status, quiz = req("POST", f"/ai/documents/{doc['id']}/quiz", student, {"count": 3})
check("ai quiz", status == 200 and len(quiz["questions"]) >= 1)
status, _ = req("DELETE", f"/ai/documents/{doc['id']}", lecturer)
check("ai delete document", status == 204)

print(f"\nALL {len(passed)} INTEGRATION CHECKS PASSED")
