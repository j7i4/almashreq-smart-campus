# دليل نشر تطبيق جامعة المشرق الذكي — إنتاج حقيقي

هذا الدليل ينشر الباكاند (FastAPI + PostgreSQL + Caddy) على سيرفر واحد
بـ Docker، ثم يبني تطبيق Flutter موجهاً إليه. النطاق الحالي: كلية
هندسة تقنيات الذكاء الاصطناعي.

> لم يُنشر شيء بعد بهذا الدليل وحده — النشر يحدث عندما تنفّذ الخطوات
> على سيرفر الجامعة/الـ VPS الفعلي بدومينه وأسراره.

## 1. متطلبات السيرفر

- سيرفر Linux (Ubuntu 22.04/24.04 مثلاً) بمعمارية x86_64 أو ARM64.
- حد أدنى عملي لكلية واحدة: **2 vCPU، ذاكرة 4GB، قرص 40GB SSD**
  (قاعدة البيانات وملفات المحاضرات والنسخ الاحتياطية تنمو مع الاستخدام).
- Docker Engine + إضافة Docker Compose v2:
  ```bash
  curl -fsSL https://get.docker.com | sh
  docker compose version
  ```
- دومين أو نطاق فرعي للـ API، مثال `api.almashreq.edu.iq`، مع سجل
  DNS من نوع A (وAAAA إن وجد IPv6) يشير إلى IP السيرفر.
- جدار ناري يفتح **80 و443 فقط** للإنترنت، وSSH للإدارة من عناوين
  موثوقة. لا تفتح 8000 أو 5432 — قاعدة البيانات والـ API داخليان
  خلف Caddy في إعداد الإنتاج.
- ساعة سيرفر مضبوطة (NTP) — مهمة لتوكنات QR والجلسات.

## 2. تجهيز ملفات المشروع على السيرفر

انسخ مجلد المشروع (أو فك حزمة التسليم `almashreq-smart-campus.zip`)
إلى السيرفر، مثال `/opt/almashreq/`، ثم:

```bash
cd /opt/almashreq/backend
cp .env.production.example .env.production
chmod 600 .env.production
```

## 3. ضبط بيئة الإنتاج والأسرار

عدّل `.env.production` بقيم حقيقية. توليد الأسرار:

```bash
openssl rand -hex 32   # JWT_SECRET
openssl rand -hex 24   # POSTGRES_PASSWORD (hex حتى تكون آمنة داخل رابط القاعدة)
```

المتغيرات الإلزامية (يفشل التشغيل بصوت عالٍ إن غاب أي منها):

| المتغير | المعنى |
|---|---|
| `API_DOMAIN` | دومين الـ API، مثال `api.almashreq.edu.iq` |
| `ACME_EMAIL` | إيميل إشعارات شهادة HTTPS |
| `POSTGRES_PASSWORD` | كلمة مرور قاعدة البيانات القوية |
| `JWT_SECRET` | سر توقيع التوكنات (32 حرفاً على الأقل) |
| `CORS_ORIGINS` | أصول صريحة مفصولة بفواصل، لا `*` أبداً |

اختيارية: `GEMINI_API_KEY` و`AI_PROVIDER` (قسم 7)،
`MAX_DOCUMENT_MB`، `BACKUP_RETENTION_DAYS`.

قواعد ثابتة في إعداد الإنتاج (`docker-compose.prod.yml`):
`ENVIRONMENT=production`، و`SEED_DEMO_DATA=false` دائماً (بيانات
seed التجريبية ممنوعة، والتطبيق نفسه يرفض تشغيلها في الإنتاج)،
وPostgreSQL إلزامية (يرفض الباكاند SQLite في الإنتاج)،
وكل خدمة `restart: unless-stopped` مع healthchecks وسجلات محدودة الحجم.
البيانات الدائمة في volumes: `pgdata` (القاعدة)، `documents`
(ملفات المحاضرات)، `caddy_data`/`caddy_config` (الشهادات).

## 4. التشغيل وHTTPS

```bash
cd /opt/almashreq/backend
docker compose --env-file .env.production -f docker-compose.prod.yml up -d --build
docker compose --env-file .env.production -f docker-compose.prod.yml ps
curl https://api.almashreq.edu.iq/health
```

- عند أول تشغيل تُطبق ترحيلات Alembic تلقائياً قبل إقلاع الـ API.
- Caddy يطلب شهادة HTTPS من Let's Encrypt تلقائياً عند أول طلب،
  بشرط صحة DNS وفتح 80/443، ويجددها تلقائياً. لا شهادات يدوية.
- الرد السليم: `{"status":"ok","environment":"production"}`.

### تجربة محلية بلا دومين (HTTP فقط — ليست للإنتاج)

على جهازك المحلي، في `.env.production` ضع `API_DOMAIN=:80` و
`CORS_ORIGINS=http://localhost`، ثم نفس أمر التشغيل، وافحص
`curl http://localhost/health`. هذا للتجربة فقط: بلا HTTPS
لا تُدخل بيانات حقيقية ولا كلمات مرور حقيقية.

## 5. إنشاء أول Admin

لا توجد حسابات جاهزة في الإنتاج. أنشئ المدير الأول من سطر الأوامر
(كلمة المرور تُطلب تفاعلياً ولا تُحفظ في ملف):

```bash
docker compose --env-file .env.production -f docker-compose.prod.yml \
  exec api python -m app.create_admin \
  --university-id ADMIN001 \
  --email admin@almashreq.edu.iq \
  --name "مدير النظام"
```

- كلمة مرور 12 حرفاً على الأقل، واحفظها في مدير كلمات مرور الجامعة.
- الأداة ترفض إن وُجد Admin مسبقاً (إلا مع `--force` قصداً)، وتنشئ
  كلية هندسة تقنيات الذكاء الاصطناعي وقسمها إن لم يكونا موجودين.
- سجّل الدخول بهذا الحساب من التطبيق لإدارة بقية النظام.

## 6. استيراد الحسابات والبيانات الأكاديمية

من شاشة «المستخدمون» في التطبيق بحساب Admin:

- إنشاء حسابات فردية، أو استيراد CSV بالصيغة:
  ```csv
  university_id,full_name,email,role,department_code,stage,section
  STU100,اسم الطالب,student@almashreq.edu.iq,student,AI,1,A
  LEC100,اسم التدريسي,lecturer@almashreq.edu.iq,lecturer,AI,,
  FIN100,اسم المحاسب,finance@almashreq.edu.iq,finance,AI,,
  ```
  الأدوار: `student` / `lecturer` / `finance` / `admin`.
  من Excel: «حفظ باسم» CSV UTF-8.
- كل حساب مستورد يحصل على **كود تفعيل يظهر مرة واحدة** — سلّمه
  لصاحبه بقناة آمنة، ويفعّل حسابه من شاشة الدخول ويعيّن كلمة مروره.
  لا تسجيل ذاتي مفتوح.
- أكمل الهيكل الأكاديمي من شاشة الإدارة: الفصول الدراسية، المواد،
  الشعب (مادة + تدريسي + فصل + شعبة). الجداول الأسبوعية وتسجيل
  الطلبة في الشعب حالياً عبر API الإدارة
  (`POST /admin/schedules`، `POST /admin/enrollments` — انظر
  `backend/README.md`)، وشاشاتها في التطبيق مرحلة لاحقة.
- خطط الأقساط ينشئها قسم الحسابات من التطبيق لكل طالب وفصل.

## 7. مساعد الذكاء الاصطناعي (Gemini)

- احصل على مفتاح من Google AI Studio بحساب تملكه الجامعة.
- ضعه **في `.env.production` على السيرفر فقط**:
  `GEMINI_API_KEY=...` مع `AI_PROVIDER=auto` (أو `gemini` للإلزام).
  لا مفتاح داخل التطبيق ولا في Git ولا في المحادثات أبداً.
- أعد تشغيل الـ API: `docker compose ... up -d api`، ثم افحص
  `GET /ai/status` بحساب مسجل — يجب أن يعرض وضع Gemini.
- بلا مفتاح يعمل وضع محلي استخراجي للتطوير فقط، ليس بجودة إنتاجية؛
  لا تطلقه للطلبة كمساعد رسمي.
- عند تبديل المزود/النموذج لاحقاً، أعد معالجة الملفات القديمة
  (`POST /ai/documents/{id}/reprocess`) حتى تتوافق المتجهات.
- راقب حصة/تكلفة Gemini؛ ملفات المحاضرات تُرسل إلى Google للمعالجة،
  فراجع سياسة الجامعة لخصوصية البيانات قبل التفعيل.

## 8. النسخ الاحتياطي والاستعادة

نسخة يدوية (قاعدة + ملفات محاضرات، مضغوطة وبطابع زمني):

```bash
cd /opt/almashreq/backend
./scripts/backup.sh            # تخرج إلى backups/ وتنظف الأقدم من 14 يوماً
```

جدولة يومية 02:15 عبر cron على السيرفر:

```cron
15 2 * * * cd /opt/almashreq/backend && ./scripts/backup.sh >> backups/backup.log 2>&1
```

- `BACKUP_RETENTION_DAYS` في البيئة يضبط مدة الاحتفاظ.
- **انسخ النسخ خارج السيرفر دورياً** (تخزين جامعي/سحابي مشفر) —
  نسخة على نفس القرص لا تحمي من فقدان السيرفر.
- جرّب الاستعادة على بيئة تجريبية قبل أن تحتاجها فعلياً.

استعادة (تستبدل البيانات الحالية بالكامل وتوقف الـ API مؤقتاً):

```bash
./scripts/restore.sh backups/almashreq-db-YYYYMMDD-HHMMSS.sql.gz \
                     backups/almashreq-documents-YYYYMMDD-HHMMSS.tar.gz
```

تطلب كتابة `RESTORE` للتأكيد، وبعدها تتحقق من `/health`.

## 9. بناء التطبيق للإنتاج

على جهاز تطوير عادي فيه Flutter وAndroid SDK (وXcode للآيفون على Mac):

```bash
cd app
flutter pub get
flutter analyze && flutter test
flutter build apk --release \
  --dart-define=API_BASE_URL=https://api.almashreq.edu.iq
# أو حزمة متجر:
flutter build appbundle --release \
  --dart-define=API_BASE_URL=https://api.almashreq.edu.iq
# iOS (على Mac):
flutter build ipa --release \
  --dart-define=API_BASE_URL=https://api.almashreq.edu.iq
```

- عنوان الإنتاج يُمرَّر بـ `API_BASE_URL` وقت البناء، لا يُعدَّل الكود.
- قبل بناء الإصدار: أزل `android:usesCleartextTraffic="true"` من
  `android/app/src/main/AndroidManifest.xml` (وُضع للتطوير المحلي)،
  واستبدل أيقونة Flutter الافتراضية بشعار الجامعة، وأضف توقيع
  الإصدار (release keystore) واحفظه ونسخته الاحتياطية بأمان —
  فقدانه يمنع تحديث التطبيق المنشور.
- جرّب البناء على هاتف حقيقي: دخول، تفعيل حساب، مسح QR بالكاميرا
  وGPS، رفع ملف للمساعد.

## 10. تحديثات لاحقة

```bash
cd /opt/almashreq/backend
# بعد نسخ الكود الجديد وأخذ نسخة احتياطية:
./scripts/backup.sh
docker compose --env-file .env.production -f docker-compose.prod.yml up -d --build
curl https://api.almashreq.edu.iq/health
```

الترحيلات تُطبق تلقائياً عند إقلاع الـ API. لا تحذف الـ volumes
أبداً (`docker compose down -v` يمسح القاعدة والملفات والشهادات).

## 11. قائمة تحقق قبل الإطلاق الحقيقي

- [ ] دومين فعلي وDNS صحيح وشهادة HTTPS تعمل (`curl https://.../health`)
- [ ] أسرار إنتاج قوية في `.env.production` بصلاحيات 600، لا أسرار في Git
- [ ] لا حسابات seed تجريبية في قاعدة الإنتاج (لم تُزرع أصلاً)
- [ ] أول Admin أُنشئ من سطر الأوامر وكلمة مروره في مدير كلمات مرور
- [ ] بيانات حقيقية مستوردة: طلبة، تدريسيون، حسابات، مواد، شعب، جداول، تسجيلات
- [ ] أكواد التفعيل سُلّمت لأصحابها بقناة آمنة
- [ ] `GEMINI_API_KEY` في بيئة السيرفر فقط و`/ai/status` يؤكد الوضع،
      أو قرار واعٍ بتأجيل المساعد
- [ ] نسخ احتياطي مجدول ومجرَّبة استعادته، ونسخ خارج السيرفر
- [ ] جدار ناري: 80/443 فقط للإنترنت، SSH مقيد
- [ ] أيقونة تطبيق بشعار الجامعة وتوقيع إصدار محفوظ بأمان
- [ ] `usesCleartextTraffic` أُزيل وبناء الإنتاج يشير إلى HTTPS
- [ ] سياسة خصوصية منشورة (بيانات الطلبة، الموقع GPS للحضور،
      ملفات المحاضرات المرسلة لمزود الذكاء الاصطناعي) وموافقة الجامعة
- [ ] تجربة كاملة على أجهزة حقيقية Android وiOS بكل الأدوار
- [ ] خطة دعم: من يستقبل بلاغات الطلبة، وكيف تُعاد أكواد التفعيل
      (عبر الإدارة — لا استعادة كلمة مرور بالإيميل حالياً)
- [ ] حدود معروفة مقبولة: لا إشعارات Push بعد، لا دفع إلكتروني
      (تأكيد يدوي من الحسابات)، دفع القسط كاملاً لا جزئياً
