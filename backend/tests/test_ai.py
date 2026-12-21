"""اختبارات مساعد RAG بالوضع المحلي الاستخراجي (بلا مفتاح API)."""
import io
import zipfile

from tests.conftest import login

LECTURE = (
    "مقدمة في تعلم الآلة. تعلم الآلة هو فرع من الذكاء الاصطناعي يتيح للأنظمة "
    "التعلم من البيانات دون برمجة صريحة لكل قاعدة. "
    "التعلم الموجه يعتمد على بيانات موسومة تحتوي مدخلات ومخرجات صحيحة لتدريب النموذج. "
    "أما التعلم غير الموجه فيكتشف الأنماط والتجميعات في بيانات بلا وسوم. "
    "تقنية الاسترجاع المعزز بالتوليد تسترجع مقاطع دقيقة من وثائق الجامعة قبل توليد الإجابة. "
    "الشبكات العصبية تتكون من طبقات من العقد المتصلة وتتعلم الأوزان عبر الانتشار العكسي للخطأ. "
    "تقييم النموذج يستخدم بيانات اختبار منفصلة لقياس قدرته على التعميم على بيانات جديدة."
).encode("utf-8")


def upload(client, headers, name="lecture.txt", data=LECTURE, offering_id=None):
    form = {}
    if offering_id:
        form["offering_id"] = offering_id
    return client.post(
        "/ai/documents", headers=headers, data=form,
        files={"file": (name, io.BytesIO(data), "text/plain")})


def test_status_local_mode(seeded, student_headers, finance_headers):
    client, _, _ = seeded
    r = client.get("/ai/status", headers=student_headers)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["provider"] == "local"
    assert body["mode"] == "local-extractive"
    assert "ليس بجودة" in body["message"]
    # قسم الحسابات لا وصول له للمساعد
    assert client.get("/ai/status", headers=finance_headers).status_code == 403


def test_lecturer_upload_student_ask_with_citation(
        seeded, lecturer_headers, student_headers):
    client, info, _ = seeded
    offering_id = info["offering_ids"][0]
    r = upload(client, lecturer_headers, offering_id=offering_id)
    assert r.status_code == 201, r.text
    doc = r.json()
    assert doc["visibility"] == "offering"
    # المعالجة الخلفية اكتملت عند عودة الرد في TestClient
    r = client.get(f"/ai/documents/{doc['id']}", headers=student_headers)
    assert r.status_code == 200, r.text
    assert r.json()["status"] == "ready"
    assert r.json()["chunk_count"] >= 1

    r = client.post("/ai/ask", headers=student_headers, json={
        "question": "على ماذا يعتمد التعلم الموجه؟", "offering_id": offering_id})
    assert r.status_code == 200, r.text
    body = r.json()
    assert "موسومة" in body["answer"]
    assert body["citations"], body
    citation = body["citations"][0]
    assert citation["document_id"] == doc["id"]
    assert citation["original_filename"] == "lecture.txt"
    assert citation["excerpt"]

    history = client.get("/ai/chat-history", headers=student_headers).json()
    assert [m["role"] for m in history] == ["user", "assistant"]
    assert history[1]["citations"]


def test_permission_isolation(seeded, admin_headers, lecturer_headers, student_headers):
    client, info, _ = seeded
    other_student = login(client, "STU002", "student")

    # ملف خاص بالطالب الأول: لا يراه طالب آخر ولا يسأل فيه
    r = upload(client, student_headers, name="private.txt")
    assert r.status_code == 201, r.text
    private_doc = r.json()
    assert private_doc["visibility"] == "private"
    assert client.get(f"/ai/documents/{private_doc['id']}",
                      headers=other_student).status_code == 404
    assert all(d["id"] != private_doc["id"] for d in
               client.get("/ai/documents", headers=other_student).json())
    r = client.post("/ai/ask", headers=other_student, json={
        "question": "ما التعلم الموجه؟", "document_ids": [private_doc["id"]]})
    assert r.status_code == 404

    # شعبة جديدة غير مسجل بها الطالب: ملف التدريسي فيها محجوب عنه
    course = client.post("/admin/courses", headers=admin_headers, json={
        "code": "AI999", "title": "مادة سرية للاختبار",
        "department_id": info["department_id"], "stage": 2}).json()
    offering = client.post("/admin/offerings", headers=admin_headers, json={
        "course_id": course["id"], "lecturer_id": info["lecturer_id"],
        "semester_id": info["semester_id"], "section": "B"}).json()
    r = upload(client, lecturer_headers, name="secret.txt",
               data="سر المادة السرية هو التشفير الكمي المتقدم في المختبرات.".encode(),
               offering_id=offering["id"])
    assert r.status_code == 201, r.text
    secret_doc = r.json()
    assert client.get(f"/ai/documents/{secret_doc['id']}",
                      headers=student_headers).status_code == 404
    r = client.post("/ai/ask", headers=student_headers, json={
        "question": "ما سر المادة السرية؟"})
    assert r.status_code == 200
    assert "التشفير الكمي" not in r.json()["answer"]
    assert all(c["document_id"] != secret_doc["id"] for c in r.json()["citations"])
    # التدريسي نفسه يراه ويسأل فيه
    r = client.post("/ai/ask", headers=lecturer_headers, json={
        "question": "ما سر المادة السرية؟", "offering_id": offering["id"]})
    assert "التشفير الكمي" in r.json()["answer"]


def test_summarize_quiz_and_delete(seeded, lecturer_headers, student_headers):
    client, info, _ = seeded
    r = upload(client, lecturer_headers, offering_id=info["offering_ids"][0])
    doc = r.json()

    r = client.post(f"/ai/documents/{doc['id']}/summarize", headers=student_headers)
    assert r.status_code == 200, r.text
    assert "تعلم الآلة" in r.json()["summary"]
    assert r.json()["mode"] == "local-extractive"

    r = client.post(f"/ai/documents/{doc['id']}/quiz",
                    headers=student_headers, json={"count": 3})
    assert r.status_code == 200, r.text
    questions = r.json()["questions"]
    assert 1 <= len(questions) <= 3
    for q in questions:
        assert len(q["options"]) == 4
        assert 0 <= q["answer_index"] < 4
        assert "____" in q["question"]

    # الطالب لا يحذف ملف التدريسي، والمالك يحذفه فتختفي مقاطعه من الإجابات
    assert client.delete(f"/ai/documents/{doc['id']}",
                         headers=student_headers).status_code == 403
    assert client.delete(f"/ai/documents/{doc['id']}",
                         headers=lecturer_headers).status_code == 204
    assert client.get(f"/ai/documents/{doc['id']}",
                      headers=lecturer_headers).status_code == 404
    r = client.post("/ai/ask", headers=student_headers, json={
        "question": "على ماذا يعتمد التعلم الموجه؟"})
    assert r.json()["citations"] == []


def test_upload_validation_and_docx(seeded, student_headers):
    client, _, _ = seeded
    # امتداد غير مدعوم
    r = upload(client, student_headers, name="evil.exe", data=b"MZ123")
    assert r.status_code == 415
    # محتوى لا يطابق الامتداد
    r = upload(client, student_headers, name="fake.pdf", data=b"not a pdf")
    assert r.status_code == 422
    # DOCX حقيقي البنية يُستخرج ويُعالج
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        zf.writestr("[Content_Types].xml", "<Types/>")
        zf.writestr("word/document.xml",
                    '<?xml version="1.0"?><w:document '
                    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                    "<w:body><w:p><w:r><w:t>الانحدار الخطي يتنبأ بقيمة عددية "
                    "من متغيرات الإدخال عبر خط مستقيم.</w:t></w:r></w:p>"
                    "</w:body></w:document>")
    r = upload(client, student_headers, name="notes.docx", data=buf.getvalue())
    assert r.status_code == 201, r.text
    doc = client.get(f"/ai/documents/{r.json()['id']}",
                     headers=student_headers).json()
    assert doc["status"] == "ready", doc
    r = client.post("/ai/ask", headers=student_headers, json={
        "question": "بماذا يتنبأ الانحدار الخطي؟"})
    assert "عددية" in r.json()["answer"]
    assert r.json()["citations"][0]["original_filename"] == "notes.docx"
