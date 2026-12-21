/// إعدادات التطبيق.
///
/// عنوان الـ API يُضبط وقت البناء/التشغيل عند الحاجة:
/// `flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000`
/// القيمة الافتراضية هي باك إند التجربة المنشور على Railway، حتى يتصل
/// التطبيق به مباشرة بعد استنساخ المستودع دون أي ضبط إضافي.
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://almashreq-smart-campus-production.up.railway.app',
  );

  static String get normalizedBaseUrl => apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;
}
