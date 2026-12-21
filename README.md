# تطبيق جامعة المشرق الذكي

تطبيق متكامل لكلية هندسة تقنيات الذكاء الاصطناعي في جامعة المشرق:
حسابات وصلاحيات (طالب / تدريسي / حسابات / إدارة)، جداول، درجات،
إعلانات، حضور QR ديناميكي، أقساط ووصولات، ومساعد ذكاء اصطناعي
لملفات المحاضرات.

- `app/` — تطبيق Flutter عربي RTL (Android/iOS)
- `backend/` — باكاند FastAPI + PostgreSQL
- `DEPLOYMENT.md` — دليل النشر خطوة بخطوة
- `render.yaml` — نشر تجريبي مجاني على Render (للتجربة فقط)

## باك إند التجربة المنشور

الباك إند منشور من هذا المستودع على Railway (تجربة مجانية، بيانات وهمية):

- الرابط: https://almashreq-smart-campus-production.up.railway.app
- فحص الصحة: https://almashreq-smart-campus-production.up.railway.app/health
- وثائق الـ API: https://almashreq-smart-campus-production.up.railway.app/docs

التطبيق في `app/` مضبوط على هذا الرابط افتراضياً، فيكفي استنساخ
المستودع وتشغيل `flutter run` داخل `app/` ليتصل به مباشرة.
