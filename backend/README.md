# باكاند تطبيق جامعة المشرق الذكي — الأساسيات + مساعد RAG

باكاند FastAPI لاستخدام حقيقي داخل كلية هندسة تقنيات الذكاء الاصطناعي (قابل للتوسع لكليات أخرى):
حسابات تُنشأ وتُستورد من الإدارة، جداول، درجات، إعلانات مستهدفة، حضور QR ديناميكي،
وأقساط ووصولات لقسم الحسابات، ومساعد ذكاء اصطناعي RAG على ملفات المحاضرات
(رفع ومعالجة، سؤال وجواب باستشهادات، تلخيص، أسئلة مراجعة).

## التقنيات

- FastAPI + Pydantic، SQLAlchemy 2، Alembic للترحيلات
- PostgreSQL للإنتاج (عبر Docker Compose)، وSQLite للتجربة والاختبارات
- JWT (Access + Refresh) وكلمات مرور Argon2 وصلاحيات RBAC لأدوار:
  `student` / `lecturer` / `admin` / `finance`

## التشغيل بالدوكر (الطريقة الموصى بها)

```bash
cd backend
docker compose up --build
```

- الـ API على `http://localhost:8000` والوثائق التفاعلية على `http://localhost:8000/docs`
- عند أول تشغيل تُطبق الترحيلات وتُزرع بيانات تجريبية (`SEED_DEMO_DATA=true` في ملف compose).
- للإنتاج الحقيقي استخدم `docker-compose.prod.yml` (PostgreSQL + API + Caddy
  بـ HTTPS تلقائي، أسرار إلزامية بلا افتراضيات، seed معطّل نهائياً) واتبع
  `../DEPLOYMENT.md`. إنشاء أول Admin: `python -m app.create_admin`.
  النسخ الاحتياطي والاستعادة: `scripts/backup.sh` و`scripts/restore.sh`.

## التشغيل محلياً بدون دوكر

```bash
cd backend
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
./scripts/run_local.sh        # SQLite + بيانات تجريبية + سيرفر على 127.0.0.1:8000
```

أو يدوياً مع PostgreSQL خاص بك:

```bash
export DATABASE_URL=postgresql+psycopg://almashreq:change-me@localhost:5432/almashreq
export JWT_SECRET=change-me-to-a-long-random-secret-at-least-32-chars
.venv/bin/alembic upgrade head
.venv/bin/python -m app.seed   # اختياري، بيانات تجريبية فقط
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## الاختبارات

```bash
.venv/bin/python -m pytest -q
```

تغطي: الدخول والصلاحيات، استيراد CSV والتفعيل، عزل درجات الطالب والمنشورة فقط،
حضور QR (صالح/مكرر/منتهي/GPS)، تأكيد قسط وإصدار وصل والتراجع الموثق، وتحديث التوكن،
ومساعد RAG (رفع ومعالجة، عزل صلاحيات الملفات، سؤال باستشهاد، تلخيص، أسئلة، حذف،
فحص أنواع الملفات وDOCX).

## حسابات تجريبية (وهمية — للتجربة المحلية فقط)

| الدور | الرقم الجامعي | كلمة المرور |
|---|---|---|
| Admin | `ADMIN001` | `Admin@12345` |
| قسم الحسابات | `FIN001` | `Finance@12345` |
| تدريسي | `LEC001` | `Lecturer@12345` |
| طالب | `STU001` إلى `STU003` | `Student@12345` |

**لا تستخدم هذه الحسابات في أي نشر حقيقي** — احذفها أو غيّر كلمات مرورها وأوقف الـ seed.

## متغيرات البيئة

انظر `.env.example`. الأهم: `DATABASE_URL`، `JWT_SECRET`، `ENVIRONMENT`، `CORS_ORIGINS`.
اختيارية: `ACCESS_TOKEN_MINUTES` (30)، `REFRESH_TOKEN_DAYS` (7)،
`ACTIVATION_CODE_DAYS` (14)، `QR_TOKEN_SECONDS` (15).
للمساعد الذكي: `AI_PROVIDER`، `GEMINI_API_KEY`، `GEMINI_EMBED_MODEL`،
`GEMINI_CHAT_MODEL`، `DOCUMENT_STORAGE_DIR`، `MAX_DOCUMENT_MB` (انظر قسم RAG).

## أهم الـ Endpoints

- **مصادقة**: `POST /auth/login`، `POST /auth/activate` (تفعيل حساب مستورد بكود من الإدارة)،
  `POST /auth/refresh`، `POST /auth/change-password`، `GET /auth/me`
- **Admin**: `POST/GET /admin/colleges|departments|semesters|courses|offerings`،
  `POST /admin/users` و`POST /admin/users/import-csv` (يُرجعان كود التفعيل مرة واحدة)،
  `POST /admin/schedules`، `POST /admin/enrollments`، `GET /admin/audit-logs`
- **طالب**: `GET /student/schedule|grades|tuition|attendance-summary|offerings`، `GET /announcements`
- **تدريسي**: `GET /lecturer/offerings`، `GET /lecturer/offerings/{id}/students|grades`،
  `PUT /lecturer/grades`، `POST /lecturer/grades/publish`، `POST /announcements`
- **حضور**: `POST /attendance/sessions`، `GET /attendance/sessions/{id}/qr-token`
  (توكن موقّع يعيش 15 ثانية — على تطبيق التدريسي طلبه دورياً وعرضه QR)،
  `POST /attendance/sessions/{id}/close`، `POST /attendance/scan` (طالب)
- **مالية**: `POST /finance/tuition-plans`، `GET /finance/students/{id}/tuition`،
  `POST /finance/installments/{id}/confirm-payment` (يصدر وصلاً برقم فريد)،
  `POST /finance/payments/{id}/reverse` (تراجع موثق في سجل التدقيق)
- **مساعد RAG**: `GET /ai/status`، `POST/GET /ai/documents` (رفع multipart مع
  `offering_id` اختياري)، `GET/DELETE /ai/documents/{id}`،
  `POST /ai/documents/{id}/reprocess|summarize|quiz`، `POST /ai/ask`
  (إجابة + استشهادات بالملف والصفحة والمقطع)، `GET /ai/chat-history`

### صيغة CSV لاستيراد المستخدمين

```csv
university_id,full_name,email,role,department_code,stage,section
STU100,اسم الطالب,student@almashreq.edu.iq,student,AI,1,A
LEC100,اسم التدريسي,lecturer@almashreq.edu.iq,lecturer,AI,,
```

## قرارات تصميمية

- **QR ديناميكي** موقّع يتجدد كل 15 ثانية بدل الثابت في بروتوتايب HTML، مع تحقق GPS
  اختياري عندما تحدد جلسة الحضور إحداثيات ونطاقاً. قيد فريد يمنع تسجيل الحضور مرتين.
- **الأقساط ضمن الأساسيات** لأنها في البروتوتايب وخدمة يومية؛ الدفع كامل الدفعة فقط
  في هذه المرحلة (لا دفع جزئي)، والتراجع يلغي الوصل ويُوثق في `audit_logs`.
- المادة تُدرَّس عبر `course_offerings` (مادة + تدريسي + فصل + شعبة)، وكل شيء
  (جدول/درجات/حضور) يرتبط بالشعبة والتسجيل، لا بالمادة مباشرة.
- تغيير كلمة المرور يُبطل كل التوكنات السابقة (`token_version`).

## حدود هذه المرحلة (ما لم يُبنَ بعد)

- تطبيق Flutter في `../app` مربوط بهذا الباكاند (مرحلة الأساسيات).
- لا إشعارات Push (FCM)، ولا استعادة كلمة مرور بالإيميل (تُعاد أكواد التفعيل عبر الإدارة)،
  ولا دفع إلكتروني (التأكيد يدوي من قسم الحسابات كما في البروتوتايب).
- النسخ الاحتياطي وHTTPS مجهزان في إعداد الإنتاج (Caddy + سكربتات backup/restore)؛
  الجدولة بـ cron ونسخ النسخ خارج السيرفر مسؤولية مشغّل السيرفر (انظر DEPLOYMENT.md).
- استيراد Excel مباشرة غير مدعوم؛ الصيغة المدعومة CSV (يُحفظ من Excel بسهولة).


## مساعد الذكاء الاصطناعي RAG

### المزود: Gemini أو وضع محلي استخراجي

المزود قابل للتبديل عبر البيئة فقط، ولا يوجد أي مفتاح داخل الكود أو التطبيق:

- `AI_PROVIDER=auto` (الافتراضي): يستخدم **Gemini** (embeddings + توليد) إذا
  وُجد `GEMINI_API_KEY` في بيئة السيرفر، وإلا يعمل بوضع محلي.
- `AI_PROVIDER=gemini`: Gemini حصراً؛ بلا مفتاح ترد مسارات الذكاء بخطأ واضح
  (503) ولا يتعطل بقية النظام.
- `AI_PROVIDER=local`: وضع تطوير/اختبار حتمي بلا مفتاح: embeddings تجزئة
  معجمية وإجابات وتلخيص وأسئلة **استخراجية من نص المقاطع نفسها**.
  **هذا الوضع ليس بجودة نموذج إنتاجي** ولا يفهم المعنى كالنموذج اللغوي؛
  فائدته تشغيل الخط كاملاً واختباره. يعرض `GET /ai/status` الوضع الحالي
  ويظهر تنبيهه في التطبيق.

لتفعيل Gemini لاحقاً: احصل على مفتاح من Google AI Studio، وضعه في بيئة
السيرفر أو مدير الأسرار (`GEMINI_API_KEY=...`) — لا في Git ولا في تطبيق
الهاتف — ثم أعد تشغيل الباكاند. عند تبديل المزود/النموذج، الملفات المعالجة
سابقاً بمتجهات مختلفة لا تُستخدم في الاسترجاع حتى تُعاد معالجتها
(`POST /ai/documents/{id}/reprocess`)، حتى لا تُقارن متجهات غير متوافقة.
جودة Gemini الفعلية لم تُختبر هنا لعدم توفر مفتاح حقيقي أثناء التطوير.

### الملفات والصلاحيات

- الأنواع: PDF وDOCX وPPTX وTXT، بحد حجم `MAX_DOCUMENT_MB` (افتراضي 15MB)،
  مع فحص بصمة المحتوى لا الامتداد فقط. PDF الممسوح صوراً بلا نص يفشل برسالة
  واضحة (لا OCR بعد). حد الاستخراج: 300 صفحة/شريحة ومليون حرف للملف.
- التدريسي يرفع لشعبه (مرئية لطلبة الشعبة المسجلين) أو ملفات خاصة؛ الطالب
  يرفع ملفات خاصة به فقط ويسأل في ملفات مواده المسجل بها وملفاته؛ Admin يدير
  الكل؛ قسم الحسابات لا وصول له. الملف خارج الصلاحية يظهر كغير موجود (404).
- المعالجة خلفية: استخراج نص مع أرقام صفحات PDF/شرائح PPTX، تقسيم مقاطع
  متداخلة، embeddings، وحالة `pending/processing/ready/failed` قابلة للمتابعة
  وإعادة المعالجة. حذف الملف يحذف مقاطعه وملفه من التخزين.
- التخزين محلي منظم في `DOCUMENT_STORAGE_DIR` (في Docker: مجلد `documents`
  الدائم) خلف واجهة `FileStorage` قابلة للتبديل إلى S3 لاحقاً دون تغيير
  قاعدة البيانات.
- متجهات التضمين تُحفظ JSON في جدول `document_chunks` والاسترجاع بتشابه
  جيب التمام داخل التطبيق على مقاطع الصلاحيات فقط — مناسب لحجم كلية واحدة؛
  عند النمو الكبير يُنقل إلى pgvector بترحيل جديد.
